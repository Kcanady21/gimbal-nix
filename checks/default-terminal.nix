# Does the default terminal open wherever a terminal is asked for? Run with
#   nix build .#checks.x86_64-linux.default-terminal
#
# A sandboxed VM with Gimbal's own desktop, logged in at the login screen, with
# keys typed into the VM's keyboard, as in checks/rolling/noctalia-login.nix
# (which says how such a VM draws). desktop/terminal.nix is what this is about:
#
#  1. Alt+T opens Gimbal Terminal, in a group of its own and not in Mango's,
#     and what is typed runs in bash;
#  2. a command that takes too much memory ends alone: the terminal stays;
#  3. the launcher has Gimbal Terminal, and opens another window of it;
#  4. a program that needs a terminal gets this one, from the launcher and
#     from a GTK app, and so does what Gimbal opens one for by itself;
#  5. a person's own choice counts at once: Alt+T opens Ghostty;
#  6. a key that comes up while a new tab opens isn't typed there;
#  7. the tabs come back after logging out with them open, and in again.
#
# And, as the desktop is there anyway, one thing about all GTK apps: they draw
# whole letters (desktop/fonts.nix).
#
# Every failure prints a line starting "FAIL:". Screenshots are in the result.
{ pkgs, lib, desktopModules, specialArgs, nixpkgsRev }:
let
  user = "gimbal";
  password = "gimbaltest";
  app = "io.github.kcanady21.GimbalTerminal";

  # Says which terminal it was started in.
  which = pkgs.writeShellScriptBin "which-terminal" ''
    echo "$TERM_PROGRAM" > "/tmp/which-$1"
  '';
  needsOne = pkgs.makeDesktopItem {
    name = "which-terminal";
    desktopName = "Needs One";
    exec = "${which}/bin/which-terminal launcher";
    terminal = true;
  };
  # The first the kernel ends when memory runs out.
  hungry = pkgs.writeShellScriptBin "hungry" ''
    echo 1000 > /proc/self/oom_score_adj
    exec tail /dev/zero
  '';
in
pkgs.testers.runNixOSTest {
  name = "default-terminal";
  node.pkgsReadOnly = false;
  node.specialArgs = specialArgs;

  nodes.machine = { pkgs, ... }: {
    imports = desktopModules;

    nixpkgs.hostPlatform = "x86_64-linux";
    networking.hostName = "gimbal-test";
    gimbal.user = user;
    gimbal.keyboard.layout = "us";
    gimbal.keyboard.variant = "";
    gimbal.swap.mode = "zram";
    gimbal.snapshots.enable = false;

    users.users.${user} = {
      initialPassword = password;
      extraGroups = [ "wheel" ];
    };
    environment.sessionVariables = {
      LIBGL_ALWAYS_SOFTWARE = "1";
      GALLIUM_DRIVER = "llvmpipe";
      WLR_RENDERER_ALLOW_SOFTWARE = "1";
    };
    environment.systemPackages = [ pkgs.grim which needsOne hungry ];

    # Of the test driver's own settings: a VM that stops when any program runs
    # out of memory. This one is about what happens next.
    boot.kernel.sysctl."vm.panic_on_oom" = lib.mkForce 0;
    boot.consoleLogLevel = lib.mkForce 7;
    system.nixos.revision = lib.mkOverride 40 nixpkgsRev;
    services.btrfs.autoScrub.enable = lib.mkForce false;
    system.stateVersion = "26.11";
    documentation.enable = false;
    virtualisation.memorySize = 4096;
    virtualisation.cores = 4;
    virtualisation.diskSize = 4096;
    virtualisation.graphics = false;
  };

  testScript = ''
    import json, shlex

    user = "${user}"
    password = "${password}"
    app = "${app}"
    text = "io.github.kcanady21.GimbalText"
    shots = 0

    def fail(msg):
        print(machine.execute("journalctl -b --no-pager -o short-monotonic | tail -n 150")[1])
        shot("failed")
        print(f"FAIL: {msg}")
        raise Exception(msg)

    def check(cond, msg):
        if not cond:
            fail(msg)

    def user_sh(script):
        """A command that runs `script` as the user, in their session."""
        run = "/run/user/$(id -u ${user})"
        setup = (
            f"export HOME=/home/{user} XDG_RUNTIME_DIR={run} "
            f"DBUS_SESSION_BUS_ADDRESS=unix:path={run}/bus; "
            f"export WAYLAND_DISPLAY=$(ls {run} | grep -E '^wayland-[0-9]+$' | head -1); "
            f"export MANGO_INSTANCE_SIGNATURE=$(ls {run}/mango-*.sock 2>/dev/null | head -1); "
            f"export PATH=/etc/profiles/per-user/{user}/bin:$PATH; "
        )
        return f"sudo -u {user} sh -c " + shlex.quote(setup + script)

    def shot(name):
        global shots
        path = f"/tmp/shot-{shots:02d}-{name}.png"
        if machine.execute(user_sh(f"grim {path}"))[0] == 0:
            machine.copy_from_machine(path, "screenshots")
            shots += 1

    def windows(appid):
        """This app's windows, as Mango lists them."""
        code, out = machine.execute(user_sh("mmsg get all-clients"))
        if code != 0:
            return []
        return [w for w in json.loads(out)["clients"] if w["appid"] == appid]

    def wait_for(what, count, why, timeout=90):
        """Until this app has that many windows, one of them in front."""
        for _ in range(timeout):
            all = windows(what)
            if len(all) == count and (count == 0 or any(w["is_focused"] for w in all)):
                return all
            machine.sleep(1)
        fail(f"{why}: {what} has {len(windows(what))} windows, not {count}")

    def answer(name, why):
        """What a program wrote into this file, once it's there."""
        try:
            machine.wait_until_succeeds(f"test -s /tmp/{name}", timeout=60)
        except Exception:
            fail(why)
        return machine.succeed(f"cat /tmp/{name}").strip()

    def type_in(command):
        machine.send_chars(command + "\n")

    def log_in():
        machine.wait_until_succeeds("pidof noctalia-greeter", timeout=180)
        machine.sleep(10)
        machine.send_chars(password + "\n")
        machine.wait_until_succeeds(user_sh("noctalia msg status"), timeout=300)
        machine.sleep(10)

    def close_welcome():
        """The window that a new person sees at each login."""
        wait_for("io.github.kcanady21.GimbalManager", 1, "the welcome")
        machine.send_key("alt-q")
        wait_for("io.github.kcanady21.GimbalManager", 0, "closing the welcome")

    def bars(name):
        """In Gimbal Text, full of T: how thick their bars are, and how far apart
        the letters stand. In pixels."""
        w = windows(text)[0]
        # The middle of the window has nothing but text.
        area = f"{w['x'] + w['width'] * 2 // 5},{w['y'] + 100} {w['width'] // 4}x{w['height'] - 200}"
        machine.succeed(user_sh(f"grim -t ppm -g '{area}' /tmp/{name}.ppm"))
        machine.copy_from_machine(f"/tmp/{name}.ppm", "screenshots")
        data = (machine.out_dir / "screenshots" / f"{name}.ppm").read_bytes()
        width, height = map(int, data.split(b"\n", 2)[1].split())
        green = data[-width * height * 3:][1::3]
        rows = [green[y * width:(y + 1) * width] for y in range(height)]
        # Only those with letters: the background isn't quite even.
        rows = [row for row in rows if max(row) - min(row) > 10]
        most = max(max(row) - min(row) for row in rows)
        ink = [sum(row[x] - min(row) for row in rows) / most for x in range(width)]
        lit = sorted(i for i in ink if i > 0.1)
        # Where a stem begins. In most of its columns, a T has only its bar.
        stems = [x for x in range(1, width) if ink[x] > 4 >= ink[x - 1]]
        check(len(stems) > 10, f"{name}: only {len(stems)} letters")
        return lit[len(lit) // 2], (stems[-1] - stems[0]) / (len(stems) - 1)

    machine.wait_for_unit("multi-user.target")
    log_in()
    close_welcome()

    with subtest("GTK apps draw whole letters"):
        machine.succeed(user_sh("printf %060d 0 | tr 0 T > ~/letters.txt"))
        machine.succeed(user_sh("systemd-run --user --collect gimbal-text ~/letters.txt"))
        wait_for(text, 1, "Gimbal Text")
        machine.sleep(5)
        shot("letters")
        bar, step = bars("letters")
        print(f"the bar of a T is {bar:.2f} pixels thick; one every {step:.2f}")
        check(bar > 0.9, f"letters are cut off at the top: the bar of a T has {bar:.2f} of a pixel")
        # As GTK does it by itself. Someone who chooses that gets it, and the
        # letters stand where they stood.
        machine.succeed(user_sh("gsettings set org.gnome.desktop.interface font-rendering automatic"))
        machine.sleep(3)
        usual, usual_step = bars("letters-automatic")
        print(f"with GTK's own way {usual:.2f} pixels thick; one every {usual_step:.2f}")
        check(abs(step - usual_step) < 0.05, f"text is wider or narrower: {step:.2f}, not {usual_step:.2f}")
        machine.succeed(user_sh("gsettings reset org.gnome.desktop.interface font-rendering"))
        machine.send_key("alt-q")
        wait_for(text, 0, "closing Gimbal Text")

    with subtest("Alt+T opens Gimbal Terminal, in a group of its own"):
        machine.send_key("alt-t")
        window = wait_for(app, 1, "Alt+T")[0]
        group = machine.succeed(f"cat /proc/{window['pid']}/cgroup").strip()
        print(group)
        scope = group.rsplit("/", 1)[-1]
        check("app-graphical.slice" in group and scope.endswith(".scope"),
              f"the terminal isn't in a scope of its own: {group}")
        policy = machine.succeed(user_sh(
            f"systemctl --user show -P OOMPolicy {shlex.quote(scope)}")).strip()
        check(policy == "continue", f"the terminal's scope has OOMPolicy={policy}, not continue")

    with subtest("what is typed runs"):
        type_in("which-terminal typed; pwd > /tmp/where")
        check(answer("which-typed", "a typed command didn't run") == "gimbal-terminal",
              "the shell isn't in Gimbal Terminal")
        check(answer("where", "pwd didn't run") == f"/home/{user}", "Alt+T doesn't start at home")
        shot("typed")

    with subtest("a command that takes too much memory ends alone"):
        machine.succeed(user_sh(
            f"systemctl --user set-property --runtime {shlex.quote(scope)} "
            "MemoryMax=1500M MemorySwapMax=0"))
        type_in("hungry; which-terminal after")
        answer("which-after", "nothing ran after the hungry command: its terminal is gone")
        events = machine.succeed(
            "cat " + shlex.quote(f"/sys/fs/cgroup{group.split(':', 2)[2]}/memory.events"))
        print(events)
        killed = next(int(l.split()[1]) for l in events.splitlines() if l.startswith("oom_kill "))
        check(killed >= 1, "the kernel didn't end the hungry command, so this says nothing")
        check([w["pid"] for w in windows(app)] == [window["pid"]], "the terminal isn't the same one")
        shot("after-hungry")

    with subtest("the launcher has it"):
        machine.send_key("alt-spc")
        machine.sleep(5)
        machine.send_chars("gimbal terminal")
        machine.sleep(3)
        shot("launcher")
        machine.send_chars("\n")
        two = wait_for(app, 2, "the launcher")
        check(len({w["pid"] for w in two}) == 1, "the second window is a second app")
        type_in("exit")
        wait_for(app, 1, "exit")

    with subtest("programs that need a terminal get this one"):
        machine.send_key("alt-spc")
        machine.sleep(5)
        machine.send_chars("needs one")
        machine.sleep(3)
        machine.send_chars("\n")
        got = answer("which-launcher", "the launcher didn't start a program that needs a terminal")
        check(got == "gimbal-terminal", f"the launcher's terminal is {got!r}")
        machine.succeed("rm /tmp/which-launcher")
        # As GTK apps do it, Gimbal Files too. (Those go on running; gio doesn't,
        # and its unit would take the terminal along.)
        machine.succeed(user_sh(
            "systemd-run --user --collect -p KillMode=process ${pkgs.glib.bin}/bin/gio launch "
            "/run/current-system/sw/share/applications/which-terminal.desktop"))
        got = answer("which-launcher", "a GTK app didn't start a program that needs a terminal")
        check(got == "gimbal-terminal", f"a GTK app's terminal is {got!r}")
        # As storage.nix and gimbal-maya do.
        machine.succeed(user_sh(
            "systemd-run --user --collect -- "
            "xdg-terminal-exec --title='A Title' -e sh -c 'which-terminal gimbal'"))
        got = answer("which-gimbal", "xdg-terminal-exec didn't open a terminal")
        check(got == "gimbal-terminal", f"xdg-terminal-exec's terminal is {got!r}")
        # Each of those windows closed with its program.
        wait_for(app, 1, "programs that ended")

    with subtest("Ghostty is there, for who prefers it"):
        machine.succeed(user_sh("echo com.mitchellh.ghostty.desktop > ~/.config/xdg-terminals.list"))
        machine.send_key("alt-t")
        ghostty = wait_for("com.mitchellh.ghostty", 1, "Alt+T with Ghostty chosen")[0]
        machine.sleep(5)
        shot("ghostty")
        machine.succeed(user_sh("rm ~/.config/xdg-terminals.list"))
        machine.succeed(f"kill {ghostty['pid']}")
        wait_for("com.mitchellh.ghostty", 0, "closing Ghostty")

    with subtest("a key that comes up while a new tab opens isn't typed there"):
        # Gimbal's hold-a-key service holds the keyboard for one text field at a
        # time; "ttttt" stood in the new tab when it missed the T coming up.
        for held in [5, 10, 15, 20, 25, 40]:
            machine.send_monitor_command(f"sendkey ctrl-shift-t {held}")
            machine.sleep(1)
            type_in(f"touch /tmp/tab-{held}; exit")
            machine.sleep(1)
            if machine.execute(f"test -e /tmp/tab-{held}")[0] != 0:
                fail(f"something else was typed in a new tab, with T held for {held} ms")

    with subtest("the tabs come back after logging out and in"):
        type_in("cd /etc")
        machine.sleep(1)
        machine.send_key("ctrl-shift-t")
        machine.sleep(3)
        type_in("cd /var; which-terminal tab")
        answer("which-tab", "the second tab doesn't run anything")
        machine.sleep(3)
        shot("two-tabs")
        machine.succeed(user_sh("noctalia msg session logout"))
        machine.wait_until_succeeds(f"! test -e /proc/{window['pid']}", timeout=30)
        log_in()
        close_welcome()
        machine.send_key("alt-t")
        wait_for(app, 1, "Alt+T after logging in again")
        type_in("pwd > /tmp/came-back; which-terminal back")
        answer("which-back", "nothing runs in the tab that came back")
        where = machine.succeed("cat /tmp/came-back").strip()
        check(where == "/var", f"the tab that was used last came back in {where!r}")
        machine.sleep(3)
        shot("tabs-are-back")
        # The other one starts its shell when somebody goes there.
        machine.send_key("ctrl-pgup")
        machine.sleep(2)
        type_in("pwd > /tmp/first; which-terminal first")
        answer("which-first", "nothing runs in the first tab")
        where = machine.succeed("cat /tmp/first").strip()
        check(where == "/etc", f"the first tab came back in {where!r}")
  '';
}
