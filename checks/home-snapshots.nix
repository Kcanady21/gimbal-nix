# Handoff 12: home snapshots that survive a bad day. Run with
#   nix build .#checks.x86_64-linux.home-snapshots
#
# A Btrfs /home on a second disk, storage.nix with snapshots on, and the clock
# moved by hand so Snapper's timeline sees hours and days pass. Sizes are
# scaled down from the brief (a 600 MB "model" instead of 4 GB) with matching
# thresholds; the rules are the same.
{ pkgs, ... }:

pkgs.testers.nixosTest {
  name = "home-snapshots";

  nodes.machine = { lib, pkgs, ... }: {
    imports = [ ../storage.nix ../gimbal-command.nix ];

    # The options storage.nix and gimbal-command.nix read from other Gimbal
    # modules. gimbal-command.nix names Gimbal Manager's package (for
    # gimbal-client, since P5e); this test only drives snapshots, so an
    # empty stand-in will do.
    options.gimbal.user = lib.mkOption { type = lib.types.str; };
    options.gimbal.live = lib.mkOption { type = lib.types.bool; default = false; };
    options.services.gimbald.package = lib.mkOption {
      type = lib.types.package;
      default = pkgs.emptyDirectory;
    };

    config = {
      gimbal.user = "kyle";
      gimbal.snapshots.enable = true;
      gimbal.snapshots.thresholds = {
        growthEarlyBytes = 400000000;
        growthMinBytes = 150000000;
        perSnapshotBytes = 3000000000;
        largeFileBytes = 150000000;
        modelFileBytes = 50000000;
        suggestFolderBytes = 100000000;
      };
      users.users.kyle = { isNormalUser = true; uid = 1000; };
      users.users.bob = { isNormalUser = true; uid = 1001; };

      virtualisation.memorySize = 2048;
      virtualisation.emptyDiskImages = [ 8192 ];
      services.timesyncd.enable = false;
      environment.systemPackages = [ pkgs.btrfs-progs pkgs.python3 pkgs.jq ];

      # The test drives every snapshot and check by hand.
      systemd.timers.snapper-timeline.enable = false;
      systemd.timers.snapper-cleanup.enable = false;
      systemd.timers.gimbal-snapshot-check.enable = false;
    };
  };

  testScript = ''
    import json, re, shlex, time

    OLD_CONFIG = """SUBVOLUME="/home"
    FSTYPE="btrfs"
    QGROUP="1/0"
    SPACE_LIMIT="0.01"
    TIMELINE_CREATE="yes"
    TIMELINE_CLEANUP="yes"
    TIMELINE_LIMIT_HOURLY="0"
    TIMELINE_LIMIT_DAILY="0-7"
    TIMELINE_LIMIT_WEEKLY="0-4"
    TIMELINE_LIMIT_MONTHLY="0"
    TIMELINE_LIMIT_YEARLY="0"
    NUMBER_CLEANUP="yes"
    NUMBER_LIMIT="0-10"
    NUMBER_LIMIT_IMPORTANT="0-4"
    """

    def sh(cmd):
        return machine.succeed(cmd)

    def at(stamp):
        sh(f"date -s {shlex.quote(stamp)} >/dev/null")

    def snap():
        out = sh("snapper -c home create -p -c timeline -d timeline").strip()
        return int(out)

    def numbers():
        data = json.loads(sh("snapper --jsonout -c home list"))["home"]
        return [s["number"] for s in data if s["number"] != 0]

    def delete_all():
        ns = numbers()
        if ns:
            sh("snapper -c home delete --sync " + " ".join(map(str, ns)))
        sh("btrfs quota rescan -W /home")

    def as_kyle(cmd):
        return sh("su kyle -s /bin/sh -c " + shlex.quote(cmd))

    def qtotal():
        sh("btrfs quota rescan -W /home")
        m = re.search(r"^1/0\s+\d+\s+(\d+)", sh("btrfs qgroup show --raw /home"), re.M)
        assert m is not None, "no 1/0 qgroup"
        return int(m.group(1))

    def check():
        sh("btrfs quota rescan -W /home")
        print(sh("gimbal-snapshots check"))
        return json.loads(sh("cat /var/lib/gimbal-snapshots/user-1000/check.json"))

    machine.wait_for_unit("multi-user.target")

    with subtest("a Btrfs /home"):
        sh("mkfs.btrfs -q -f /dev/vdb && mount /dev/vdb /home")
        sh("mkdir -p /home/kyle /home/bob && chown kyle:users /home/kyle && chown bob:users /home/bob")
        # tmpfiles' "v" makes a subvolume only when / is itself one, as on
        # Gimbal OS (@); this test VM's root is ext4, so make them by hand.
        sh("btrfs subvolume create /home/kyle/.cache /home/kyle/Downloads /home/.snapshots >/dev/null && chown kyle:users /home/kyle/.cache /home/kyle/Downloads && chmod 750 /home/.snapshots")
        sh("systemd-tmpfiles --create")
        sh("systemctl restart gimbal-home-snapshot-quota.service snapperd.service")
        sh("btrfs subvolume show /home/kyle/.cache >/dev/null")
        sh("btrfs subvolume show /home/kyle/Downloads >/dev/null")
        cfg = sh("cat /etc/snapper/configs/home")
        assert 'TIMELINE_LIMIT_HOURLY="24"' in cfg, cfg
        assert "SPACE_LIMIT" not in cfg, cfg

    with subtest("1. the bug, with handoff 06's settings (25f522b)"):
        target = sh("readlink -f /etc/snapper/configs/home").strip()
        sh("rm /etc/snapper/configs/home")
        sh("cat > /etc/snapper/configs/home <<'EOF'\n" + OLD_CONFIG + "EOF")
        sh("systemctl restart snapperd")
        as_kyle("mkdir -p ~/Pictures && for i in 1 2 3 4 5; do head -c 200000000 /dev/urandom > ~/Pictures/p$i.jpg; done")
        sums = as_kyle("cd ~/Pictures && sha256sum p*.jpg")
        before = []
        for day in range(1, 5):
            at(f"2026-11-0{day} 00:00:05")
            before.append(snap())
        at("2026-11-04 12:00:00")
        as_kyle("for i in 1 2 3 4 5; do head -c 200000000 /dev/urandom > ~/Pictures/p$i.jpg; done")
        after = snap()
        at("2026-11-04 18:00:00")
        sh("btrfs quota rescan -W /home")
        sh("snapper -c home cleanup timeline")
        left = numbers()
        print("old settings kept:", left, "of", before + [after])
        assert not any(n in left for n in before), f"expected the pre-rewrite snapshots to be deleted, kept {left}"
        sh("rm /etc/snapper/configs/home && ln -s " + target + " /etc/snapper/configs/home")
        sh("systemctl restart snapperd")
        delete_all()

    with subtest("2. the fix keeps them, and warns"):
        as_kyle("for i in 1 2 3 4 5; do head -c 200000000 /dev/urandom > ~/Pictures/p$i.jpg; done")
        sums = as_kyle("cd ~/Pictures && sha256sum p*.jpg")
        before = []
        for day in range(1, 5):
            at(f"2026-11-1{day} 00:00:05")
            before.append(snap())
        at("2026-11-14 12:00:00")
        as_kyle("for i in 1 2 3 4 5; do head -c 200000000 /dev/urandom > ~/Pictures/p$i.jpg; done")
        snap()
        at("2026-11-14 18:00:00")
        sh("btrfs quota rescan -W /home")
        sh("snapper -c home cleanup timeline")
        left = numbers()
        assert all(n in left for n in before), f"pre-rewrite snapshots deleted: {left}"
        sh(f"cd /home/.snapshots/{before[-1]}/snapshot/kyle/Pictures && echo {shlex.quote(sums)} | sha256sum -c -")
        sh("gimbal-snapshots measure")
        space = json.loads(sh("cat /var/lib/gimbal-snapshots/space.json"))
        print(space)
        assert space["state"] == "low", space
        assert sh("stat -c %a /var/lib/gimbal-snapshots/space.json").strip() == "644"
        line = sh("gimbal-snapshots status-line")
        assert "low on space" in line, line
        as_kyle("rm -f ~/Pictures/p*.jpg")
        delete_all()
        sh("gimbal-snapshots measure")
        assert json.loads(sh("cat /var/lib/gimbal-snapshots/space.json"))["state"] == "ok"

    with subtest("3. counts: 24 hourly, then daily and weekly"):
        made = []
        for h in range(30):
            day, hour = (21, h) if h < 24 else (22, h - 24)
            at(f"2026-11-{day} {hour:02d}:00:05")
            made.append(snap())
        at("2026-11-22 07:30:00")
        sh("snapper -c home cleanup timeline")
        left = numbers()
        print("kept", left)
        # 21st 00:00 is that day's (and week's) first; 01:00-05:00 aged out.
        assert made[0] in left
        assert not any(n in left for n in made[1:6]), left
        assert all(n in left for n in made[6:]), left
        delete_all()

    with subtest("4. gimbal snapshots exclude"):
        as_kyle("mkdir -p ~/Games/lib && head -c 30000000 /dev/urandom > ~/Games/lib/data.pak && echo hi > ~/Games/readme.txt && ln -s lib/data.pak ~/Games/link")
        sums = as_kyle("cd ~/Games && find . -type f -exec sha256sum {} + | sort")
        print(sh("gimbal snapshots exclude /home/kyle/Games"))
        assert sh("stat -c %i /home/kyle/Games").strip() == "256"
        assert as_kyle("cd ~/Games && find . -type f -exec sha256sum {} + | sort") == sums
        assert as_kyle("readlink ~/Games/link").strip() == "lib/data.pak"
        assert sh("stat -c %U /home/kyle/Games").strip() == "kyle"
        sh("test ! -e /home/kyle/Games.gimbal-old && test ! -e /home/kyle/Games.gimbal-new")
        n = snap()
        assert sh(f"ls -A /home/.snapshots/{n}/snapshot/kyle/Games").strip() == ""
        # Refusals, each leaving everything as it was.
        as_kyle("mkdir -p ~/Videos && echo x > ~/Videos/clip.mkv")
        machine.execute("su kyle -s /bin/sh -c 'exec sleep 600 < /home/kyle/Videos/clip.mkv' >/dev/null 2>&1 &")
        machine.wait_until_succeeds("pgrep -u kyle sleep")
        status, out = machine.execute("gimbal snapshots exclude /home/kyle/Videos 2>&1")
        assert status != 0 and "in use by sleep" in out, out
        assert sh("stat -c %i /home/kyle/Videos").strip() != "256"
        sh("pkill -u kyle sleep || true")
        for bad in ["/etc", "/home/kyle", "/home/kyle/.cache", "/home/bob"]:
            status, out = machine.execute(f"gimbal snapshots exclude {bad} 2>&1")
            assert status != 0, (bad, out)
        as_kyle("ln -s /etc ~/etc-link")
        status, out = machine.execute("gimbal snapshots exclude /home/kyle/etc-link 2>&1")
        assert status != 0 and "inside your home folder" in out, out
        delete_all()

    with subtest("5. build output (CACHEDIR.TAG) is left out by the daily check"):
        tag = "Signature: 8a477f597d28d172789f06886806bc55"
        as_kyle(f"mkdir -p ~/proj/target/debug ~/proj2/target && printf '{tag}' > ~/proj/target/CACHEDIR.TAG && printf '{tag}' > ~/proj2/target/CACHEDIR.TAG && head -c 5000000 /dev/urandom > ~/proj/target/debug/app && echo x > ~/proj2/target/held")
        machine.execute("su kyle -s /bin/sh -c 'exec sleep 600 < /home/kyle/proj2/target/held' >/dev/null 2>&1 &")
        machine.wait_until_succeeds("pgrep -u kyle sleep")
        at("2026-11-25 00:00:05")
        snap()
        data = check()
        assert "proj/target" in data["cachesConverted"], data
        assert "proj2/target" in data["cachesSkipped"], data
        assert sh("stat -c %i /home/kyle/proj/target").strip() == "256"
        assert sh("stat -c %i /home/kyle/proj2/target").strip() != "256"
        assert any(s["folder"] == "proj2/target" for s in data["suggestions"]), data["suggestions"]
        sh("pkill -u kyle sleep || true")
        # cargo clean deletes it; the next build makes a plain folder again.
        as_kyle("rm -rf ~/proj/target && mkdir -p ~/proj/target && printf '" + tag + "' > ~/proj/target/CACHEDIR.TAG")
        assert sh("stat -c %i /home/kyle/proj/target").strip() != "256"
        data = check()
        assert "proj/target" in data["cachesConverted"], data
        assert sh("stat -c %i /home/kyle/proj/target").strip() == "256"
        delete_all()

    with subtest("6. a deleted model is flagged, named and freed"):
        sh("rm -f /var/lib/gimbal-snapshots/history.jsonl /var/lib/gimbal-snapshots/check-state.json")
        as_kyle("mkdir -p ~/Documents/Strata/models ~/notes")
        for day in range(1, 6):
            at(f"2026-12-0{day} 00:00:05")
            as_kyle(f"head -c 5000000 /dev/urandom > ~/notes/n{day}.txt; rm -f ~/notes/n{day - 1}.txt")
            snap()
            check()
        at("2026-12-05 10:00:00")
        as_kyle("head -c 600000000 /dev/urandom > ~/Documents/Strata/models/try.gguf")
        snap()
        at("2026-12-05 11:00:00")
        as_kyle("rm ~/Documents/Strata/models/try.gguf")
        snap()
        at("2026-12-06 00:00:05")
        snap()
        data = check()
        growth = [f for f in data["findings"] if f["kind"] == "growth"]
        assert growth, data["findings"]
        f = growth[-1]
        print(f)
        assert f["folder"] == "Documents/Strata/models", f
        assert f["keptBytes"] >= 590000000, f
        shown = as_kyle("gimbal snapshots")
        print(shown)
        assert "Documents/Strata/models" in shown and "gimbal snapshots free" in shown
        out = sh("echo no | gimbal snapshots free Documents/Strata/models || true")
        assert "Nothing was deleted" in out, out
        kept = numbers()
        sh("btrfs quota rescan -W /home")
        q_before = qtotal()
        out = sh("echo yes | gimbal snapshots free Documents/Strata/models")
        print(out)
        # Only the 10:00 snapshot held it: it was deleted before 11:00.
        assert "Deleted 1 snapshot." in out, out
        gone = set(kept) - set(numbers())
        assert len(gone) == 1, (kept, numbers())
        sh("btrfs quota rescan -W /home")
        q_after = qtotal()
        assert q_before - q_after >= 590000000, (q_before, q_after)

    with subtest("7. heavy but normal growth isn't flagged"):
        total = qtotal()
        step = 300000000
        lines = []
        for i in range(15):
            lines.append(json.dumps({"time": 1700000000 + i * 86400,
                                     "bytes": total - 400000000 - (14 - i) * step}))
        sh("cat > /var/lib/gimbal-snapshots/history.jsonl <<'EOF'\n" + "\n".join(lines) + "\nEOF")
        as_kyle("head -c 400000000 /dev/urandom > ~/notes/big-but-normal.bin")
        at("2026-12-07 00:00:05")
        snap()
        as_kyle("rm ~/notes/big-but-normal.bin")
        snap()
        data = check()
        hist = sh("tail -2 /var/lib/gimbal-snapshots/history.jsonl")
        print(hist)
        new = [f for f in data["findings"] if f["kind"] == "growth" and f["id"] != growth[-1]["id"]]
        assert not new, new

    with subtest("8. look ahead: large new files are suggested before they're deleted"):
        as_kyle("mkdir -p ~/AI ~/Movies && head -c 60000000 /dev/urandom > ~/AI/small-model.gguf && head -c 200000000 /dev/urandom > ~/Movies/film.mkv && head -c 20000000 /dev/urandom > ~/notes/tiny.gguf")
        at("2026-12-07 03:00:05")
        snap()
        data = check()
        large = {f["folder"]: f for f in data["findings"] if f["kind"] == "large"}
        print(large)
        assert large.get("AI", {}).get("models") == 1, large
        assert "Movies" in large and large["Movies"]["models"] == 0, large
        assert "notes" not in large, large
        sugg = {s["folder"] for s in data["suggestions"]}
        assert {"AI", "Movies"} <= sugg, sugg

    with subtest("9. only the user can read their findings"):
        assert sh("stat -c %U:%a /var/lib/gimbal-snapshots/user-1000/check.json").strip() == "kyle:600"
        assert sh("stat -c %U:%a /var/lib/gimbal-snapshots/user-1000").strip() == "kyle:700"
        status, out = machine.execute("su bob -s /bin/sh -c 'cat /var/lib/gimbal-snapshots/user-1000/check.json' 2>&1")
        assert status != 0 and "Permission denied" in out, out

    with subtest("10. the daily check clears old build files as the user (HANDOFF-18)"):
        # proj/target is a subvolume since subtest 5. debug gets three
        # copies of one unit; release is locked by a running "build".
        as_kyle("mkdir -p ~/proj/target/release/.fingerprint && touch ~/proj/target/release/.cargo-lock")
        as_kyle(r"""python3 - <<'EOF'
    import json, os
    p = os.path.expanduser("~/proj/target/debug")
    for i, (h, t) in enumerate((("1111111111111111", 1000), ("2222222222222222", 3000), ("3333333333333333", 2000))):
        d = os.path.join(p, ".fingerprint", "app-" + h)
        os.makedirs(d)
        open(os.path.join(d, "lib-app"), "w").write((i + 1).to_bytes(8, "little").hex())
        json.dump({"profile": 1, "compile_kind": 0, "rustflags": [], "deps": []}, open(os.path.join(d, "lib-app.json"), "w"))
        os.makedirs(os.path.join(p, "deps"), exist_ok=True)
        f = os.path.join(p, "deps", "libapp-%s.rlib" % h)
        open(f, "wb").write(b"x" * 1000000)
        for x in (f, os.path.join(d, "lib-app"), os.path.join(d, "lib-app.json")):
            os.utime(x, (t, t))
    EOF""")
        # A root-owned old copy: the user can't remove it, root could. It
        # staying proves the check trimmed as the user.
        sh("mkdir /home/kyle/proj/target/debug/.fingerprint/app-4444444444444444 && cd /home/kyle/proj/target/debug/.fingerprint/app-4444444444444444 && printf 0500000000000000 > lib-app && echo '{\"profile\": 1, \"compile_kind\": 0, \"rustflags\": [], \"deps\": []}' > lib-app.json && touch -d @500 lib-app lib-app.json")
        machine.execute("su kyle -s /bin/sh -c 'exec flock /home/kyle/proj/target/release/.cargo-lock sleep 600' >/dev/null 2>&1 &")
        machine.wait_until_succeeds("pgrep -u kyle -x sleep")
        dry = as_kyle("gimbal-snapshots trim-caches --dry-run")
        print(dry)
        assert "proj/target/debug: would clear" in dry and "proj/target/release: in use" in dry, dry
        assert sh("ls /home/kyle/proj/target/debug/deps | wc -l").strip() == "3"
        status, out = machine.execute("gimbal-snapshots trim-caches 2>&1")
        assert status != 0 and "without sudo" in out, out
        data = check()
        assert data["cachesTrimmedBytes"] >= 2000000, data
        assert data["cachesTrimSkipped"] == ["proj/target/release"], data
        left = sh("ls /home/kyle/proj/target/debug/deps /home/kyle/proj/target/debug/.fingerprint")
        assert "libapp-2222222222222222.rlib" in left and "1111111111111111" not in left and "3333333333333333" not in left, left
        assert "app-4444444444444444" in left, left
        show = as_kyle("gimbal-snapshots show")
        assert "Old build files cleared: 2" in show, show
        sh("pkill -u kyle -x sleep || true")

    def scans():
        # Btrfs's own word for each finished quota scan of /home.
        return int(sh("dmesg | grep -c 'qgroup scan completed' || true"))

    def space():
        return json.loads(sh("cat /var/lib/gimbal-snapshots/space.json"))

    def seconds(cmd):
        began = time.monotonic()
        sh(cmd)
        return time.monotonic() - began

    with subtest("11. the hourly reading is quick, and warns, without a scan (HANDOFF-27)"):
        snap()
        before = scans()
        sh("gimbal-snapshots measure")
        assert scans() > before, "a measurement no longer shows as a scan, so this checks nothing"
        first, before = space(), scans()
        # As the timer does it: the reading comes after the snapshot is made.
        at("2026-12-08 05:00:05")
        sh("systemctl start snapper-timeline.service")
        machine.wait_until_succeeds(
            f"[ $(jq .snapshots /var/lib/gimbal-snapshots/space.json) = {first['snapshots'] + 1} ]", timeout=30)
        # (Not numbers(): a plain `snapper list` makes Btrfs scan too.)
        assert int(sh("ls /home/.snapshots | wc -l")) == first["snapshots"] + 1
        assert (space()["bytes"], space()["time"]) == (first["bytes"], first["time"]), space()
        assert space()["state"] == "ok", space()
        free = int(sh("btrfs filesystem usage -b /home | awk '/Free .estimated/ {print $3}'"))
        sh(f"fallocate -l {free - 500000000} /home/bob/full && sync")
        sh("systemctl start snapper-timeline.service")
        machine.wait_until_succeeds("grep -q '\"state\": \"low\"' /var/lib/gimbal-snapshots/space.json", timeout=30)
        sh("rm /home/bob/full && sync")
        assert scans() == before, "the hourly reading made Btrfs scan the drive"

    with subtest("12. no switch, boot or login waits for a measurement (HANDOFF-27)"):
        # A measurement that takes a minute, and a check too.
        for unit in ("space", "check"):
            sh(f"systemctl stop gimbal-snapshot-{unit}.service; mkdir -p /run/systemd/system/gimbal-snapshot-{unit}.service.d")
            sh(f"printf '[Service]\nExecStart=\nExecStart=/run/current-system/sw/bin/sleep 60\n' > /run/systemd/system/gimbal-snapshot-{unit}.service.d/slow.conf")
        sh("systemctl daemon-reload")
        # A switch starts multi-user.target again and waits for what it wants.
        took = seconds("systemctl start multi-user.target")
        print(f"multi-user.target again: {took:.1f} s")
        assert took < 20, took
        # And whatever else starts them (the timers) doesn't wait either.
        took = seconds("systemctl start gimbal-snapshot-space.service gimbal-snapshot-check.service")
        assert took < 20, took
        sh("systemctl is-active gimbal-snapshot-space.service gimbal-snapshot-check.service")
        assert "gimbal-snapshot" not in sh("systemctl list-jobs --no-legend"), "a start job is still waiting"
        sh("systemctl stop gimbal-snapshot-space.service gimbal-snapshot-check.service")
        # What a boot does wait for: the quota group, with nothing to scan.
        before = scans()
        sh("systemctl restart gimbal-home-snapshot-quota.service")
        time.sleep(3)
        assert scans() == before, "setting up the quota group made Btrfs scan the drive"
        assert "1/0" in sh("btrfs qgroup show --raw /home")
  '';
}
