#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""gimbal-snapshots: keep /home snapshots useful (handoff 12).

Root commands (systemd services, or `gimbal snapshots ...` through sudo):
  space            read the free space and count the snapshots (hourly, at
                   once); write space.json with the last measured total
  measure          measure the space the snapshots use, which makes Btrfs go
                   through the whole drive (up to a minute); write space.json
  check            the daily check: growth flags, what caused them, large new
                   files, build-output folders left out of snapshots
  exclude DIR      turn a folder in the user's home into its own subvolume
  free DIR [--yes] delete the snapshots that keep DIR's deleted data; --yes
                   skips the typed answer (Gimbal Manager asked already)
User commands:
  trim-caches [--dry-run] [FOLDER]
                   clear old build files from Cargo's target folders (all in
                   your home, or those in FOLDER), keeping the latest build;
                   the daily check runs it as the user
  show             what `gimbal snapshots` prints
  suggest          folders worth leaving out of snapshots
  status-line      the line `gimbal status` prints
  notify           show desktop notifications for new findings

Settings come from /etc/gimbal/snapshots.json, written by storage.nix.
Only folder names and sizes are ever written out, never file contents.
"""

import fcntl
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time
from datetime import datetime

CONFIG_FILE = os.environ.get("GIMBAL_SNAPSHOTS_CONFIG", "/etc/gimbal/snapshots.json")
STATE_DIR = os.environ.get("GIMBAL_SNAPSHOTS_STATE", "/var/lib/gimbal-snapshots")
SNAPSHOTS_DIR = "/home/.snapshots"
SNAPPER_CONFIG = "home"
CACHEDIR_SIGNATURE = b"Signature: 8a477f597d28d172789f06886806bc55"
MODEL_SUFFIXES = (".gguf", ".safetensors", ".onnx", ".pt", ".ckpt")
# The root of a Btrfs subvolume always has this inode number.
SUBVOLUME_ROOT_INODE = 256

DEFAULTS = {
    "lowSnapshotFraction": 0.10,
    "lowFreeFraction": 0.15,
    "growthFactor": 5.0,
    "growthMinBytes": 2 * 10**9,
    "growthEarlyBytes": 5 * 10**9,
    "growthHistoryDays": 14,
    "perSnapshotBytes": 5 * 10**9,
    "largeFileBytes": 2 * 10**9,
    "modelFileBytes": 500 * 10**6,
    "suggestFolderBytes": 10**9,
    "attributionShare": 0.6,
    "historyDays": 60,
    "firstWindowSeconds": 25 * 3600,
}


class Refusal(Exception):
    """A plain-words reason to stop without changing anything."""


# ---------------------------------------------------------------- helpers


def human(n):
    n = float(n)
    for unit in ("bytes", "KB", "MB", "GB", "TB"):
        if abs(n) < 1000 or unit == "TB":
            if unit == "bytes":
                return "%d bytes" % n
            return ("%.1f %s" % (n, unit)).replace(".0 ", " ")
        n /= 1000
    return "%d" % n


def load_config():
    try:
        with open(CONFIG_FILE) as f:
            cfg = json.load(f)
    except FileNotFoundError:
        return None
    merged = dict(DEFAULTS)
    merged.update(cfg.get("thresholds") or {})
    cfg["t"] = merged
    return cfg


def need_config():
    cfg = load_config()
    if cfg is None:
        raise Refusal("Snapshots are off on this computer.")
    return cfg


def run(args, check=True, input=None):
    return subprocess.run(args, check=check, capture_output=True, text=True, input=input)


def write_json(path, data, mode=0o644, uid=None, gid=None):
    tmp = path + ".tmp"
    fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, mode)
    with os.fdopen(fd, "w") as f:
        json.dump(data, f, indent=1, sort_keys=True)
        f.write("\n")
    os.chmod(tmp, mode)
    if uid is not None:
        os.chown(tmp, uid, gid)
    os.rename(tmp, path)


def read_json(path, default=None):
    try:
        with open(path) as f:
            return json.load(f)
    except (FileNotFoundError, json.JSONDecodeError, PermissionError):
        return default


def user_dir(uid):
    return os.path.join(STATE_DIR, "user-%d" % uid)


def check_file(uid):
    return os.path.join(user_dir(uid), "check.json")


def space_file():
    return os.path.join(STATE_DIR, "space.json")


def is_subvolume(path):
    try:
        st = os.lstat(path)
    except FileNotFoundError:
        return False
    return st.st_ino == SUBVOLUME_ROOT_INODE and os.path.isdir(path) and not os.path.islink(path)


def folder_size(path):
    """Apparent size of a folder, staying on its own subvolume."""
    total = 0
    try:
        dev = os.lstat(path).st_dev
    except OSError:
        return 0
    stack = [path]
    while stack:
        d = stack.pop()
        try:
            with os.scandir(d) as it:
                for e in it:
                    try:
                        st = e.stat(follow_symlinks=False)
                    except OSError:
                        continue
                    if e.is_dir(follow_symlinks=False):
                        if st.st_dev == dev:
                            stack.append(e.path)
                    elif e.is_file(follow_symlinks=False):
                        total += st.st_size
        except OSError:
            continue
    return total


# ----------------------------------------------------- the dump stream (S8)

_ESCAPES = {"a": 7, "b": 8, "e": 27, "f": 12, "n": 10, "r": 13, "t": 9, "v": 11, " ": 32, "\\": 92}


def split_dump_line(line):
    """Split one `btrfs receive --dump` line into fields, undoing its escapes.

    Paths are printed with `\\ ` for spaces, `\\\\` for backslashes, letter
    escapes for control characters and `\\ooo` octal for other bytes.
    """
    fields = []
    cur = bytearray()
    started = False
    i = 0
    raw = line.rstrip("\n")
    while i < len(raw):
        c = raw[i]
        if c == "\\" and i + 1 < len(raw):
            nxt = raw[i + 1]
            if nxt in _ESCAPES:
                cur.append(_ESCAPES[nxt])
                i += 2
            elif re.match(r"[0-7]{3}", raw[i + 1:i + 4]):
                cur.append(int(raw[i + 1:i + 4], 8))
                i += 4
            else:
                cur.extend(nxt.encode())
                i += 2
            started = True
        elif c in " \t":
            if started:
                fields.append(os.fsdecode(bytes(cur)))
                cur = bytearray()
                started = False
            i += 1
        else:
            cur.extend(c.encode("utf-8", "surrogateescape"))
            started = True
            i += 1
    if started:
        fields.append(os.fsdecode(bytes(cur)))
    return fields


def _strip_snapshot(path):
    """'./snapshot/kyle/x' -> 'kyle/x' (the first component names the snapshot)."""
    if path.startswith("./"):
        path = path[2:]
    parts = path.split("/", 1)
    return parts[1].rstrip("/") if len(parts) > 1 else ""


class PairDiff:
    """What changed between two read-only snapshots, from Btrfs' metadata.

    removed:  path in the OLDER snapshot -> bytes the older snapshot keeps
              because the file was deleted, truncated or overwritten
    written:  path in the NEWER snapshot -> bytes newly written to a file
              that didn't exist before
    """

    def __init__(self, old_root, size_of=None):
        self.old_root = old_root
        self.size_of = size_of or self._lstat_size
        self.alias = {}
        self.removed = {}
        self.written = {}
        self._replaced_cap = {}

    def _lstat_size(self, rel):
        try:
            st = os.lstat(os.path.join(self.old_root, rel))
        except OSError:
            return 0, 1
        if not os.path.isfile(os.path.join(self.old_root, rel)) or os.path.islink(os.path.join(self.old_root, rel)):
            return 0, 1
        return st.st_size, max(1, st.st_nlink)

    def resolve(self, path):
        """('old', path-in-older-snapshot) or ('new', None)."""
        probe = path
        rest = ""
        while True:
            if probe in self.alias:
                kind, origin = self.alias[probe]
                if kind == "new":
                    return ("new", None)
                return ("old", origin + rest if origin else rest.lstrip("/"))
            if "/" not in probe:
                break
            probe, tail = probe.rsplit("/", 1)
            rest = "/" + tail + rest
        return ("old", path)

    def _rename(self, src, dst):
        target = self.resolve(src)
        moved = {}
        for key in list(self.alias):
            if key.startswith(src + "/"):
                moved[dst + key[len(src):]] = self.alias.pop(key)
        self.alias.pop(src, None)
        self.alias[dst] = target
        self.alias.update(moved)

    def _add_removed(self, origin, nbytes):
        if nbytes <= 0:
            return
        cap = self._replaced_cap.get(origin)
        if cap is None:
            size, nlink = self.size_of(origin)
            cap = size // nlink
        nbytes = min(nbytes, cap)
        self._replaced_cap[origin] = cap - nbytes
        if nbytes > 0:
            self.removed[origin] = self.removed.get(origin, 0) + nbytes

    def feed(self, line):
        f = split_dump_line(line)
        if len(f) < 2:
            return
        cmd, path = f[0], _strip_snapshot(f[1])
        args = {}
        for a in f[2:]:
            if "=" in a:
                k, v = a.split("=", 1)
                args[k] = v
        if cmd == "rename" and "dest" in args:
            self._rename(path, _strip_snapshot(args["dest"]))
        elif cmd in ("mkfile", "mkdir", "mknod", "mkfifo", "mksock", "symlink", "link"):
            self.alias[path] = ("new", None)
        elif cmd == "unlink":
            kind, origin = self.resolve(path)
            if kind == "old":
                size, nlink = self.size_of(origin)
                self._add_removed(origin, size // nlink)
            self.alias.pop(path, None)
        elif cmd in ("update_extent", "write", "clone"):
            try:
                offset, length = int(args.get("offset", 0)), int(args.get("len", 0))
            except ValueError:
                return
            kind, origin = self.resolve(path)
            if kind == "old":
                old_size, _ = self.size_of(origin)
                over = max(0, min(offset + length, old_size) - offset)
                self._add_removed(origin, over)
                if cmd != "clone" and length > over:
                    self.written[path] = self.written.get(path, 0) + (length - over)
            elif cmd != "clone":
                self.written[path] = self.written.get(path, 0) + length
        elif cmd == "truncate":
            kind, origin = self.resolve(path)
            if kind == "old":
                try:
                    new_size = int(args.get("size", 0))
                except ValueError:
                    return
                old_size, _ = self.size_of(origin)
                self._add_removed(origin, old_size - new_size)


def diff_snapshots(old, new, send_cmd=None, dump_cmd=None):
    """Run `btrfs send --no-data -p OLD NEW | btrfs receive --dump`.

    `btrfs receive --dump` exits as soon as it reads the stream's end command.
    `btrfs send` copies the kernel's stream to stdout with splice() until that
    returns 0, and an end-of-stream splice into a pipe nobody reads any more
    raises SIGPIPE (fs/splice.c checks for readers first). So whenever receive
    finished first, send died of SIGPIPE after a complete stream and the pair
    was skipped. We keep our own copy of the pipe's read end and drain it, so
    send always ends normally, and any real failure still shows.
    """
    send_cmd = send_cmd or ["btrfs", "send", "-q", "--no-data", "-p", old, new]
    dump_cmd = dump_cmd or ["btrfs", "receive", "--dump"]
    with tempfile.TemporaryFile() as send_err, tempfile.TemporaryFile() as dump_err:
        send = subprocess.Popen(send_cmd, stdout=subprocess.PIPE, stderr=send_err)
        dump = None
        try:
            dump = subprocess.Popen(dump_cmd, stdin=send.stdout, stdout=subprocess.PIPE,
                                    stderr=dump_err, text=True, errors="surrogateescape")
            pd = PairDiff(old)
            for line in dump.stdout:
                pd.feed(line)
            dump.wait()
            while send.stdout.read(65536):
                pass
            send.wait()
        except BaseException:
            for p in (dump, send):
                if p is not None and p.poll() is None:
                    p.kill()
                    p.wait()
            raise
        finally:
            send.stdout.close()
            if dump is not None:
                dump.stdout.close()
        if send.returncode != 0 or dump.returncode != 0:
            send_err.seek(0)
            dump_err.seek(0)
            detail = " ".join((send_err.read() + dump_err.read()).decode(errors="replace").split())
            raise RuntimeError("btrfs send failed for %s -> %s (send %d, receive %d)%s"
                               % (old, new, send.returncode, dump.returncode,
                                  ": " + detail if detail else ""))
    return pd


def main_folder(bytes_by_path, share):
    """The deepest folder holding at least `share` of all the bytes."""
    total = sum(bytes_by_path.values())
    if total <= 0:
        return "", 0
    node = []
    while True:
        children = {}
        for p, b in bytes_by_path.items():
            parts = p.split("/")
            if len(parts) > len(node) + 1 and parts[:len(node)] == node:
                child = parts[len(node)]
                children[child] = children.get(child, 0) + b
        if not children:
            break
        child, b = max(children.items(), key=lambda kv: kv[1])
        if b < share * total:
            break
        node.append(child)
    folder = "/".join(node)
    inside = sum(b for p, b in bytes_by_path.items() if p.startswith(folder + "/") or not folder)
    return folder, inside


# ------------------------------------------------------------ measurements


def snapper_list(used=False):
    """The snapshots, oldest first. With `used`, also each one's own space:
    snapper then runs a full Btrfs quota rescan, 26 to 54 s on a 1 TB drive."""
    columns = "number,date,cleanup,description" + (",used-space" if used else "")
    out = run(["snapper", "--jsonout", "-c", SNAPPER_CONFIG, "list"]
              + ([] if used else ["--disable-used-space"]) + ["--columns", columns]).stdout
    data = json.loads(out).get(SNAPPER_CONFIG, [])
    snaps = []
    for s in data:
        if s.get("number", 0) == 0:
            continue
        date = s.get("date") or ""
        try:
            ts = datetime.strptime(date, "%Y-%m-%d %H:%M:%S").timestamp()
        except ValueError:
            ts = 0
        snaps.append({"number": s["number"], "time": ts, "date": date,
                      "used": int(s.get("used-space") or 0)})
    snaps.sort(key=lambda s: s["number"])
    return snaps


def qgroup_total():
    """Exclusive bytes of the snapshots' qgroup (1/0), and whether it's trustworthy."""
    p = run(["btrfs", "qgroup", "show", "--raw", "/home"], check=False)
    consistent = "inconsistent" not in p.stderr
    for line in p.stdout.splitlines():
        cols = line.split()
        if cols and cols[0] == "1/0" and len(cols) >= 3:
            return int(cols[2]), consistent
    return 0, False


def fs_usage():
    out = run(["btrfs", "filesystem", "usage", "-b", "/home"]).stdout
    size = free = 0
    for line in out.splitlines():
        line = line.strip()
        if line.startswith("Device size:"):
            size = int(line.split()[-1])
        elif line.startswith("Free (estimated):"):
            free = int(line.split()[2])
    return size, free


def write_space(cfg, count, measured=None):
    """Writes space.json: the free space now, and the snapshots' total as
    `measured` (bytes, consistent, time) says, or as it was last measured.
    False without either."""
    t = cfg["t"]
    os.makedirs(STATE_DIR, exist_ok=True)
    size, free = fs_usage()
    # The hourly reading must not put an older total back over a new one.
    with open(os.path.join(STATE_DIR, ".space.lock"), "w") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        if measured is None:
            last = read_json(space_file(), {}) or {}
            if not last.get("time"):
                return False
            measured = (last.get("bytes", 0), last.get("measured", False), last["time"])
        total, consistent, when = measured
        low = size > 0 and (total > t["lowSnapshotFraction"] * size or free < t["lowFreeFraction"] * size)
        write_json(space_file(), {
            # When `bytes` was measured; the rest is from now.
            "time": when,
            "snapshots": count,
            "bytes": total,
            "measured": consistent,
            "fsSize": size,
            "fsFree": free,
            "state": "low" if low else "ok",
        }, 0o644)
    return True


def measure(cfg):
    """The full measurement: (snapshots, their total, whether it's trustworthy)."""
    snaps = snapper_list(used=True)
    total, consistent = qgroup_total()
    write_space(cfg, len(snaps), (total, consistent, int(time.time())))
    return snaps, total, consistent


def cmd_measure(args):
    _, total, _ = measure(need_config())
    print("Snapshots use %s." % human(total))
    return 0


def cmd_space(args):
    cfg = need_config()
    # Nothing measured yet, on a new system: once, in full.
    if not write_space(cfg, len(snapper_list())):
        measure(cfg)
    return 0


# ---------------------------------------------------- exclude (S4, S6, S9)


def user_home(cfg, name=None):
    import pwd
    name = name or os.environ.get("SUDO_USER") or cfg["user"]
    pw = pwd.getpwnam(name)
    return pw.pw_name, pw.pw_dir, pw.pw_uid, pw.pw_gid


def resolve_in_home(home, path):
    if not os.path.isabs(path):
        path = os.path.join(os.environ.get("GIMBAL_CALLER_PWD") or os.getcwd(), path)
    real = os.path.realpath(path)
    home_real = os.path.realpath(home)
    if real == home_real or not real.startswith(home_real + "/"):
        raise Refusal("%s isn't a folder inside your home folder." % path)
    return real


def _proc_path(link):
    """A /proc link or maps path without the kernel's " (deleted)" mark."""
    return link[:-len(" (deleted)")] if link.endswith(" (deleted)") else link


def processes_using(path, proc="/proc"):
    """Names of programs running from, or with a file or working folder
    under, `path`: the working folder, open files, the program itself
    (`exe`) and the files it has mapped (shared libraries, HANDOFF-18)."""
    users = set()
    prefix = path + "/"
    for pid in os.listdir(proc):
        if not pid.isdigit():
            continue
        base = os.path.join(proc, pid)
        links = []
        for name in ("cwd", "exe"):
            try:
                links.append(_proc_path(os.readlink(os.path.join(base, name))))
            except OSError:
                pass
        try:
            for fd in os.listdir(os.path.join(base, "fd")):
                try:
                    links.append(_proc_path(os.readlink(os.path.join(base, "fd", fd))))
                except OSError:
                    pass
        except OSError:
            pass
        try:
            with open(os.path.join(base, "maps"), errors="surrogateescape") as f:
                for line in f:
                    cols = line.rstrip("\n").split(None, 5)
                    if len(cols) == 6 and cols[5].startswith("/"):
                        links.append(_proc_path(cols[5]))
        except OSError:
            pass
        if any(link == path or link.startswith(prefix) for link in links):
            try:
                with open(os.path.join(base, "comm")) as f:
                    users.add(f.read().strip())
            except OSError:
                users.add("process %s" % pid)
    return sorted(users)


def tree_listing(root):
    """(relative path, kind, size) for everything below root, links not followed."""
    items = set()
    dev = os.lstat(root).st_dev
    for dirpath, dirnames, filenames in os.walk(root):
        rel_dir = os.path.relpath(dirpath, root)
        for d in list(dirnames):
            full = os.path.join(dirpath, d)
            st = os.lstat(full)
            if os.path.islink(full):
                items.add((os.path.normpath(os.path.join(rel_dir, d)), "link", 0))
                dirnames.remove(d)
                continue
            if st.st_dev != dev:
                raise Refusal("%s holds another subvolume (%s). Gimbal can't move that safely."
                              % (root, os.path.join(rel_dir, d)))
            items.add((os.path.normpath(os.path.join(rel_dir, d)), "dir", 0))
        for name in filenames:
            full = os.path.join(dirpath, name)
            st = os.lstat(full)
            kind = "link" if os.path.islink(full) else "file"
            items.add((os.path.normpath(os.path.join(rel_dir, name)), kind,
                       st.st_size if kind == "file" else 0))
    return items


def convert_to_subvolume(path):
    """Make `path` its own subvolume with identical contents. Raises Refusal."""
    if not os.path.isdir(path) or os.path.islink(path):
        raise Refusal("%s isn't a folder." % path)
    if is_subvolume(path):
        raise Refusal("%s is already left out of snapshots." % path)
    if path.startswith(SNAPSHOTS_DIR + "/") or path == SNAPSHOTS_DIR:
        raise Refusal("That's where the snapshots themselves live.")
    using = processes_using(path)
    if using:
        raise Refusal("%s is in use by %s. Close %s first."
                      % (path, ", ".join(using), "it" if len(using) == 1 else "them"))
    new, old = path + ".gimbal-new", path + ".gimbal-old"
    if os.path.lexists(old):
        raise Refusal("%s is left from an earlier attempt. Check it and remove it first." % old)
    if os.path.lexists(new):
        if is_subvolume(new):
            run(["btrfs", "subvolume", "delete", new])
        else:
            raise Refusal("%s already exists. Check it and remove it first." % new)
    before = tree_listing(path)
    st = os.lstat(path)
    run(["btrfs", "subvolume", "create", new])
    try:
        run(["cp", "-a", "--reflink=always", path + "/.", new + "/"])
        after = tree_listing(new)
        if after != before:
            raise Refusal("The copy of %s didn't match the original, so nothing was changed." % path)
        os.chown(new, st.st_uid, st.st_gid)
        os.chmod(new, st.st_mode & 0o7777)
        os.utime(new, ns=(st.st_atime_ns, st.st_mtime_ns))
        if processes_using(path):
            raise Refusal("%s started being used during the copy, so nothing was changed." % path)
    except BaseException:
        run(["btrfs", "subvolume", "delete", new], check=False)
        raise
    os.rename(path, old)
    os.rename(new, path)
    # The old folder's data is shared with the new copy (reflinks), so this
    # frees nothing and loses nothing.
    shutil.rmtree(old)
    return len([i for i in before if i[1] == "file"]), sum(i[2] for i in before)


def valid_cachedir_tag(path):
    try:
        with open(os.path.join(path, "CACHEDIR.TAG"), "rb") as f:
            return f.read(len(CACHEDIR_SIGNATURE)) == CACHEDIR_SIGNATURE
    except OSError:
        return False


def find_cache_folders(home):
    """Folders below home marked with a valid CACHEDIR.TAG, on home's own subvolume."""
    found = []
    dev = os.lstat(home).st_dev
    stack = [home]
    while stack:
        d = stack.pop()
        try:
            entries = list(os.scandir(d))
        except OSError:
            continue
        names = {e.name for e in entries}
        if d != home and "CACHEDIR.TAG" in names and valid_cachedir_tag(d):
            found.append(d)
            continue
        for e in entries:
            try:
                if e.is_dir(follow_symlinks=False) and e.stat(follow_symlinks=False).st_dev == dev:
                    stack.append(e.path)
            except OSError:
                continue
    return sorted(found)


def excluded_folders(home):
    """Subvolumes inside home (folders left out of snapshots), relative to home."""
    out = []
    dev = os.lstat(home).st_dev
    stack = [home]
    while stack:
        d = stack.pop()
        try:
            entries = list(os.scandir(d))
        except OSError:
            continue
        for e in entries:
            try:
                if not e.is_dir(follow_symlinks=False):
                    continue
                st = e.stat(follow_symlinks=False)
            except OSError:
                continue
            if st.st_dev != dev:
                if st.st_ino == SUBVOLUME_ROOT_INODE:
                    out.append(os.path.relpath(e.path, home))
                continue
            stack.append(e.path)
    return sorted(out)


# ------------------------------------------- trim-caches (HANDOFF-18)
#
# Cargo never deletes anything from target/. A new version or Cargo.lock
# gives every changed unit a new hash, and the old copy stays. Each profile
# folder (debug, release, ...) keeps, per build unit, only its newest copy
# and every copy the kept ones still depend on; incremental/ keeps each
# crate's folders from its latest run. A wrong guess only costs a rebuild.

UNIT_HASH = re.compile(r"^(?P<name>.+)-(?P<hash>[0-9a-f]{16})$")
INCREMENTAL_WINDOW = 3600
TRIM_PARTS = (".fingerprint", "deps", "build", "examples")


def mount_points():
    points = set()
    try:
        with open("/proc/self/mountinfo") as f:
            for line in f:
                cols = line.split()
                if len(cols) > 4:
                    points.add(cols[4].replace("\\040", " "))
    except OSError:
        pass
    return points


def cargo_profiles(target):
    """Profile folders of a Cargo target folder: debug, release, custom
    profiles, and <triple>/<profile> for other targets."""
    out = []
    for first in sorted(os.listdir(target)):
        p = os.path.join(target, first)
        if not os.path.isdir(p) or os.path.islink(p):
            continue
        if os.path.isdir(os.path.join(p, ".fingerprint")):
            out.append(p)
            continue
        try:
            inner = sorted(os.listdir(p))
        except OSError:
            continue
        for second in inner:
            q = os.path.join(p, second)
            if os.path.isdir(q) and not os.path.islink(q) and os.path.isdir(os.path.join(q, ".fingerprint")):
                out.append(q)
    return out


def find_cargo_targets(home, mounts=None, include_root=False):
    """Cargo target folders below home: a valid CACHEDIR.TAG and a profile
    folder with .fingerprint/. Unlike find_cache_folders this goes into the
    subvolumes the check made (they have their own st_dev), but never into
    other mounts."""
    mounts = mount_points() if mounts is None else mounts
    found = []
    stack = [home]
    while stack:
        d = stack.pop()
        try:
            entries = list(os.scandir(d))
        except OSError:
            continue
        if ((d != home or include_root) and any(e.name == "CACHEDIR.TAG" for e in entries)
                and valid_cachedir_tag(d)):
            if cargo_profiles(d):
                found.append(d)
            continue
        for e in entries:
            try:
                if e.is_dir(follow_symlinks=False) and e.path not in mounts:
                    stack.append(e.path)
            except OSError:
                continue
    return sorted(found)


def cargo_lock_held(profile):
    """True while a Cargo build holds the profile's lock (a non-blocking
    flock that fails); released at once."""
    import fcntl
    try:
        fd = os.open(os.path.join(profile, ".cargo-lock"), os.O_RDONLY | os.O_CLOEXEC)
    except OSError:
        return False
    try:
        fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except BlockingIOError:
        return True
    except OSError:
        return False
    finally:
        os.close(fd)
    return False


def read_units(profile):
    """Every build unit in .fingerprint/: hash -> its name, the kinds of its
    JSON files, newest mtime, settings, the fingerprints it depends on and
    its own fingerprints."""
    units = {}
    fp = os.path.join(profile, ".fingerprint")
    for entry in os.listdir(fp):
        m = UNIT_HASH.match(entry)
        d = os.path.join(fp, entry)
        if not m or not os.path.isdir(d) or os.path.islink(d):
            continue
        unit = {"name": m.group("name"), "hash": m.group("hash"), "stems": set(), "mtime": 0.0,
                "settings": set(), "deps": set(), "own": set()}
        try:
            files = os.listdir(d)
        except OSError:
            continue
        for fn in files:
            full = os.path.join(d, fn)
            try:
                unit["mtime"] = max(unit["mtime"], os.lstat(full).st_mtime)
            except OSError:
                continue
            if fn.endswith(".json"):
                stem = fn[:-5]
                unit["stems"].add(stem)
                data = read_json(full, {}) or {}
                # Units that differ in these are different builds (check vs
                # build, tests, other flags), never old copies of each other.
                unit["settings"].add((stem, str(data.get("profile")), str(data.get("compile_kind")),
                                      json.dumps(data.get("rustflags"), sort_keys=True)))
                for dep in data.get("deps") or []:
                    if isinstance(dep, list) and dep and isinstance(dep[-1], int):
                        unit["deps"].add(dep[-1])
        for stem in unit["stems"]:
            try:
                with open(os.path.join(d, stem)) as f:
                    # Cargo writes the u64 as hex of its little-endian bytes.
                    unit["own"].add(int.from_bytes(bytes.fromhex(f.read().strip()), "little"))
            except (OSError, ValueError):
                pass
        if unit["stems"]:
            units[unit["hash"]] = unit
    return units


def stale_units(units):
    """Hashes of old copies: per (name, kinds, settings) the newest copy is
    kept, and so is every unit a kept unit depends on."""
    groups = {}
    for h, u in units.items():
        key = (u["name"], frozenset(u["settings"]))
        best = groups.get(key)
        if best is None or u["mtime"] > units[best]["mtime"]:
            groups[key] = h
    by_fingerprint = {}
    for h, u in units.items():
        for v in u["own"]:
            by_fingerprint.setdefault(v, set()).add(h)
    keep = set()
    todo = list(groups.values())
    while todo:
        h = todo.pop()
        if h in keep:
            continue
        keep.add(h)
        for v in units[h]["deps"]:
            todo.extend(by_fingerprint.get(v, ()))
    return sorted(set(units) - keep)


def incremental_stale(profile, window=INCREMENTAL_WINDOW):
    """incremental/ folders older than an hour before their crate's newest."""
    inc = os.path.join(profile, "incremental")
    try:
        names = os.listdir(inc)
    except OSError:
        return []
    by_crate = {}
    for n in names:
        full = os.path.join(inc, n)
        if "-" not in n or not os.path.isdir(full) or os.path.islink(full):
            continue
        newest = os.lstat(full).st_mtime
        try:
            for e in os.scandir(full):
                newest = max(newest, e.stat(follow_symlinks=False).st_mtime)
        except OSError:
            pass
        by_crate.setdefault(n.rsplit("-", 1)[0], []).append((newest, full))
    out = []
    for folders in by_crate.values():
        top = max(t for t, _ in folders)
        out.extend(p for t, p in folders if t < top - window)
    return sorted(out)


def path_bytes(path):
    """Bytes a file or folder holds on its own (hard links shared out)."""
    try:
        st = os.lstat(path)
    except OSError:
        return 0
    if not os.path.isdir(path) or os.path.islink(path):
        return st.st_size // max(1, st.st_nlink) if os.path.isfile(path) else 0
    total = 0
    for dirpath, _, filenames in os.walk(path):
        for fn in filenames:
            try:
                s = os.lstat(os.path.join(dirpath, fn))
            except OSError:
                continue
            if not os.path.islink(os.path.join(dirpath, fn)):
                total += s.st_size // max(1, s.st_nlink)
    return total


def trim_plan(profile):
    """(paths to remove, old copies, old incremental folders) for one profile."""
    units = read_units(profile)
    stale = set(stale_units(units))
    paths = []
    if stale:
        pattern = re.compile(r"^.+-(?P<hash>[0-9a-f]{16})(\..*)?$")
        for part in TRIM_PARTS:
            d = os.path.join(profile, part)
            try:
                names = os.listdir(d)
            except OSError:
                continue
            for n in names:
                m = pattern.match(n)
                if m and m.group("hash") in stale:
                    paths.append(os.path.join(d, n))
    inc = incremental_stale(profile)
    return sorted(paths) + inc, len(stale), len(inc)


def remove_path(path):
    if os.path.isdir(path) and not os.path.islink(path):
        shutil.rmtree(path, ignore_errors=True)
    else:
        try:
            os.unlink(path)
        except FileNotFoundError:
            pass


def trim_caches(home, dry_run=False, proc="/proc", root=None):
    """Trim every Cargo target folder under home (or under root, a folder in
    it). Returns (bytes, skipped profiles relative to home, per-folder lines)."""
    total, skipped, lines = 0, [], []
    targets = (find_cargo_targets(root, include_root=True) if root else find_cargo_targets(home))
    for target in targets:
        for profile in cargo_profiles(target):
            rel = os.path.relpath(profile, home)
            if cargo_lock_held(profile):
                skipped.append(rel)
                lines.append("%s: in use (a build is running)" % rel)
                continue
            using = processes_using(profile, proc)
            if using:
                skipped.append(rel)
                lines.append("%s: in use by %s" % (rel, ", ".join(using)))
                continue
            paths, copies, inc = trim_plan(profile)
            nbytes = 0
            for p in paths:
                size = path_bytes(p)
                if not dry_run:
                    remove_path(p)
                    # Count only what really went (a file the user can't
                    # remove stays).
                    size -= path_bytes(p) if os.path.lexists(p) else 0
                nbytes += size
            total += nbytes
            if paths:
                lines.append("%s: %s %s (%d old build copies, %d old incremental folders)"
                             % (rel, "would clear" if dry_run else "cleared", human(nbytes), copies, inc))
            else:
                lines.append("%s: nothing old" % rel)
    return total, skipped, lines


def cmd_trim_caches(args):
    dry_run = "--dry-run" in args
    as_json = "--json" in args
    rest = [a for a in args if a not in ("--dry-run", "--json")]
    if len(rest) > 1 or any(a.startswith("-") for a in rest):
        raise Refusal("Usage: gimbal-snapshots trim-caches [--dry-run] [FOLDER]")
    if os.geteuid() == 0:
        raise Refusal("Run gimbal-snapshots trim-caches as yourself, without sudo.")
    home = os.path.realpath(os.path.expanduser("~"))
    root = resolve_in_home(home, rest[0]) if rest else None
    total, skipped, lines = trim_caches(home, dry_run=dry_run, root=root)
    if as_json:
        print(json.dumps({"bytes": total, "skipped": skipped}))
        return 0
    for line in lines:
        print(line)
    print("%s %s of old build files." % ("Would clear" if dry_run else "Cleared", human(total)))
    return 0


def trim_as_user(name, home, uid, gid):
    """The check runs as root: trim as the user, whose files they are."""
    env = {"HOME": home, "USER": name, "LOGNAME": name, "PATH": os.environ.get("PATH", "/usr/bin:/bin"),
           "LANG": "C.UTF-8"}
    p = subprocess.run([sys.executable, os.path.abspath(__file__), "trim-caches", "--json"],
                       capture_output=True, text=True, env=env, cwd=home,
                       user=uid, group=gid, extra_groups=[], check=False)
    if p.returncode != 0:
        raise RuntimeError("trim-caches failed (%d): %s" % (p.returncode, p.stderr.strip()[-300:]))
    data = json.loads(p.stdout.strip().splitlines()[-1])
    return int(data.get("bytes", 0)), list(data.get("skipped") or [])


def cmd_exclude(args):
    cfg = need_config()
    if not args:
        return cmd_suggest([])
    if os.geteuid() != 0:
        raise Refusal("Leaving a folder out needs your password: run gimbal snapshots exclude.")
    name, home, uid, gid = user_home(cfg)
    path = resolve_in_home(home, args[0])
    files, nbytes = convert_to_subvolume(path)
    rel = os.path.relpath(path, home)
    print("Left %s out of snapshots (%d files, %s). New snapshots won't include it." % (rel, files, human(nbytes)))
    print("Earlier snapshots still hold its old contents until they age out (up to a month),")
    print("or until you run: gimbal snapshots free %s" % rel)
    refresh_user_summary(cfg, name, home, uid, gid)
    return 0


# ------------------------------------------------------------- the check


def append_history(entry, keep_days):
    path = os.path.join(STATE_DIR, "history.jsonl")
    lines = []
    try:
        with open(path) as f:
            lines = [json.loads(x) for x in f if x.strip()]
    except (FileNotFoundError, json.JSONDecodeError):
        lines = []
    lines.append(entry)
    cutoff = entry["time"] - keep_days * 86400
    lines = [x for x in lines if x.get("time", 0) >= cutoff]
    tmp = path + ".tmp"
    fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, "w") as f:
        for x in lines:
            f.write(json.dumps(x, sort_keys=True) + "\n")
    os.rename(tmp, path)
    return lines


def growth_flag(history, t):
    """(growth bytes, limit) when the newest entry's growth is abnormal, else None.

    Growth is the change in the snapshots' total own space since the entry
    before. Normal is the median of the earlier days' growth (shrinking days
    count as no growth).
    """
    if len(history) < 2:
        return None
    totals = [h["bytes"] for h in history]
    deltas = [max(0, b - a) for a, b in zip(totals, totals[1:])]
    today = deltas[-1]
    earlier = deltas[:-1][-int(t["growthHistoryDays"]):]
    if len(earlier) < 3:
        limit = t["growthEarlyBytes"]
    else:
        s = sorted(earlier)
        mid = len(s) // 2
        median = s[mid] if len(s) % 2 else (s[mid - 1] + s[mid]) / 2
        limit = max(t["growthFactor"] * median, t["growthMinBytes"])
    if today > limit:
        return today, limit
    return None


def is_model_file(path):
    low = path.lower()
    if low.endswith(MODEL_SUFFIXES):
        return True
    return low.endswith(".bin") and os.path.exists(os.path.join(os.path.dirname(path), "config.json"))


def look_ahead(written, home, user_prefix, t, excluded):
    """Large new files that still exist, grouped by folder."""
    groups = {}
    for p, _ in written.items():
        if not p.startswith(user_prefix):
            continue
        rel = p[len(user_prefix):]
        full = os.path.join(home, rel)
        try:
            st = os.lstat(full)
        except OSError:
            continue
        if not os.path.isfile(full) or os.path.islink(full):
            continue
        model = is_model_file(full)
        if st.st_size < (t["modelFileBytes"] if model else t["largeFileBytes"]):
            continue
        folder = os.path.dirname(rel)
        if any(folder == e or folder.startswith(e + "/") for e in excluded):
            continue
        g = groups.setdefault(folder, {"folder": folder, "bytes": 0, "files": 0, "models": 0})
        g["bytes"] += st.st_size
        g["files"] += 1
        g["models"] += 1 if model else 0
    return sorted(groups.values(), key=lambda g: -g["bytes"])


def known_big_folders(cfg):
    return list(cfg.get("bigFolders") or []) + list(cfg.get("modelFolders") or [])


def suggestions_for(cfg, home, excluded, extra):
    t = cfg["t"]
    seen = set()
    out = []

    def inside_excluded(rel):
        return any(rel == e or rel.startswith(e + "/") for e in excluded)

    for item in extra:
        rel = item["folder"]
        if rel in seen or inside_excluded(rel):
            continue
        seen.add(rel)
        out.append(item)
    for rel in known_big_folders(cfg):
        full = os.path.join(home, rel)
        if rel in seen or inside_excluded(rel) or not os.path.isdir(full) or os.path.islink(full):
            continue
        size = folder_size(full)
        if size >= t["suggestFolderBytes"]:
            seen.add(rel)
            out.append({"folder": rel, "bytes": size, "why": "known"})
    return out


def refresh_user_summary(cfg, name, home, uid, gid, update=None):
    """Rewrite the user's check.json, keeping findings, with fresh folder lists."""
    os.makedirs(user_dir(uid), exist_ok=True)
    os.chown(user_dir(uid), uid, gid)
    os.chmod(user_dir(uid), 0o700)
    data = read_json(check_file(uid), {}) or {}
    if update:
        data.update(update)
    excluded = excluded_folders(home)
    data["excluded"] = excluded
    keep = [s for s in data.get("lookAhead", [])
            if not any(s["folder"] == e or s["folder"].startswith(e + "/") for e in excluded)]
    data["lookAhead"] = keep
    extra = [dict(s, why="model files" if s.get("models") else "large files") for s in keep]
    extra += [{"folder": f, "bytes": 0, "why": "build output in use"} for f in data.get("cachesSkipped", [])]
    data["suggestions"] = suggestions_for(cfg, home, excluded, extra)
    data["user"] = name
    write_json(check_file(uid), data, 0o600, uid, gid)
    return data


def cmd_check(args):
    cfg = need_config()
    t = cfg["t"]
    os.makedirs(STATE_DIR, exist_ok=True)
    name, home, uid, gid = user_home(cfg, cfg["user"])
    now = int(time.time())
    state = read_json(os.path.join(STATE_DIR, "check-state.json"), {}) or {}

    # 1. Measure (S7): the day's one full measurement.
    snaps, total, consistent = measure(cfg)
    history = append_history({"time": now, "bytes": total, "measured": consistent,
                              "snapshots": {str(s["number"]): s["used"] for s in snaps}},
                             int(t["historyDays"]))

    # 3 + 4. Compare consecutive snapshots taken since the last check (S8, S10).
    last = int(state.get("lastNumber", 0))
    pairs = []
    for a, b in zip(snaps, snaps[1:]):
        if b["number"] <= last:
            continue
        if not last and b["time"] < now - t["firstWindowSeconds"]:
            continue
        pairs.append((a, b))
    removed, written = {}, {}
    home_in_snapshot = os.path.relpath(home, "/home")
    user_prefix = home_in_snapshot + "/"
    started = time.time()
    for a, b in pairs:
        pa = os.path.join(SNAPSHOTS_DIR, str(a["number"]), "snapshot")
        pb = os.path.join(SNAPSHOTS_DIR, str(b["number"]), "snapshot")
        try:
            pd = diff_snapshots(pa, pb)
        except (RuntimeError, OSError) as e:
            print("skipped %s -> %s: %s" % (a["number"], b["number"], e), file=sys.stderr)
            continue
        for p, n in pd.removed.items():
            removed[p] = removed.get(p, 0) + n
        for p, n in pd.written.items():
            written[p] = written.get(p, 0) + n
    compare_seconds = round(time.time() - started, 2)
    if snaps:
        state["lastNumber"] = snaps[-1]["number"]

    findings = []
    excluded = excluded_folders(home)

    # 2. Flag (S7): total growth, and any single large snapshot.
    flag = growth_flag(history, t) if consistent else None
    user_removed = {p[len(user_prefix):]: n for p, n in removed.items() if p.startswith(user_prefix)}
    if flag:
        folder, inside = main_folder(user_removed, t["attributionShare"])
        findings.append({"id": "growth-%d" % now, "kind": "growth", "bytes": flag[0],
                         "limit": flag[1], "folder": folder, "keptBytes": inside,
                         "time": now})
    seen_big = set(state.get("bigSnapshots", []))
    for s in snaps:
        if s["used"] > t["perSnapshotBytes"] and s["number"] not in seen_big:
            seen_big.add(s["number"])
            if not flag:
                folder, inside = main_folder(user_removed, t["attributionShare"])
                findings.append({"id": "snapshot-%d" % s["number"], "kind": "snapshot",
                                 "number": s["number"], "date": s["date"], "bytes": s["used"],
                                 "folder": folder, "keptBytes": inside, "time": now})
    state["bigSnapshots"] = sorted(n for n in seen_big if any(s["number"] == n for s in snaps))

    # 4. Look ahead (S10).
    ahead = look_ahead(written, home, user_prefix, t, excluded)
    old_ahead = {g["folder"] for g in (read_json(check_file(uid), {}) or {}).get("lookAhead", [])}
    for g in ahead:
        if g["folder"] not in old_ahead:
            findings.append(dict(g, id="large-%s-%d" % (g["folder"], now), kind="large", time=now))

    # 5. Build output (S6).
    converted, skipped = [], []
    if cfg.get("autoExcludeCaches"):
        for d in find_cache_folders(home):
            try:
                convert_to_subvolume(d)
                converted.append(os.path.relpath(d, home))
            except Refusal as e:
                skipped.append(os.path.relpath(d, home))
                print("skipped %s: %s" % (d, e), file=sys.stderr)
            except (OSError, subprocess.CalledProcessError) as e:
                skipped.append(os.path.relpath(d, home))
                print("failed %s: %s" % (d, e), file=sys.stderr)

    # 5b. Old build files (HANDOFF-18), as the user.
    trimmed, trim_skipped = 0, []
    if cfg.get("trimCaches", True):
        try:
            trimmed, trim_skipped = trim_as_user(name, home, uid, gid)
        except (RuntimeError, OSError, ValueError) as e:
            print("trimming build caches failed: %s" % e, file=sys.stderr)

    # 6. Write.
    prev = read_json(check_file(uid), {}) or {}
    all_findings = (prev.get("findings") or []) + findings
    all_findings = [f for f in all_findings if f.get("time", 0) >= now - 30 * 86400]
    lookahead = {g["folder"]: g for g in (prev.get("lookAhead") or [])}
    for g in ahead:
        lookahead[g["folder"]] = g
    refresh_user_summary(cfg, name, home, uid, gid, {
        "time": now,
        "findings": all_findings,
        "lookAhead": list(lookahead.values()),
        "cachesConverted": converted,
        "cachesSkipped": skipped,
        "cachesTrimmedBytes": trimmed,
        "cachesTrimSkipped": trim_skipped,
        "compared": len(pairs),
        "compareSeconds": compare_seconds,
        "measured": consistent,
    })
    write_json(os.path.join(STATE_DIR, "check-state.json"), state, 0o600)
    cmd_space([])
    print("checked %d snapshot pairs in %.1f s; %d findings; caches converted %d, skipped %d; "
          "old build files cleared %s, %d in use"
          % (len(pairs), compare_seconds, len(findings), len(converted), len(skipped),
             human(trimmed), len(trim_skipped)))
    return 0


# ------------------------------------------------------------------ free


def snapshots_holding(rel, home, snaps):
    """Snapshots keeping data under home/rel that's gone or different now."""
    holding = []
    unique = {}
    for s in snaps:
        root = os.path.join(SNAPSHOTS_DIR, str(s["number"]), "snapshot", os.path.relpath(home, "/home"), rel)
        if not os.path.isdir(root) or os.path.islink(root):
            continue
        held = 0
        for dirpath, _, filenames in os.walk(root):
            for fn in filenames:
                full = os.path.join(dirpath, fn)
                try:
                    st = os.lstat(full)
                except OSError:
                    continue
                if not os.path.isfile(full) or os.path.islink(full):
                    continue
                sub = os.path.relpath(full, root)
                live = os.path.join(home, rel, sub)
                try:
                    lst = os.lstat(live)
                    same = (lst.st_ino == st.st_ino and lst.st_size == st.st_size
                            and lst.st_mtime_ns == st.st_mtime_ns)
                except OSError:
                    same = False
                if not same:
                    held += st.st_size
                    unique[(sub, st.st_ino, st.st_size, st.st_mtime_ns)] = st.st_size
        if held:
            holding.append(dict(s, held=held))
    return holding, sum(unique.values())


def free_args(args):
    """FOLDER and whether --yes was given (Gimbal Manager's Storage page
    asks its own question first, M16 ST7)."""
    yes = "--yes" in args
    rest = [a for a in args if a != "--yes"]
    if len(rest) != 1:
        raise Refusal("Usage: gimbal snapshots free FOLDER")
    return rest[0], yes


def cmd_free(args):
    cfg = need_config()
    arg, yes = free_args(args)
    if os.geteuid() != 0:
        raise Refusal("Freeing snapshot space needs your password: run gimbal snapshots free FOLDER.")
    name, home, uid, gid = user_home(cfg)
    home = os.path.realpath(home)
    # The folder may be gone already (a deleted model folder), so this can't
    # rely on realpath of the folder itself: absolute, relative to where the
    # command was run, or relative to the home folder (as `show` prints it).
    if os.path.isabs(arg):
        path = os.path.normpath(arg)
    elif os.path.lexists(arg):
        path = os.path.normpath(os.path.join(os.getcwd(), arg))
    else:
        path = os.path.normpath(os.path.join(home, arg))
    if os.path.lexists(path):
        path = os.path.realpath(path)
    if not path.startswith(home + "/"):
        raise Refusal("%s isn't inside your home folder." % arg)
    rel = os.path.relpath(path, home)
    snaps = snapper_list()
    holding, nbytes = snapshots_holding(rel, home, snaps)
    if not holding:
        print("No snapshot keeps deleted or changed files from %s." % rel)
        return 0
    print("These snapshots keep %s of files from %s that are deleted or changed now:" % (human(nbytes), rel))
    for s in holding:
        print("  %-24s keeps %s" % (s["date"], human(s["held"])))
    print("Deleting them frees about %s. It also deletes everything else those snapshots hold," % human(nbytes))
    print("so you can't get files back from those times anymore.")
    if yes:
        answer = "yes"
    else:
        sys.stdout.write("Type yes to delete %s: " % ("this snapshot" if len(holding) == 1
                                                     else "these %d snapshots" % len(holding)))
        sys.stdout.flush()
        answer = sys.stdin.readline().strip()
    if answer != "yes":
        print("Nothing was deleted.")
        return 1
    print("Measuring and deleting. This can take a minute or two.", flush=True)
    _, before, _ = measure(cfg)
    run(["snapper", "-c", SNAPPER_CONFIG, "delete", "--sync"] + [str(s["number"]) for s in holding])
    done = "Deleted %d snapshot%s." % (len(holding), "" if len(holding) == 1 else "s")
    try:
        _, after, _ = measure(cfg)
        done += " Snapshots now use %s (was %s)." % (human(after), human(before))
    except (OSError, ValueError, subprocess.CalledProcessError) as e:
        print("measuring afterwards failed: %s" % e, file=sys.stderr)
    print(done)
    return 0


# --------------------------------------------------------- user commands


def describe_finding(f):
    folder = f.get("folder") or "your home folder"
    if f["kind"] in ("growth", "snapshot"):
        head = ("Snapshots grew by %s" % human(f["bytes"]) if f["kind"] == "growth"
                else "The snapshot from %s holds %s of its own" % (f.get("date", ""), human(f["bytes"])))
        if f.get("keptBytes"):
            body = ("Mostly from %s: %s of deleted or replaced files the snapshots are still keeping."
                    % (folder, human(f["keptBytes"])))
        else:
            body = "Gimbal couldn't tell which folder caused it."
        return head, body
    what = "model files" if f.get("models") else "large files"
    return ("%s of new %s" % (human(f["bytes"]), what),
            "In %s. They can probably be downloaded again, so they don't need snapshots." % folder)


def cmd_show(args):
    cfg = load_config()
    if cfg is None:
        print("Snapshots are off on this computer.")
        return 0
    space = read_json(space_file(), {}) or {}
    data = read_json(check_file(os.getuid()), {}) or {}
    if space:
        line = "Snapshots: %d, using %s" % (space.get("snapshots", 0), human(space.get("bytes", 0)))
        if space.get("state") == "low":
            line += " (low on space)"
        print(line + "; %s free on the disk." % human(space.get("fsFree", 0)))
        age = int(time.time() - space.get("time", 0)) // 3600
        if age >= 1:
            print("Their space was measured %s ago. Now: gimbal snapshots measure"
                  % ("an hour" if age == 1 else "%d hours" % age if age < 48 else "%d days" % (age // 24)))
    else:
        print("Snapshots: not measured yet.")
    print("Kept: hourly for a day, daily for a week, weekly for a month.")
    excluded = data.get("excluded")
    if excluded is not None:
        print("\nLeft out of snapshots:")
        for e in excluded or ["(nothing)"]:
            print("  " + e)
    recent = [f for f in data.get("findings") or [] if f.get("time", 0) >= time.time() - 7 * 86400]
    if recent:
        print("\nFound in the last week:")
        for f in recent:
            head, body = describe_finding(f)
            print("  %s. %s" % (head, body))
            if f.get("folder"):
                if f["kind"] in ("growth", "snapshot"):
                    print("    Free that space:      gimbal snapshots free '%s'" % f["folder"])
                print("    Leave it out later:   gimbal snapshots exclude '%s'" % f["folder"])
    sugg = data.get("suggestions") or []
    if sugg:
        print("\nWorth leaving out of snapshots (run gimbal snapshots exclude FOLDER):")
        for s in sugg:
            size = (" (%s)" % human(s["bytes"])) if s.get("bytes") else ""
            print("  %s%s: %s" % (s["folder"], size, s.get("why", "")))
    if data.get("cachesConverted"):
        print("\nBuild output left out automatically on the last check:")
        for c in data["cachesConverted"]:
            print("  " + c)
    if data.get("cachesTrimmedBytes"):
        print("\nOld build files cleared: %s" % human(data["cachesTrimmedBytes"]))
    return 0


def cmd_suggest(args):
    cfg = load_config()
    if cfg is None:
        print("Snapshots are off on this computer.")
        return 0
    data = read_json(check_file(os.getuid()), {}) or {}
    sugg = data.get("suggestions") or []
    if not sugg:
        print("No suggestions right now. Folders already left out:")
        for e in data.get("excluded") or ["(nothing yet)"]:
            print("  " + e)
        return 0
    print("Folders worth leaving out of snapshots:")
    for s in sugg:
        size = (" (%s)" % human(s["bytes"])) if s.get("bytes") else ""
        print("  %s%s: %s" % (s["folder"], size, s.get("why", "")))
    print("Run: gimbal snapshots exclude FOLDER")
    return 0


def cmd_status_line(args):
    if load_config() is None:
        return 0
    space = read_json(space_file(), {}) or {}
    if not space:
        print("Snapshots: not measured yet")
        return 0
    line = "Snapshots: %d, using %s" % (space.get("snapshots", 0), human(space.get("bytes", 0)))
    if space.get("state") == "low":
        line += " (low on space)"
    print(line)
    return 0


def notify_state_path():
    base = os.environ.get("XDG_STATE_HOME") or os.path.expanduser("~/.local/state")
    return os.path.join(base, "gimbal", "snapshot-notify.json")


def send_notification(title, body, details):
    cmd = ["notify-send", "--app-name=Gimbal", "--icon=drive-harddisk", title, body]
    if details:
        cmd[1:1] = ["--action=details=Show details", "--wait"]
        return subprocess.Popen(cmd, stdout=subprocess.PIPE, text=True)
    subprocess.run(cmd, check=False)
    return None


def cmd_notify(args):
    if load_config() is None:
        return 0
    path = notify_state_path()
    state = read_json(path, {}) or {}
    space = read_json(space_file(), {}) or {}
    data = read_json(check_file(os.getuid()), {}) or {}
    shown = set(state.get("shown", []))
    pending = []
    if space.get("state") == "low" and state.get("space") != "low":
        pending.append(("Snapshots are using a lot of space",
                        "Many of your files changed recently, or the disk is nearly full. Gimbal is "
                        "keeping every snapshot so you can still get earlier versions back. If you "
                        "didn't expect large changes, don't delete anything yet."))
    if space:
        state["space"] = space.get("state")
    for f in data.get("findings") or []:
        if f["id"] in shown or f.get("time", 0) < time.time() - 7 * 86400:
            continue
        shown.add(f["id"])
        head, body = describe_finding(f)
        pending.append((head, body + " Run gimbal snapshots to see what to do."))
    state["shown"] = sorted(shown)[-200:]
    os.makedirs(os.path.dirname(path), exist_ok=True)
    write_json(path, state, 0o600)
    waiting = [send_notification(h, b, details=True) for h, b in pending[:3]]
    terminal = os.environ.get("GIMBAL_TERMINAL", "ghostty")
    for p in waiting:
        if p is None:
            continue
        out, _ = p.communicate()
        if out.strip() == "details":
            open_details(terminal)
    return 0


def details_command(terminal, systemd_run):
    """The command that opens TERMINAL running `gimbal snapshots`.

    The notifier is a systemd user service, so anything it starts stays in
    its cgroup and is killed when it exits (KillMode=control-group): a
    terminal started directly closed at once (handoff 13). Through
    systemd-run the terminal is a unit of its own.
    """
    cmd = [terminal, "-e", "sh", "-c",
           "gimbal snapshots; echo; printf 'Press Enter to close. '; read _"]
    if systemd_run:
        cmd = [systemd_run, "--user", "--quiet", "--collect", "--"] + cmd
    return cmd


def open_details(terminal):
    systemd_run = shutil.which("systemd-run")
    cmd = details_command(terminal, systemd_run)
    if systemd_run:
        # Wait for systemd-run: it returns once the unit has started, and it
        # would be killed with this service if it were still asking.
        subprocess.run(cmd, check=False, timeout=30)
    else:
        subprocess.Popen(cmd, start_new_session=True)


COMMANDS = {
    "space": cmd_space,
    "measure": cmd_measure,
    "check": cmd_check,
    "exclude": cmd_exclude,
    "free": cmd_free,
    "show": cmd_show,
    "suggest": cmd_suggest,
    "status-line": cmd_status_line,
    "notify": cmd_notify,
    "trim-caches": cmd_trim_caches,
}


def main(argv):
    if len(argv) < 2 or argv[1] not in COMMANDS:
        print(__doc__.strip())
        return 2
    try:
        return COMMANDS[argv[1]](argv[2:]) or 0
    except Refusal as e:
        print("gimbal: %s" % e, file=sys.stderr)
        return 1
    except subprocess.CalledProcessError as e:
        detail = (e.stderr or "").strip().splitlines()
        print("gimbal: %s failed%s" % (" ".join(map(str, e.cmd[:3])),
                                       (": " + detail[-1]) if detail else ""), file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main(sys.argv))
