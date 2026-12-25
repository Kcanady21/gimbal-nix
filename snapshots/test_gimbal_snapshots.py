# SPDX-License-Identifier: GPL-3.0-or-later
"""Unit tests for gimbal_snapshots (run on every package build)."""

import json
import os
import sys
import tempfile
import unittest

import gimbal_snapshots as g

# Real `btrfs send --no-data -p A B | btrfs receive --dump` output from the
# build VM (Dec 4, 2026, btrfs-progs 7.3). Between A and B: "gone/" (with
# deep/big.gguf, 3,000,000 bytes) deleted, "03.) Code Projects" renamed,
# over.bin (100,000 bytes) partly overwritten, the file named "tab\tname"
# (a literal backslash and t, 4 bytes) grown to 1000, new.safetensors written.
DUMP = r"""snapshot        ./play-b                        uuid=80018c82 transid=8557 parent_uuid=a4f2f14e parent_transid=8556
rename          ./play-b/03.)\ Code\ Projects   dest=./play-b/renamed
rename          ./play-b/gone                   dest=./play-b/o259-8556-0
rename          ./play-b/o259-8556-0/deep       dest=./play-b/o260-8556-0
rmdir           ./play-b/o259-8556-0
unlink          ./play-b/o260-8556-0/big.gguf
rmdir           ./play-b/o260-8556-0
update_extent   ./play-b/over.bin               offset=4096 len=12288
utimes          ./play-b/over.bin               atime=2026-12-04T12:39:05-0500 mtime=2026-12-04T12:39:05-0500 ctime=2026-12-04T12:39:05-0500
update_extent   ./play-b/tab\\tname             offset=0 len=1000
mkfile          ./play-b/o265-8557-0
rename          ./play-b/o265-8557-0            dest=./play-b/new.safetensors
update_extent   ./play-b/new.safetensors        offset=0 len=2000000
chown           ./play-b/new.safetensors        gid=0 uid=0
utimes          ./play-b/renamed                atime=2026-12-04T12:39:05-0500 mtime=2026-12-04T12:39:05-0500 ctime=2026-12-04T12:39:05-0500
"""

OLD_SIZES = {
    "03.) Code Projects/sub dir/a b.txt": 3,
    "gone/deep/big.gguf": 3000000,
    "over.bin": 100000,
    "tab\\tname": 4,
}

T = dict(g.DEFAULTS)


class DumpParsing(unittest.TestCase):
    def test_escapes(self):
        self.assertEqual(g.split_dump_line(r"rename ./s/03.)\ Code\ Projects dest=./s/x"),
                         ["rename", "./s/03.) Code Projects", "dest=./s/x"])
        self.assertEqual(g.split_dump_line(r"unlink ./s/back\\slash"), ["unlink", "./s/back\\slash"])
        self.assertEqual(g.split_dump_line(r"unlink ./s/caf\303\251"), ["unlink", "./s/café"])
        self.assertEqual(g.split_dump_line(r"unlink ./s/a\tb"), ["unlink", "./s/a\tb"])

    def test_pair_diff(self):
        pd = g.PairDiff("/nonexistent", size_of=lambda p: (OLD_SIZES.get(p, 0), 1))
        for line in DUMP.splitlines():
            pd.feed(line)
        self.assertEqual(pd.removed, {
            "gone/deep/big.gguf": 3000000,
            "over.bin": 12288,
            "tab\\tname": 4,
        })
        self.assertEqual(pd.written, {"new.safetensors": 2000000, "tab\\tname": 996})

    def test_hard_links_count_once(self):
        pd = g.PairDiff("/x", size_of=lambda p: (1000, 2))
        pd.feed("unlink          ./s/a")
        self.assertEqual(pd.removed, {"a": 500})

    def test_overwrite_never_counts_more_than_the_old_file(self):
        pd = g.PairDiff("/x", size_of=lambda p: (5000, 1))
        pd.feed("update_extent   ./s/f   offset=0 len=4096")
        pd.feed("update_extent   ./s/f   offset=0 len=4096")
        pd.feed("truncate        ./s/f   size=0")
        self.assertEqual(pd.removed, {"f": 5000})

    def test_renamed_folder_then_deleted_file(self):
        pd = g.PairDiff("/x", size_of=lambda p: ({"models/m.gguf": 7}.get(p, 0), 1))
        pd.feed("rename          ./s/models   dest=./s/o1-2-0")
        pd.feed("unlink          ./s/o1-2-0/m.gguf")
        self.assertEqual(pd.removed, {"models/m.gguf": 7})


class Attribution(unittest.TestCase):
    def test_deepest_folder_with_most_bytes(self):
        by_path = {
            "Documents/Strata/models/a.gguf": 80,
            "Documents/Strata/models/b.gguf": 10,
            "Documents/notes.txt": 5,
            ".config/app/x": 5,
        }
        self.assertEqual(g.main_folder(by_path, 0.6), ("Documents/Strata/models", 90))

    def test_spread_out_stays_high(self):
        by_path = {"a/x": 50, "b/y": 50}
        self.assertEqual(g.main_folder(by_path, 0.6), ("", 100))

    def test_nothing(self):
        self.assertEqual(g.main_folder({}, 0.6), ("", 0))


def history(totals):
    return [{"time": i, "bytes": b} for i, b in enumerate(totals)]


class Growth(unittest.TestCase):
    def test_heavy_but_normal_use_isnt_flagged(self):
        totals = [i * 3 * 10**9 for i in range(15)] + [14 * 3 * 10**9 + 4 * 10**9]
        self.assertIsNone(g.growth_flag(history(totals), T))

    def test_a_deleted_model_is_flagged(self):
        totals = [i * 10**8 for i in range(15)] + [14 * 10**8 + 100 * 10**9]
        flag = g.growth_flag(history(totals), T)
        self.assertIsNotNone(flag)
        self.assertEqual(flag[0], 100 * 10**9)

    def test_small_growth_isnt_flagged_even_on_a_quiet_machine(self):
        totals = [0] * 15 + [10**9]
        self.assertIsNone(g.growth_flag(history(totals), T))

    def test_early_days_use_the_fixed_limit(self):
        self.assertIsNone(g.growth_flag(history([0, 4 * 10**9]), T))
        self.assertIsNotNone(g.growth_flag(history([0, 6 * 10**9]), T))

    def test_shrinking_isnt_growth(self):
        self.assertIsNone(g.growth_flag(history([50 * 10**9, 0]), T))


class Folders(unittest.TestCase):
    def test_cache_tags_and_models(self):
        with tempfile.TemporaryDirectory() as home:
            target = os.path.join(home, "proj", "target")
            os.makedirs(os.path.join(target, "debug"))
            with open(os.path.join(target, "CACHEDIR.TAG"), "wb") as f:
                f.write(g.CACHEDIR_SIGNATURE + b"\n# made by cargo\n")
            inner = os.path.join(target, "debug", "inner")
            os.makedirs(inner)
            with open(os.path.join(inner, "CACHEDIR.TAG"), "wb") as f:
                f.write(g.CACHEDIR_SIGNATURE)
            fake = os.path.join(home, "fake")
            os.makedirs(fake)
            with open(os.path.join(fake, "CACHEDIR.TAG"), "wb") as f:
                f.write(b"not a real tag")
            self.assertEqual(g.find_cache_folders(home), [target])

            models = os.path.join(home, "m")
            os.makedirs(models)
            open(os.path.join(models, "config.json"), "w").close()
            self.assertTrue(g.is_model_file(os.path.join(models, "x.gguf")))
            self.assertTrue(g.is_model_file(os.path.join(models, "pytorch_model.bin")))
            self.assertFalse(g.is_model_file(os.path.join(home, "pytorch_model.bin")))
            self.assertFalse(g.is_model_file(os.path.join(home, "movie.mkv")))

    def test_human(self):
        self.assertEqual(g.human(182 * 10**9), "182 GB")
        self.assertEqual(g.human(4_200_000_000), "4.2 GB")
        self.assertEqual(g.human(12), "12 bytes")


class ShowDetails(unittest.TestCase):
    """"Show details" must start the terminal outside the notifier's cgroup
    (handoff 13: started directly, it was killed when the service exited)."""

    def test_terminal_runs_as_its_own_unit(self):
        cmd = g.details_command("ghostty", "/run/current-system/sw/bin/systemd-run")
        self.assertEqual(cmd[:5], ["/run/current-system/sw/bin/systemd-run",
                                   "--user", "--quiet", "--collect", "--"])
        self.assertEqual(cmd[5:7], ["ghostty", "-e"])
        self.assertIn("gimbal snapshots", cmd[-1])

    def test_without_systemd_run_the_terminal_starts_directly(self):
        self.assertEqual(g.details_command("ghostty", None)[:2], ["ghostty", "-e"])

    def test_open_details_waits_for_systemd_run(self):
        calls = []
        saved = (g.shutil.which, g.subprocess.run, g.subprocess.Popen)
        g.shutil.which = lambda name: "/bin/systemd-run" if name == "systemd-run" else None
        g.subprocess.run = lambda cmd, **kw: calls.append(("run", cmd))
        g.subprocess.Popen = lambda cmd, **kw: calls.append(("Popen", cmd))
        try:
            g.open_details("ghostty")
        finally:
            g.shutil.which, g.subprocess.run, g.subprocess.Popen = saved
        self.assertEqual([c[0] for c in calls], ["run"])
        self.assertEqual(calls[0][1][0], "/bin/systemd-run")


# Stand-ins for `btrfs send` and `btrfs receive --dump` that recreate the race
# behind "btrfs send failed" (Dec 4): receive exits as soon as it reads the end
# command; send's last splice() (the one that sees end-of-stream) comes after.
FAKE_SEND = r"""
import os, signal, sys, time
signal.signal(signal.SIGPIPE, signal.SIG_DFL)
done = sys.argv[1]
sys.stdout.buffer.write(b"new.gguf\nEND\n")
sys.stdout.flush()
for _ in range(500):
    if os.path.exists(done):
        break
    time.sleep(0.01)
time.sleep(0.1)
r, w = os.pipe()
os.close(w)
os.splice(r, 1, 65536)
"""

FAKE_DUMP = r"""
import sys
done = sys.argv[1]
for line in sys.stdin.buffer:
    if line.strip() == b"END":
        break
    name = line.decode().strip()
    print("mkfile ./b/" + name)
    print("update_extent ./b/" + name + " offset=0 len=1000")
sys.stdout.flush()
open(done, "w").close()
"""


class FreeArgs(unittest.TestCase):
    def test_yes_skips_the_typed_answer_only_when_given(self):
        self.assertEqual(g.free_args(["models"]), ("models", False))
        self.assertEqual(g.free_args(["models", "--yes"]), ("models", True))
        self.assertEqual(g.free_args(["--yes", "a b"]), ("a b", True))
        for bad in ([], ["--yes"], ["a", "b"]):
            with self.assertRaises(g.Refusal):
                g.free_args(bad)


class SendPipe(unittest.TestCase):
    def run_pair(self, send_extra=""):
        with tempfile.TemporaryDirectory() as d:
            done = os.path.join(d, "receive-done")
            return g.diff_snapshots(d, d,
                                    send_cmd=[sys.executable, "-c", FAKE_SEND + send_extra, done],
                                    dump_cmd=[sys.executable, "-c", FAKE_DUMP, done])

    def test_receive_finishing_first_doesnt_lose_the_pair(self):
        pd = self.run_pair()
        self.assertEqual(pd.written, {"new.gguf": 1000})

    def test_a_real_send_failure_still_shows_with_its_message(self):
        with self.assertRaises(RuntimeError) as e:
            self.run_pair('sys.stderr.write("ERROR: send ioctl failed\\n"); sys.exit(1)')
        self.assertIn("send 1, receive 0", str(e.exception))
        self.assertIn("ERROR: send ioctl failed", str(e.exception))


def fp_hex(value):
    """Cargo's fingerprint file: hex of the u64's little-endian bytes."""
    return value.to_bytes(8, "little").hex()


class FakeTarget:
    """A Cargo target folder: units in .fingerprint/ with their outputs."""

    def __init__(self, root):
        self.root = root
        self.target = os.path.join(root, "proj", "target")
        self.profile = os.path.join(self.target, "debug")
        for part in (".fingerprint", "deps", "build", "examples", "incremental"):
            os.makedirs(os.path.join(self.profile, part))
        with open(os.path.join(self.target, "CACHEDIR.TAG"), "wb") as f:
            f.write(g.CACHEDIR_SIGNATURE + b"\n# This file is a cache directory tag created by cargo.\n")
        self.next_fp = 1

    def unit(self, name, h, kind="lib", mtime=1000, profile=1, deps=(), size=100, crate=None):
        """One unit; returns its fingerprint value for others' deps."""
        crate = crate or name.replace("-", "_")
        stem = "%s-%s" % (kind, crate)
        d = os.path.join(self.profile, ".fingerprint", "%s-%s" % (name, h))
        os.makedirs(d)
        value = self.next_fp
        self.next_fp += 1
        with open(os.path.join(d, stem), "w") as f:
            f.write(fp_hex(value))
        with open(os.path.join(d, stem + ".json"), "w") as f:
            json.dump({"rustc": 7, "features": "[]", "profile": profile, "compile_kind": 0,
                       "rustflags": [], "deps": [[1, "x", False, v] for v in deps]}, f)
        outs = [os.path.join(self.profile, "deps", "lib%s-%s.rlib" % (crate, h)),
                os.path.join(self.profile, "deps", "%s-%s.d" % (crate, h))]
        for p in outs:
            with open(p, "wb") as f:
                f.write(b"x" * size)
        for p in [os.path.join(d, fn) for fn in os.listdir(d)] + outs:
            os.utime(p, (mtime, mtime))
        return value

    def incremental(self, name, mtime):
        d = os.path.join(self.profile, "incremental", name)
        os.makedirs(os.path.join(d, "s-1"))
        os.utime(os.path.join(d, "s-1"), (mtime, mtime))
        os.utime(d, (mtime, mtime))
        return d

    def bytes_of(self, name, h):
        """What one unit holds: its fingerprint folder and its outputs."""
        total = g.path_bytes(os.path.join(self.profile, ".fingerprint", "%s-%s" % (name, h)))
        for n in os.listdir(os.path.join(self.profile, "deps")):
            if h in n:
                total += g.path_bytes(os.path.join(self.profile, "deps", n))
        return total

    def has(self, name, h):
        return os.path.isdir(os.path.join(self.profile, ".fingerprint", "%s-%s" % (name, h)))


H1, H2, H3, H4 = "1111111111111111", "2222222222222222", "3333333333333333", "4444444444444444"


def empty_proc(root):
    proc = os.path.join(root, "proc")
    os.makedirs(proc, exist_ok=True)
    return proc


class TrimCaches(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.home = self.tmp.name
        self.t = FakeTarget(self.home)
        self.proc = empty_proc(self.home + "-proc")

    def tearDown(self):
        self.tmp.cleanup()
        import shutil
        shutil.rmtree(self.home + "-proc", ignore_errors=True)

    def trim(self, dry_run=False):
        return g.trim_caches(self.home, dry_run=dry_run, proc=self.proc)

    def test_three_copies_of_one_unit_keep_the_newest(self):
        for h, t in ((H1, 1000), (H2, 3000), (H3, 2000)):
            self.t.unit("gm-core", h, mtime=t)
        expected = self.t.bytes_of("gm-core", H1) + self.t.bytes_of("gm-core", H3)
        nbytes, skipped, lines = self.trim()
        self.assertEqual(skipped, [])
        self.assertEqual(nbytes, expected)
        self.assertTrue(self.t.has("gm-core", H2))
        self.assertFalse(self.t.has("gm-core", H1))
        self.assertFalse(self.t.has("gm-core", H3))
        self.assertEqual(sorted(os.listdir(os.path.join(self.t.profile, "deps"))),
                         ["gm_core-%s.d" % H2, "libgm_core-%s.rlib" % H2])

    def test_dry_run_removes_nothing(self):
        self.t.unit("gm-core", H1, mtime=1000)
        self.t.unit("gm-core", H2, mtime=2000)
        nbytes, _, lines = self.trim(dry_run=True)
        self.assertEqual(nbytes, self.t.bytes_of("gm-core", H1))
        self.assertTrue(self.t.has("gm-core", H1))
        self.assertIn("would clear", lines[0])

    def test_a_lib_and_its_test_are_both_kept(self):
        self.t.unit("gm-core", H1, kind="lib", mtime=1000)
        self.t.unit("gm-core", H2, kind="test-lib", mtime=2000)
        self.assertEqual(self.trim()[0], 0)
        self.assertTrue(self.t.has("gm-core", H1) and self.t.has("gm-core", H2))

    def test_check_and_build_copies_are_both_kept(self):
        # clippy's check-mode unit and the real build differ in profile.
        self.t.unit("gm-core", H1, profile=1, mtime=1000)
        self.t.unit("gm-core", H2, profile=2, mtime=9000)
        self.assertEqual(self.trim()[0], 0)

    def test_an_older_copy_a_kept_unit_still_uses_stays(self):
        # Two copies of syn in one build (different features): the newer
        # one wins its group, but the kept app still depends on the older.
        old_syn = self.t.unit("syn", H1, mtime=1000)
        self.t.unit("syn", H2, mtime=2000)
        self.t.unit("app", H3, mtime=3000, deps=[old_syn])
        self.t.unit("syn", H4, mtime=500)
        self.trim()
        self.assertTrue(self.t.has("syn", H1))
        self.assertTrue(self.t.has("syn", H2))
        self.assertFalse(self.t.has("syn", H4))

    def test_a_held_cargo_lock_skips_the_profile(self):
        import fcntl
        self.t.unit("gm-core", H1, mtime=1000)
        self.t.unit("gm-core", H2, mtime=2000)
        lock = os.path.join(self.t.profile, ".cargo-lock")
        fd = os.open(lock, os.O_RDWR | os.O_CREAT)
        try:
            fcntl.flock(fd, fcntl.LOCK_EX)
            # flock locks belong to the open file: another open sees it held.
            nbytes, skipped, lines = self.trim()
        finally:
            os.close(fd)
        self.assertEqual((nbytes, skipped), (0, ["proj/target/debug"]))
        self.assertIn("in use", lines[0])
        self.assertTrue(self.t.has("gm-core", H1))
        # Released: the next run trims.
        expected = self.t.bytes_of("gm-core", H1)
        self.assertEqual(self.trim()[0], expected)

    def test_a_running_program_under_the_profile_skips_it(self):
        self.t.unit("gm-core", H1, mtime=1000)
        self.t.unit("gm-core", H2, mtime=2000)
        pid = os.path.join(self.proc, "4242")
        os.makedirs(os.path.join(pid, "fd"))
        os.symlink(os.path.join(self.t.profile, "examples", "gm-sandbox"), os.path.join(pid, "exe"))
        os.symlink("/somewhere/else", os.path.join(pid, "cwd"))
        with open(os.path.join(pid, "comm"), "w") as f:
            f.write("gm-sandbox\n")
        nbytes, skipped, lines = self.trim()
        self.assertEqual(skipped, ["proj/target/debug"])
        self.assertIn("gm-sandbox", lines[0])
        self.assertTrue(self.t.has("gm-core", H1))

    def test_incremental_keeps_each_crates_latest_run(self):
        keep_a = self.t.incremental("gm_core-aaa", 100000)
        keep_b = self.t.incremental("gm_core-bbb", 100000 - 600)  # same run (test variant)
        old = self.t.incremental("gm_core-ccc", 100000 - 7200)
        other = self.t.incremental("gimbald-ddd", 5000)  # another crate's only folder
        nbytes, _, lines = self.trim()
        for d in (keep_a, keep_b, other):
            self.assertTrue(os.path.isdir(d), d)
        self.assertFalse(os.path.exists(old))
        self.assertIn("1 old incremental", lines[0])

    def test_other_folders_and_top_level_files_are_untouched(self):
        self.t.unit("gm-core", H1, mtime=1000)
        self.t.unit("gm-core", H2, mtime=2000)
        keep = [os.path.join(self.t.profile, "gimbal-manager"),
                os.path.join(self.t.profile, "libgm_core.rlib"),
                os.path.join(self.t.target, "tmp", "x-%s" % H1),
                os.path.join(self.t.target, "test-scratch", "libgm_core-%s.rlib" % H1),
                os.path.join(self.home, "notcargo", "deps", "a-%s" % H1)]
        for p in keep:
            os.makedirs(os.path.dirname(p), exist_ok=True)
            open(p, "w").close()
        with open(os.path.join(self.home, "notcargo", "CACHEDIR.TAG"), "wb") as f:
            f.write(g.CACHEDIR_SIGNATURE)
        self.trim()
        for p in keep + [os.path.join(self.t.target, "CACHEDIR.TAG")]:
            self.assertTrue(os.path.exists(p), p)
        self.assertEqual(g.find_cargo_targets(self.home, mounts=set()), [self.t.target])

    def test_one_folder_only(self):
        self.t.unit("gm-core", H1, mtime=1000)
        self.t.unit("gm-core", H2, mtime=2000)
        other = FakeTarget(os.path.join(self.home, "other"))
        other.unit("gm-core", H1, mtime=1000)
        other.unit("gm-core", H2, mtime=2000)
        g.trim_caches(self.home, proc=self.proc, root=self.t.target)
        self.assertFalse(self.t.has("gm-core", H1))
        self.assertTrue(other.has("gm-core", H1))
        g.trim_caches(self.home, proc=self.proc, root=os.path.join(self.home, "other"))
        self.assertFalse(other.has("gm-core", H1))


class ProcessesUsing(unittest.TestCase):
    """HANDOFF-18 fix 2: a fake /proc tree."""

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.proc = os.path.join(self.tmp.name, "proc")
        self.dir = "/home/kyle/proj/target/debug"

    def tearDown(self):
        self.tmp.cleanup()

    def pid(self, n, comm, cwd="/home/kyle", exe="/run/current-system/sw/bin/bash", fds=(), maps=""):
        d = os.path.join(self.proc, str(n))
        os.makedirs(os.path.join(d, "fd"))
        os.symlink(cwd, os.path.join(d, "cwd"))
        os.symlink(exe, os.path.join(d, "exe"))
        for i, target in enumerate(fds):
            os.symlink(target, os.path.join(d, "fd", str(i)))
        with open(os.path.join(d, "maps"), "w") as f:
            f.write(maps)
        with open(os.path.join(d, "comm"), "w") as f:
            f.write(comm + "\n")

    def test_nothing_under_the_folder(self):
        self.pid(1, "bash")
        self.assertEqual(g.processes_using(self.dir, self.proc), [])

    def test_the_program_itself(self):
        self.pid(1, "gm-sandbox", exe=self.dir + "/examples/gm-sandbox")
        self.assertEqual(g.processes_using(self.dir, self.proc), ["gm-sandbox"])

    def test_a_deleted_program_still_counts(self):
        self.pid(1, "old", exe=self.dir + "/deps/app-1111111111111111 (deleted)")
        self.assertEqual(g.processes_using(self.dir, self.proc), ["old"])

    def test_a_mapped_library(self):
        maps = ("7f00-7f10 r-xp 00000000 00:1f 123 /nix/store/x-glibc/lib/libc.so.6\n"
                "7f20-7f30 r-xp 00000000 00:1f 456 %s/deps/libplugin-22.so\n" % self.dir)
        self.pid(1, "host", maps=maps)
        self.assertEqual(g.processes_using(self.dir, self.proc), ["host"])

    def test_working_folder_and_open_files_as_before(self):
        self.pid(1, "cargo", cwd=self.dir)
        self.pid(2, "rustc", fds=[self.dir + "/deps/x.rmeta"])
        self.pid(3, "vim", fds=["/home/kyle/proj/target/debugger.txt"])
        self.assertEqual(g.processes_using(self.dir, self.proc), ["cargo", "rustc"])


class Measuring(unittest.TestCase):
    """The hourly reading never makes Btrfs scan the drive; the measurement
    does, once each time it's asked for."""

    SIZE = 1000 * 10**9

    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.free, self.total, self.count, self.rescans = 500 * 10**9, 60 * 10**9, 3, 0
        for name, value in (("STATE_DIR", tmp.name), ("run", self.run_fake),
                            ("need_config", lambda: {"t": T})):
            self.addCleanup(setattr, g, name, getattr(g, name))
            setattr(g, name, value)

    def run_fake(self, args, check=True, input=None):
        class Done:
            stdout, stderr, returncode = "", "", 0
        if args[0] == "snapper" and "list" in args:
            used = "used-space" in args[-1]
            self.assertEqual("--disable-used-space" in args, not used)
            self.rescans += used
            Done.stdout = json.dumps({"home": [{"number": 0}] + [
                dict({"number": n, "date": "2026-12-24 10:00:00"}, **({"used-space": 5} if used else {}))
                for n in range(1, self.count + 1)]})
        elif args[:3] == ["btrfs", "qgroup", "show"]:
            Done.stdout = "Qgroupid Referenced Exclusive\n1/0 99 %d\n" % self.total
        elif args[:3] == ["btrfs", "filesystem", "usage"]:
            Done.stdout = "    Device size:  %d\n    Free (estimated):  %d (min: 1)\n" % (self.SIZE, self.free)
        else:
            raise AssertionError(args)
        return Done

    def space(self):
        return g.read_json(g.space_file())

    def test_the_hourly_reading(self):
        g.cmd_measure([])
        self.assertEqual(self.rescans, 1)
        first = self.space()
        self.assertEqual(first, {"time": first["time"], "snapshots": 3, "bytes": 60 * 10**9, "measured": True,
                                 "fsSize": self.SIZE, "fsFree": 500 * 10**9, "state": "ok"})
        # An hour later: another snapshot, the drive nearly full.
        self.free, self.total, self.count = 100 * 10**9, 90 * 10**9, 4
        g.cmd_space([])
        self.assertEqual(self.rescans, 1)
        self.assertEqual(self.space(), dict(first, snapshots=4, fsFree=100 * 10**9, state="low"))
        self.free = 500 * 10**9
        g.cmd_space([])
        self.assertEqual(self.space()["state"], "ok")

    def test_large_snapshots_stay_a_warning_until_measured_again(self):
        self.total = 200 * 10**9
        g.cmd_measure([])
        g.cmd_space([])
        self.assertEqual(self.space()["state"], "low")

    def test_a_new_system_is_measured_once(self):
        g.cmd_space([])
        self.assertEqual(self.rescans, 1)
        self.assertEqual(self.space()["bytes"], 60 * 10**9)
        g.cmd_space([])
        self.assertEqual(self.rescans, 1)


if __name__ == "__main__":
    unittest.main()
