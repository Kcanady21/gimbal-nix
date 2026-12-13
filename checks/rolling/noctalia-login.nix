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
#     the password.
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

  testScript = { nodes, ... }:
    let
      cfg = nodes.machine;
      noctalia = cfg.programs.noctalia.package;
      greeter = cfg.services.displayManager.noctalia-greeter.package;
    in ''
      import json, re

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
    '';
}
