# SPDX-License-Identifier: GPL-3.0-or-later
"""Unit tests for gimbal_snapshots (run on every package build)."""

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


if __name__ == "__main__":
    unittest.main()
