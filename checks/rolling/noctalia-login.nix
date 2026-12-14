# HANDOFF-21 T2: does a new Noctalia and login screen still work with
# Gimbal OS? Run with
#   nix build .#checks.x86_64-linux.rolling-noctalia
#
# A sandboxed VM with Gimbal's own desktop (flake.nix desktopModules, as
# on an installed system: Gimbal's gimbal.toml and plugins, the greeter's
# settings, the PAM stacks of laptop.nix, the session through
# gimbal-session and Mango). Mango and the greeter's compositor run as on a
# real computer, on the VM's VGA card through the seat, drawing with Mesa's
# llvmpipe; keys typed into the VM's keyboard reach them through libinput.
#
#  1. versions: `noctalia --version` and the greeter's are the packages
#     the system was built with (both recipes run versionCheckHook too);
#  2. the login screen starts with Gimbal's settings and refuses a wrong
#     password; the right one logs the user into the Gimbal session;
#  3. Noctalia starts, answers on its IPC, loads Gimbal's three plugins
#     and validates Gimbal's configuration with no warnings, and logs no
#     error about its config or a plugin;
#  4. the password path: Noctalia's lock screen locks, refuses a wrong
#     password and unlocks with the right one, through PAM's "login"
#     service and Noctalia's own libpam;
#  5. the polkit dialog: `pkexec` answered through Noctalia's agent with
#     the password;
#  6. HANDOFF-23: Noctalia runs as noctalia.service, one copy, started
#     after gimbal-session imported the session's environment, with what
#     a child of Mango has (Mango's socket, the Wayland display, the
#     session id, ~/.local/bin on PATH) and without MANGO_NO_SESSION;
#  7. a crash (SIGSEGV) restarts it within a few seconds: IPC, Mango's
#     workspaces and the idle behaviours come back;
#  8. a crash while locked: the screen shows only Mango's locked cover
#     until the restarted Noctalia locks again (QEMU screenshots), and the
#     password unlocks;
#  9. a crash loop stops at the start limit and starts again once the
#     minute has passed;
# 10. logout stops it for good; the next login starts one copy again.
#
# Every failure prints a line starting "FAIL:", which the weekly update
# quotes when it holds a release back. Screenshots of each step are in the
# result (grim), for looking at a failure.
{ pkgs, lib, desktopModules, specialArgs, nixpkgsRev, extraModules ? [ ] }:
let
  password = "gimbaltest";
  user = "gimbal";
  # Mango and the login screen's compositor on their normal DRM backend,
  # on QEMU's plain VGA card (bochs), drawing with Mesa's llvmpipe into
  # the card's "dumb" buffers. (A 2D virtio GPU, as checks/gimbal-session.nix
  # has, gives only a render node, where those buffers can't be allocated:
  # the outputs never came up, Dec 12, 2026.)
  softwareEnv = {
    LIBGL_ALWAYS_SOFTWARE = "1";
    GALLIUM_DRIVER = "llvmpipe";
    # wlroots refuses a software GLES renderer unless this is set.
    WLR_RENDERER_ALLOW_SOFTWARE = "1";
  };
in
pkgs.testers.runNixOSTest {
  name = "rolling-noctalia";

  # Gimbal's modules set nixpkgs options (overlays, unfree), so the VM
  # makes its own package set, as an installed system does.
  node.pkgsReadOnly = false;
  node.specialArgs = specialArgs;

  nodes.machine = { config, pkgs, ... }: {
    imports = desktopModules ++ extraModules;

    nixpkgs.hostPlatform = "x86_64-linux";
    networking.hostName = "gimbal-test";
    gimbal.user = user;
    gimbal.keyboard.layout = "us";
    gimbal.keyboard.variant = "";
    gimbal.swap.mode = "zram";
    gimbal.snapshots.enable = false;

    # The installer's user, with a test password. In wheel, as the person
    # who installs Gimbal OS is, so polkit asks for their own password.
    users.users.${user} = {
      initialPassword = password;
      extraGroups = [ "wheel" ];
    };

    # Reaches greetd's sessions (the greeter's and the user's) through
    # pam_env's /etc/pam/environment, and the systemd user manager.
    environment.sessionVariables = softwareEnv;
    # For the screenshots.
    environment.systemPackages = [ pkgs.grim ];

    # The test driver reads the kernel's messages; Gimbal's quiet boot
    # (boot-splash.nix) hides them.
    boot.consoleLogLevel = lib.mkForce 7;
    # The test driver gives every VM a constant revision; Gimbal Manager's
    # package list (apps.nix) is made for the real one.
    system.nixos.revision = lib.mkOverride 40 nixpkgsRev;
    # The VM's disk isn't Btrfs.
    services.btrfs.autoScrub.enable = lib.mkForce false;
    system.stateVersion = "26.11";
    documentation.enable = false;
    virtualisation.memorySize = 4096;
    virtualisation.cores = 4;
    virtualisation.diskSize = 4096;
    virtualisation.graphics = false;
  };

  # Reads the QEMU screenshots of the crash while locked.
  extraPythonPackages = p: [ p.pillow ];

  testScript = { nodes, ... }:
    let
      cfg = nodes.machine;
      noctalia = cfg.programs.noctalia.package;
      greeter = cfg.services.displayManager.noctalia-greeter.package;
    in ''
      import json, os, re, shlex, time
      from PIL import Image

      user = "${user}"
      password = "${password}"
      shots = []

      def journal(n=120):
          """The system journal's last lines, for a failure."""
          print(machine.execute(f"journalctl -b --no-pager -o short-monotonic | tail -n {n}")[1])

      def fail(msg):
          journal()
          print(f"FAIL: {msg}")
          raise Exception(msg)

      def check(cond, msg):
          if not cond:
              fail(msg)

      def uid():
          return machine.succeed(f"id -u {user}").strip()

      def wayland():
          """The session's Wayland socket name (Mango's)."""
          return machine.succeed(
              f"ls /run/user/{uid()} | grep -E '^wayland-[0-9]+$' | head -1"
          ).strip()

      def as_user(cmd, wl=True):
          u = uid()
          env = (
              f"HOME=/home/{user} XDG_RUNTIME_DIR=/run/user/{u} "
              f"DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/{u}/bus "
          )
          if wl:
              env += f"WAYLAND_DISPLAY={wayland()} "
          return f"sudo -u {user} env {env} {cmd}"

      def status():
          return json.loads(machine.succeed(as_user("noctalia msg status")))

      def shot(name):
          """A screenshot of the session through grim, kept in the result."""
          path = f"/tmp/shot-{len(shots):02d}-{name}.png"
          if machine.execute(as_user(f"grim {path}"))[0] == 0:
              machine.copy_from_machine(path, "screenshots")
              shots.append(path)

      def session_count():
          """The user's logins on the seat (not the user manager's own
          session, which lingering users have from boot)."""
          return int(machine.succeed(
              f"loginctl list-sessions --no-legend | awk '$3 == \"{user}\" && $4 == \"seat0\"' | wc -l"
          ).strip())

      def noctalia_log(since=None):
          """The session's log (Noctalia writes to Mango's output, which
          gimbal-session's journal keeps)."""
          when = f"--since '{since}'" if since else ""
          return machine.execute(f"journalctl --no-pager -o cat _UID={uid()} {when} || true")[1]

      # Expected with no network, or before Gimbal Manager turns the tile on.
      EXPECTED = [
          re.compile(r"plugin source '(official|community)': cannot prepare source cache"),
          re.compile(r'unrecognized widget type "kyle/gimbal-exit-node:btn"'),
      ]

      def bad_lines(log, allow):
          """Noctalia's errors, and its warnings about its config or plugins."""
          out = []
          for line in log.splitlines():
              if re.search(r"\[(ERR|CRT)\]", line) or re.search(r"\[WRN\] \[(config|plugins?|lua\w*)\]", line):
                  if not any(p.search(line) for p in allow):
                      out.append(line)
          return out

      machine.wait_for_unit("multi-user.target")

      with subtest("versions"):
          out = machine.succeed("${noctalia}/bin/noctalia --version")
          print(out)
          check("${noctalia.version}" in out,
                f"noctalia --version says {out.strip()!r}, not ${noctalia.version}")
          out = machine.succeed("${greeter}/bin/noctalia-greeter --version")
          print(out)
          check("${greeter.version}" in out,
                f"noctalia-greeter --version says {out.strip()!r}, not ${greeter.version}")
          # The system's commands are these packages, not another copy.
          check(machine.succeed("readlink -f $(command -v noctalia)").strip().startswith("${noctalia}"),
                "the noctalia on PATH isn't programs.noctalia.package")

      with subtest("the login screen starts with Gimbal's settings"):
          machine.wait_for_unit("greetd.service")
          settings = machine.succeed("cat /var/lib/noctalia-greeter/greeter.toml")
          print(settings)
          check('default = "gimbal"' in settings, "greeter.toml doesn't default to the gimbal session")
          try:
              machine.wait_until_succeeds("pidof noctalia-greeter", timeout=180)
          except Exception:
              print(machine.execute(
                  "ls -la /dev/dri; id greeter; getfacl /dev/dri/card0 /dev/dri/card1; "
                  "loginctl list-sessions; for s in $(loginctl list-sessions --no-legend | awk '{print $1}'); do loginctl show-session $s -p Name -p Seat -p VTNr -p Active -p State -p Class -p TTY; done; "
                  "for p in $(pidof noctalia-greeter-compositor); do tr '\\0' '\\n' < /proc/$p/environ | grep -E 'WLR|GALLIUM|LIBGL|EGL'; ls -la /proc/$p/fd | grep dri; done; "
                  "grep -l pam_env /etc/pam.d/greetd*"
              )[1])
              fail("the login screen (noctalia-greeter) didn't start")
          # Its compositor and the greeter keep running: give them time to
          # fail if they're going to.
          machine.sleep(15)
          code, _ = machine.execute("pidof noctalia-greeter")
          if code != 0:
              print(machine.execute("journalctl --no-pager -u greetd -o cat | tail -60")[1])
              fail("the login screen (noctalia-greeter) exited after starting")
          print(machine.execute("journalctl --no-pager -o cat -t noctalia-greeter | tail -30")[1])

      with subtest("the login screen refuses a wrong password"):
          machine.send_chars("not-the-password\n")
          machine.sleep(10)
          check(session_count() == 0, "a wrong password at the login screen started a session")
          check(machine.execute("pidof noctalia-greeter")[0] == 0,
                "the login screen exited after a wrong password")

      with subtest("the login screen logs the user in"):
          machine.send_chars(password + "\n")
          try:
              machine.wait_until_succeeds(
                  f"loginctl list-sessions --no-legend | awk '$3 == \"{user}\" && $4 == \"seat0\"' | grep -q .",
                  timeout=120)
          except Exception:
              print(machine.execute("journalctl --no-pager -u greetd -o cat | tail -60")[1])
              fail("the right password at the login screen didn't start a session")
          machine.wait_until_succeeds(
              as_user("systemctl --user is-active gimbal-mango.service", wl=False), timeout=180)

      with subtest("Noctalia starts and answers on its IPC"):
          try:
              machine.wait_until_succeeds(as_user("noctalia msg status"), timeout=240)
          except Exception:
              print(noctalia_log()[-4000:])
              fail("Noctalia didn't answer `noctalia msg status` in the session")
          print(status())
          # Settle: the bar and plugins load after the IPC answers.
          machine.sleep(10)
          shot("desktop")

      with subtest("Gimbal's configuration and plugins load"):
          plugins = machine.succeed(as_user("noctalia msg plugins list"))
          print(plugins)
          for p in ["kyle/gimbal-displays", "kyle/gimbal-layouts", "kyle/gimbal-exit-node"]:
              check(p in plugins, f"Gimbal's plugin {p} isn't in `noctalia msg plugins list`")
          bad = bad_lines(noctalia_log(), EXPECTED)
          if bad:
              print("\n".join(bad))
              fail(f"Noctalia logged at start: {bad[-1][-200:]}")
          # The exit-node tile is off by default (Gimbal Manager turns it
          # on, through the same command). Turn it on so all three load.
          since = machine.succeed("date '+%Y-%m-%d %H:%M:%S'").strip()
          machine.succeed(as_user("noctalia msg plugins enable kyle/gimbal-exit-node"))
          machine.sleep(5)
          out = machine.succeed(as_user("noctalia config validate 2>&1"))
          print(out)
          check("Config is valid" in out, f"noctalia config validate: {out.strip()[-200:]}")
          check("warning" not in out.lower() and "error" not in out.lower(),
                f"noctalia config validate warned: {out.strip()[-200:]}")
          check("loaded plugin 'kyle/gimbal-exit-node'" in noctalia_log(since),
                "Noctalia didn't load the exit-node plugin once it was turned on")
          bad = bad_lines(noctalia_log(since), EXPECTED[:1])
          if bad:
              print("\n".join(bad))
              fail(f"Noctalia logged with all three plugins on: {bad[-1][-200:]}")
          shot("plugins")

      with subtest("the lock screen: a wrong password is refused, the right one unlocks"):
          machine.succeed(as_user("noctalia msg session lock"))
          machine.wait_until_succeeds(
              as_user("noctalia msg status") + " | grep -q '\"locked\": true'", timeout=60)
          machine.sleep(5)
          shot("locked")
          machine.send_chars("not-the-password\n")
          machine.sleep(10)
          check(status()["locked"], "the lock screen unlocked with a wrong password")
          shot("wrong-password")
          machine.send_chars(password + "\n")
          try:
              machine.wait_until_succeeds(
                  as_user("noctalia msg status") + " | grep -q '\"locked\": false'", timeout=60)
          except Exception:
              shot("still-locked")
              print(noctalia_log()[-4000:])
              print(machine.execute("journalctl --no-pager -o cat | grep -iE 'pam|auth' | tail -30")[1])
              fail("the lock screen didn't unlock with the right password")
          shot("unlocked")

      with subtest("the polkit dialog accepts the password"):
          # Noctalia registered as the session's polkit agent.
          check("polkit authentication agent active" in noctalia_log(),
                "Noctalia didn't register as the polkit agent")
          machine.succeed("rm -f /tmp/pkexec-ran")
          # Started by the user's systemd manager, as an app from the
          # launcher is; polkit finds the user's graphical session for it.
          machine.succeed(as_user(
              "systemd-run --user --unit=gimbal-pkexec-test --collect "
              "/run/wrappers/bin/pkexec /run/current-system/sw/bin/touch /tmp/pkexec-ran"))
          machine.sleep(10)
          shot("polkit-dialog")
          machine.send_chars(password + "\n")
          try:
              machine.wait_until_succeeds("test -e /tmp/pkexec-ran", timeout=60)
          except Exception:
              print(machine.execute("journalctl --no-pager -o cat -u polkit | tail -20")[1])
              print(noctalia_log()[-3000:])
              fail("pkexec through Noctalia's polkit agent didn't run")
          check(machine.succeed("stat -c %U /tmp/pkexec-ran").strip() == "root",
                "pkexec's command didn't run as root")

      # HANDOFF-23: Noctalia restarts itself after a crash.

      def user_sh(script):
          """A shell script as the user, with the user manager's bus."""
          return as_user("sh -c " + shlex.quote(script), wl=False)

      def unit(prop):
          return machine.succeed(user_sh(
              f"systemctl --user show -p {prop} --value noctalia.service")).strip()

      def main_pid():
          return int(unit("MainPID") or 0)

      def copies():
          code, out = machine.execute(f"pgrep -u {user} -x .noctalia-wrapp")
          return out.split() if code == 0 else []

      def environ(pid):
          out = machine.succeed(f"tr '\\0' '\\n' < /proc/{pid}/environ")
          return dict(l.split("=", 1) for l in out.splitlines() if "=" in l)

      def mango_socket():
          return machine.succeed(
              f"ls /run/user/{uid()}/mango-*.sock | head -1").strip()

      def wait_restarted(old, timeout=20):
          """Wait for noctalia.service to be active again with a new
          process; return the new PID and how long it took."""
          start = time.monotonic()
          machine.wait_until_succeeds(user_sh(
              "p=$(systemctl --user show -p MainPID --value noctalia.service); "
              f"[ \"$p\" != 0 ] && [ \"$p\" != {old} ] && "
              "systemctl --user is-active -q noctalia.service"), timeout=timeout)
          return main_pid(), time.monotonic() - start

      def segv(pid):
          machine.succeed(f"kill -SEGV {pid}")

      def is_mango_cover(path):
          """Mango's locked cover: one flat (26,26,26) rect (main.c,
          locked_bg) over everything; the pointer is the only other thing
          on it. The desktop's wallpaper is #643B9F."""
          img = Image.open(path).convert("RGB")
          total = img.width * img.height
          count, rgb = max(img.getcolors(maxcolors=total) or [(0, (0, 0, 0))])
          r, g, b = (int(c) for c in rgb) if isinstance(rgb, tuple) else (int(rgb),) * 3
          share = count / total
          return share > 0.97 and max(abs(r - 26), abs(g - 26), abs(b - 26)) <= 4, (r, g, b), share

      with subtest("Noctalia runs as a user service, one copy"):
          check(unit("ActiveState") == "active", "noctalia.service isn't active in the session")
          pids = copies()
          check(len(pids) == 1, f"{len(pids)} copies of Noctalia run, not 1: {pids}")
          pid = main_pid()
          check(int(pids[0]) == pid, f"the Noctalia that runs ({pids[0]}) isn't noctalia.service's ({pid})")
          cgroup = machine.succeed(f"cat /proc/{pid}/cgroup")
          check("noctalia.service" in cgroup, f"Noctalia isn't in noctalia.service's cgroup: {cgroup}")
          # gimbal-session imports the environment, then starts the target
          # (its start.log; the service's own environment, checked next,
          # shows the import came before Noctalia started).
          start_log = machine.succeed(f"cat /home/{user}/.local/state/gimbal-session/start.log")
          print(start_log)
          imported = [l for l in start_log.splitlines() if "imported" in l and "names:" in l]
          check(imported and "MANGO_INSTANCE_SIGNATURE" in imported[-1].split(),
                "gimbal-session didn't import MANGO_INSTANCE_SIGNATURE")
          check("gimbal-session.target active" in start_log, "gimbal-session didn't report the session ready")

      with subtest("the service sees the session as a child of Mango does"):
          # What a Mango exec_once child gets, Noctalia's old start.
          machine.succeed(
              "printf '#!/bin/sh\\nexec /run/current-system/sw/bin/cat /proc/self/environ "
              "> /tmp/mango-child.environ 2> /tmp/mango-child.err\\n' "
              "> /tmp/dump-env && chmod 755 /tmp/dump-env")
          sock = mango_socket()
          machine.succeed(user_sh(
              f"MANGO_INSTANCE_SIGNATURE={sock} "
              f"$(ls /etc/profiles/per-user/{user}/bin/mmsg /run/current-system/sw/bin/mmsg 2>/dev/null | head -1) "
              "dispatch spawn,/tmp/dump-env"))
          machine.wait_for_file("/tmp/mango-child.environ", timeout=20)
          machine.sleep(1)
          print(machine.succeed("cat /tmp/mango-child.err"))
          child = dict(l.split("=", 1) for l in
                       machine.succeed("tr '\\0' '\\n' < /tmp/mango-child.environ").splitlines() if "=" in l)
          check(child, "the snapshot of a Mango child's environment is empty")
          service = environ(main_pid())
          print("only a child of Mango has:", sorted(set(child) - set(service)))
          print("only the service has:", sorted(set(service) - set(child)))
          print("different values:", sorted(k for k in set(child) & set(service) if child[k] != service[k]))
          for name in ["MANGO_INSTANCE_SIGNATURE", "WAYLAND_DISPLAY", "XDG_SESSION_ID",
                       "XDG_CURRENT_DESKTOP", "XDG_RUNTIME_DIR", "DBUS_SESSION_BUS_ADDRESS",
                       "_JAVA_AWT_WM_NONREPARENTING"]:
              check(service.get(name) == child.get(name),
                    f"noctalia.service's {name} is {service.get(name)!r}, Mango's children have {child.get(name)!r}")
          check(service.get("MANGO_INSTANCE_SIGNATURE") == sock,
                f"noctalia.service's MANGO_INSTANCE_SIGNATURE isn't Mango's socket {sock}")
          check("MANGO_NO_SESSION" not in service, "MANGO_NO_SESSION reached noctalia.service")
          check(f"/home/{user}/.local/bin" in service.get("PATH", "").split(":"),
                "~/.local/bin isn't on noctalia.service's PATH")
          check("connected Mango IPC workspace" in noctalia_log(),
                "Noctalia didn't connect to Mango's IPC")

      with subtest("a crash restarts Noctalia"):
          since = machine.succeed("date '+%Y-%m-%d %H:%M:%S'").strip()
          old = main_pid()
          segv(old)
          new, took = wait_restarted(old)
          print(f"Noctalia {old} killed with SIGSEGV; {new} active after {took:.1f} s")
          check(took < 10, f"Noctalia took {took:.1f} s to come back")
          machine.wait_until_succeeds(as_user("noctalia msg status"), timeout=60)
          check(len(copies()) == 1, f"{len(copies())} copies of Noctalia run after the restart")
          machine.sleep(5)
          crash_log = noctalia_log(since)
          check("connected Mango IPC workspace" in crash_log,
                "the restarted Noctalia didn't connect to Mango's IPC")
          check("registered idle behavior" in crash_log,
                "the restarted Noctalia didn't register its idle behaviours")
          print("\n".join(l for l in crash_log.splitlines() if "registered idle behavior" in l))
          check(unit("NRestarts") == "1", f"NRestarts is {unit('NRestarts')}, not 1")
          check(not status()["locked"], "a crash while unlocked locked the session")
          shot("after-crash")

      with subtest("a crash while locked: the session stays locked"):
          machine.succeed(as_user("noctalia msg session lock"))
          machine.wait_until_succeeds(
              as_user("noctalia msg status") + " | grep -q '\"locked\": true'", timeout=60)
          machine.sleep(5)
          machine.screenshot("locked-before-crash")
          hint = machine.succeed(user_sh(
              "loginctl show-session $(loginctl list-sessions --no-legend "
              f"| awk '$3 == \"{user}\" && $4 == \"seat0\" {{print $1}}') -p LockedHint --value")).strip()
          check(hint == "yes", f"logind's LockedHint is {hint!r} while Noctalia is locked")
          since = machine.succeed("date '+%Y-%m-%d %H:%M:%S'").strip()
          old = main_pid()
          segv(old)
          # Until the crashed process has written its core dump and gone,
          # its own lock surfaces can still be on the screen.
          machine.wait_until_succeeds(f"! test -e /proc/{old}", timeout=60)

          def locked_now():
              code, out = machine.execute(as_user("timeout 3 noctalia msg status"))
              return code == 0 and '"locked": true' in out

          # Pictures of the gap, until the restarted Noctalia has locked
          # again. A picture counts only when Noctalia wasn't locked just
          # before and just after it: then only Mango drew the screen.
          gap = []
          deadline = time.monotonic() + 30
          n = 0
          while time.monotonic() < deadline:
              if locked_now():
                  break
              name = f"locked-crash-gap-{n:02d}"
              machine.screenshot(name)
              n += 1
              if not locked_now():
                  gap.append(os.path.join(machine.out_dir, name + ".png"))
          check(locked_now(), "the restarted Noctalia didn't lock the session again within 30 s")
          print(f"{len(gap)} pictures of the gap")
          check(gap, "no picture of the gap: Noctalia locked again before the first one")
          for path in gap:
              cover, rgb, share = is_mango_cover(path)
              print(f"{os.path.basename(path)}: {rgb} on {share:.1%} of the screen")
              check(cover, f"{os.path.basename(path)} isn't Mango's locked cover: {rgb} on {share:.1%}")
          machine.sleep(5)
          machine.screenshot("locked-after-restart")
          check("locked it again" in noctalia_log(since),
                "the relock step didn't log that it locked the session again")
          machine.send_chars("not-the-password\n")
          machine.sleep(10)
          check(status()["locked"], "the restarted lock screen unlocked with a wrong password")
          machine.send_chars(password + "\n")
          try:
              machine.wait_until_succeeds(
                  as_user("noctalia msg status") + " | grep -q '\"locked\": false'", timeout=60)
          except Exception:
              machine.screenshot("still-locked-after-restart")
              fail("the restarted lock screen didn't unlock with the right password")
          machine.screenshot("unlocked-after-restart")

      with subtest("a crash loop stops at the start limit"):
          machine.succeed(user_sh("systemctl --user reset-failed noctalia.service"))
          kills = 0
          for _ in range(8):
              if unit("ActiveState") != "active":
                  break
              old = main_pid()
              segv(old)
              kills += 1
              machine.wait_until_succeeds(user_sh(
                  "s=$(systemctl --user show -p ActiveState --value noctalia.service); "
                  "p=$(systemctl --user show -p MainPID --value noctalia.service); "
                  f"[ \"$s\" = failed ] || {{ [ \"$s\" = active ] && [ \"$p\" != 0 ] && [ \"$p\" != {old} ]; }}"),
                  timeout=20)
          result = unit("Result")
          print(f"after {kills} crashes: {unit('ActiveState')}, Result={result}, NRestarts={unit('NRestarts')}")
          check(unit("ActiveState") == "failed" and result == "start-limit-hit",
                f"{kills} crashes in a row didn't stop at the start limit (Result={result})")
          check(kills <= 6, f"the start limit took {kills} crashes")
          check(not copies(), "Noctalia still runs after the start limit")
          shot("start-limit")
          # A minute later it starts again (the next login does this).
          machine.sleep(61)
          machine.succeed(user_sh("systemctl --user start noctalia.service"))
          machine.wait_until_succeeds(as_user("noctalia msg status"), timeout=60)
          check(len(copies()) == 1, "Noctalia didn't start again after the start limit's minute")

      with subtest("logout stops Noctalia; the next login starts it again"):
          old = main_pid()
          restarts = unit("NRestarts")
          machine.succeed(as_user("noctalia msg session logout"))
          machine.wait_until_succeeds(
              f"[ $(loginctl list-sessions --no-legend | awk '$3 == \"{user}\" && $4 == \"seat0\"' | wc -l) = 0 ]",
              timeout=60)
          machine.wait_until_succeeds("pidof noctalia-greeter", timeout=120)
          machine.sleep(10)
          state = unit("ActiveState")
          print(f"after logout: {state}, Result={unit('Result')}, NRestarts={unit('NRestarts')}")
          check(state in ("inactive", "failed") and not copies(),
                f"Noctalia runs after logout (noctalia.service is {state})")
          check(unit("NRestarts") == restarts, "Noctalia was restarted during logout")
          machine.send_chars(password + "\n")
          machine.wait_until_succeeds(
              f"loginctl list-sessions --no-legend | awk '$3 == \"{user}\" && $4 == \"seat0\"' | grep -q .",
              timeout=120)
          machine.wait_until_succeeds(as_user("noctalia msg status"), timeout=240)
          check(len(copies()) == 1, f"{len(copies())} copies of Noctalia after logging in again")
          check(environ(main_pid()).get("MANGO_INSTANCE_SIGNATURE") == mango_socket(),
                "after logging in again Noctalia has the old Mango's socket")
          shot("second-login")
    '';
}
