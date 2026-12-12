# N6: NixOS VM test that replaces the Ubuntu canary.
#
# Boots a Gimbal configuration, autologs in through greetd's initial_session
# into `gimbal-session start`, and checks readiness, app scopes, teardown, the
# stale-display fix (R1), the readiness fallback (R2), the bad-compositor-path
# rule (R3), the single session entry (R5) and Handoff 19's capability
# wrapper (Mango has CAP_SYS_NICE, what it starts doesn't). Mango runs on wlroots' headless
# backend with Mesa's llvmpipe, because the test VM has no GLES display.
{ pkgs, gimbalSessionPkg, gimbalSessionModule, mangoPkg, ... }:

let
  headlessEnv = {
    WLR_BACKENDS = "headless";
    WLR_RENDERER = "gles2";
    LIBGL_ALWAYS_SOFTWARE = "1";
    GALLIUM_DRIVER = "llvmpipe";
    EGL_PLATFORM = "surfaceless";
    # wlroots refuses a software GLES renderer unless this is set.
    WLR_RENDERER_ALLOW_SOFTWARE = "1";
  };

  # R2: a compositor that starts the real Mango but never signals ready. It
  # drops "-r" and its value from the argv gimbal-session passes and keeps the
  # rest (-s <finalize>), so Mango comes up and `start` waits out the real
  # ready_timeout before falling back. This is the S3 canary case: a Mango that
  # starts but breaks the handshake.
  noReadyMango = pkgs.writeShellScript "mango-no-ready" ''
    args=()
    skip_next=0
    for arg in "$@"; do
      if [ "$skip_next" = 1 ]; then skip_next=0; continue; fi
      if [ "$arg" = "-r" ]; then skip_next=1; continue; fi
      args+=("$arg")
    done
    exec ${mangoPkg}/bin/mango "''${args[@]}"
  '';

  # Runtime overrides of /etc/gimbal-session/config (the module's file is a
  # symlink into the read-only store, so each writes a regular file).
  noReadyConfig = pkgs.writeText "gimbal-session-no-ready-config" ''
    compositor.path = ${noReadyMango}
    fallback.path = ${mangoPkg}/bin/mango
  '';

  # R3: only the compositor is bad, the fallback is usable.
  brokenConfig = pkgs.writeText "gimbal-session-broken-config" ''
    compositor.path = /nonexistent/gimbal-test-mango
    fallback.path = ${mangoPkg}/bin/mango
  '';

  # Handoff 19: Mango's config in the test VM starts one child, which records
  # its own capability sets.
  childProbeConfig = pkgs.writeText "mango-child-probe.conf" ''
    exec_once=${pkgs.gnugrep}/bin/grep ^Cap /proc/self/status > /tmp/mango-child-caps
  '';

  # R3: both are bad, so there is nothing safe to fall back to.
  bothBrokenConfig = pkgs.writeText "gimbal-session-both-broken-config" ''
    compositor.path = /nonexistent/gimbal-test-mango
    fallback.path = /nonexistent/gimbal-test-fallback
  '';
in
pkgs.testers.nixosTest {
  name = "gimbal-session";

  nodes.machine = { config, pkgs, ... }: {
    imports = [ gimbalSessionModule ];

    # A reduced Gimbal configuration: the gimbal.session module, greetd
    # autologin and a normal user. The hardware/storage/swap and home-manager
    # desktop modules are intentionally left out of the disposable test VM; the
    # session core is what is tested. R5: no plain Mango session entry is added
    # (desktop/mango.nix sets programs.mango.addLoginEntry = false), so only
    # gimbal.desktop is registered.
    gimbal.session.enable = true;
    gimbal.session.compositor = mangoPkg;
    gimbal.session.package = gimbalSessionPkg;
    # Handoff 19: the same wrapper as desktop/mango.nix.
    security.wrappers.mango = {
      owner = "root";
      group = "root";
      capabilities = "cap_sys_nice+ep";
      source = "${mangoPkg}/bin/mango";
    };
    gimbal.session.compositorPath = "${config.security.wrapperDir}/mango";
    systemd.tmpfiles.rules = [
      "d /home/kyle/.config 0755 kyle users -"
      "d /home/kyle/.config/mango 0755 kyle users -"
      "L+ /home/kyle/.config/mango/config.conf - - - - ${childProbeConfig}"
    ];

    users.users.kyle = {
      isNormalUser = true;
      uid = 1000;
      linger = true;
      extraGroups = [ "video" "render" "wheel" ];
    };
    # greetd's own module creates the `greeter` account.

    # NixOS puts environment.sessionVariables into the systemd user manager's
    # environment, which the transient gimbal-mango.service inherits.
    environment.sessionVariables = headlessEnv;

    services.greetd = {
      enable = true;
      restart = false;
      settings = {
        default_session = {
          command = "${pkgs.bash}/bin/bash -lc 'sleep infinity'";
          user = "greeter";
        };
        initial_session = {
          command = "${gimbalSessionPkg}/bin/gimbal-session start";
          user = "kyle";
        };
      };
    };

    # greetd's PAM stack, a session bus and a quiet test VM.
    services.dbus.enable = true;
    documentation.enable = false;

    # R5: expose the desktops derivation (the system's registered session
    # data) so the test can inspect share/wayland-sessions.
    environment.etc."gimbal-session/session-desktops".text =
      "${config.services.displayManager.sessionData.desktops}";

    system.stateVersion = "26.11";
    virtualisation.memorySize = 2048;
    virtualisation.cores = 2;
    virtualisation.graphics = false;
    # scenefx's GLES2 renderer opens a DRM render node even on the headless
    # backend. The stock test VM has no GPU at all, so give it a plain
    # virtio-gpu PCI device (2D only, no virgl needed) purely to get
    # /dev/dri/renderD128. Mesa then renders on llvmpipe.
    virtualisation.qemu.options = [ "-device virtio-gpu-pci" ];
    boot.kernelModules = [ "virtio_gpu" ];
  };

  testScript = ''
    no_ready_config = "${noReadyConfig}"
    broken_config = "${brokenConfig}"
    both_broken_config = "${bothBrokenConfig}"
    start_log = "/home/kyle/.local/state/gimbal-session/start.log"
    state_dir = "/home/kyle/.local/state/gimbal-session"

    def as_kyle(cmd):
        """Run a command as kyle with the session bus and runtime dir set."""
        return (
            "sudo -u kyle HOME=/home/kyle XDG_RUNTIME_DIR=/run/user/1000 "
            "XDG_STATE_HOME=/home/kyle/.local/state "
            "DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus " + cmd
        )

    def caps(text):
        """The Cap* lines of a /proc/<pid>/status, as integers."""
        out = {}
        for line in text.splitlines():
            name, _, value = line.partition(":")
            if name.startswith("Cap"):
                out[name] = int(value.strip(), 16)
        return out

    CAP_SYS_NICE = 1 << 23

    def terminate_session():
        sid = machine.succeed(
            "loginctl list-sessions --no-legend | awk '/kyle/ && /seat0/ {print $1; exit}'"
        ).strip()
        if sid:
            machine.succeed(f"loginctl terminate-session {sid}")
        machine.sleep(1)

    def relogin(config_path=None):
        """End the current login and restart greetd so initial_session logs in
        again. Optionally install a runtime /etc/gimbal-session/config first.
        Each `start` rotates start.log at startup; removing it here means the
        file we then grep belongs to this login only."""
        terminate_session()
        if config_path is not None:
            machine.succeed(
                "rm -f /etc/gimbal-session/config && "
                f"install -Dm0644 {config_path} /etc/gimbal-session/config"
            )
        machine.succeed(f"rm -f {start_log}")
        # greetd only runs initial_session on its first start since boot; it
        # gates that on this runfile (greetd(5) "general.runfile"). Clear it so
        # the restart below really logs kyle in again.
        machine.succeed("rm -f /run/greetd.run")
        machine.succeed("systemctl restart greetd")
        machine.wait_until_succeeds("systemctl is-active greetd", timeout=60)
        machine.wait_until_succeeds(f"test -s {start_log}", timeout=60)

    machine.wait_for_unit("multi-user.target")

    with subtest("R5: only gimbal.desktop is registered"):
        desktops = machine.succeed("cat /etc/gimbal-session/session-desktops").strip()
        entries = machine.succeed(
            f"ls -1 '{desktops}/share/wayland-sessions/'"
        ).strip().split()
        assert entries == ["gimbal.desktop"], f"session entries: {entries}"
        machine.succeed(
            f"grep -q '^Exec=.*/bin/gimbal-session start' "
            f"'{desktops}/share/wayland-sessions/gimbal.desktop'"
        )

    with subtest("greetd autologin into gimbal-session start"):
        machine.wait_until_succeeds("systemctl is-active greetd")
        machine.wait_until_succeeds("pgrep -f 'gimbal-session start' >/dev/null", timeout=60)
        # A real logind seat session must exist (requirement 2 / design §2).
        machine.wait_until_succeeds(
            "loginctl list-sessions --no-legend | grep -q 'kyle.*seat0'", timeout=60
        )

    with subtest("readiness: -r byte, finalize and graphical-session.target"):
        machine.wait_until_succeeds(
            as_kyle("systemctl --user is-active gimbal-mango.service"), timeout=90
        )
        machine.wait_until_succeeds(
            as_kyle("systemctl --user is-active graphical-session.target"), timeout=90
        )
        # gimbal-session only prints this after both the -r write and a valid
        # finalize handshake have arrived and the environment was imported.
        machine.wait_until_succeeds(
            "grep -q 'ready: .* imported, gimbal-session.target active' "
            f"{start_log}",
            timeout=90,
        )
        machine.succeed(
            f"grep -q 'compositor argv: .* -r 3 -s ' {start_log}"
        )
        machine.succeed(
            as_kyle("systemctl --user show gimbal-mango.service -p ManagedOOMPreference")
            + " | grep -q avoid"
        )

    with subtest("H19: Mango runs through the wrapper with CAP_SYS_NICE; its children don't"):
        machine.succeed(
            "grep -qxF 'compositor.path = /run/wrappers/bin/mango' /etc/gimbal-session/config"
        )
        machine.succeed(
            "grep -qxF 'fallback.path = ${mangoPkg}/bin/mango' /etc/gimbal-session/config"
        )
        machine.succeed(f"grep -qF 'compositor argv: /run/wrappers/bin/mango ' {start_log}")
        pid = machine.succeed(
            as_kyle("systemctl --user show gimbal-mango.service -p MainPID --value")
        ).strip()
        assert pid and pid != "0", pid
        exe = machine.succeed(f"readlink /proc/{pid}/exe").strip()
        assert exe == "${mangoPkg}/bin/mango", exe
        mango_caps = caps(machine.succeed(f"cat /proc/{pid}/status"))
        print(f"H19 mango {exe}: " + ", ".join(f"{k}={v:016x}" for k, v in mango_caps.items()))
        assert mango_caps["CapEff"] & CAP_SYS_NICE, mango_caps
        assert mango_caps["CapPrm"] & CAP_SYS_NICE, mango_caps
        assert mango_caps["CapAmb"] == 0, mango_caps
        machine.wait_until_succeeds("test -s /tmp/mango-child-caps", timeout=30)
        child_caps = caps(machine.succeed("cat /tmp/mango-child-caps"))
        print("H19 mango's child: " + ", ".join(f"{k}={v:016x}" for k, v in child_caps.items()))
        for name in ("CapEff", "CapPrm", "CapAmb"):
            assert child_caps[name] == 0, child_caps

    with subtest("app -- lands in its own scope under app.slice"):
        machine.succeed(
            as_kyle(
                "nohup ${gimbalSessionPkg}/bin/gimbal-session app -- sleep 300 "
                ">/tmp/app-test.log 2>&1 &"
            )
        )
        machine.wait_until_succeeds(
            as_kyle(
                "systemctl --user list-units --no-legend 'app-gimbal-sleep-*.scope' "
                "| grep -q running"
            ),
            timeout=30,
        )
        scope = machine.succeed(
            as_kyle(
                "systemctl --user list-units --no-legend 'app-gimbal-sleep-*.scope' "
                "| awk '/running/ {print $1; exit}'"
            )
        ).strip()
        assert scope.startswith("app-gimbal-sleep-"), scope
        machine.succeed(
            as_kyle(f"systemctl --user show '{scope}' -p ControlGroup")
            + " | grep -q '/app.slice/app-graphical.slice/'"
        )

    with subtest("teardown removes every unit gimbal-session started"):
        sid = machine.succeed(
            "loginctl list-sessions --no-legend | awk '/kyle/ && /seat0/ {print $1; exit}'"
        ).strip()
        assert sid, "no seat0 session to terminate"
        machine.succeed(f"loginctl terminate-session {sid}")
        # Assert after 1 s, well inside the 5 s budget; the teardown itself
        # takes ~250 ms in this VM.
        machine.sleep(1)
        active = machine.succeed(
            as_kyle(
                "systemctl --user list-units --no-legend --state=active "
                "'gimbal-*' 'app-gimbal-*'"
            )
        ).strip()
        assert active == "", f"gimbal units still active after teardown: {active}"
        machine.succeed(
            "journalctl -b --no-pager | grep -q 'gimbal-session: teardown complete'"
        )

    with subtest("R1: a stale inherited display does not reach the compositor"):
        # Linger keeps the user manager alive across logout. A plain-Mango
        # login, or gimbal-session's own fallback, imports these and never
        # removes them. Without UnsetEnvironment on gimbal-mango.service the
        # next managed start sees them, Mango tries a nested backend and
        # gimbal-session falls back too.
        machine.succeed(
            as_kyle(
                "systemctl --user set-environment "
                "WAYLAND_DISPLAY=wayland-stale DISPLAY=:99"
            )
        )
        relogin()
        machine.wait_until_succeeds(
            as_kyle("systemctl --user is-active gimbal-mango.service"), timeout=90
        )
        machine.wait_until_succeeds(
            f"grep -q 'ready: .* imported, gimbal-session.target active' {start_log}",
            timeout=90,
        )
        machine.succeed(f"! grep -q 'falling back' {start_log}")
        # The compositor's own environment must not carry the stale values.
        pid = machine.succeed(
            as_kyle("systemctl --user show gimbal-mango.service -p MainPID --value")
        ).strip()
        assert pid and pid != "0", pid
        comp_env = machine.succeed(f"tr '\\0' '\\n' < /proc/{pid}/environ")
        assert "WAYLAND_DISPLAY=wayland-stale" not in comp_env, comp_env
        assert "DISPLAY=:99" not in comp_env, comp_env
        # Clean up the deliberately stale values for the following subtests.
        terminate_session()
        machine.succeed(
            as_kyle("systemctl --user unset-environment WAYLAND_DISPLAY DISPLAY")
        )

    with subtest("R2: a Mango that never signals ready falls back (design §7.2)"):
        # ready.timeout stays at its real 20 s value; the subtest therefore
        # takes ~20 s longer than the others.
        relogin(no_ready_config)
        machine.wait_until_succeeds(
            f"grep -q 'timed out after 20s waiting for Mango' {start_log}",
            timeout=90,
        )
        machine.succeed(f"grep -q 'falling back to' {start_log}")
        machine.succeed(f"test -f {state_dir}/fallback")
        # Plain Mango is now the login command itself, in kyle's seat0 session.
        machine.wait_until_succeeds("pgrep -u kyle -x mango >/dev/null", timeout=60)
        machine.wait_until_succeeds(
            "loginctl list-sessions --no-legend | grep -q 'kyle.*seat0'", timeout=60
        )
        active = machine.succeed(
            as_kyle(
                "systemctl --user list-units --no-legend --state=active "
                "'gimbal-*' 'app-gimbal-*'"
            )
        ).strip()
        assert active == "", f"gimbal units still active after fallback: {active}"

    with subtest("R3: a bad compositor path with a good fallback falls back"):
        relogin(broken_config)
        machine.wait_until_succeeds(
            f"grep -q 'configuration error: compositor.path' {start_log}",
            timeout=60,
        )
        machine.succeed(f"grep -q 'falling back to' {start_log}")
        machine.succeed(f"test -f {state_dir}/fallback")
        machine.wait_until_succeeds("pgrep -u kyle -x mango >/dev/null", timeout=60)
        # Handoff 19: the fallback is the plain store binary, not the wrapper.
        fallback_pid = machine.succeed("pgrep -u kyle -x mango").split()[0]
        exe = machine.succeed(f"readlink /proc/{fallback_pid}/exe").strip()
        assert exe == "${mangoPkg}/bin/mango", exe
        fallback_caps = caps(machine.succeed(f"cat /proc/{fallback_pid}/status"))
        print(f"H19 fallback {exe}: CapEff={fallback_caps['CapEff']:016x}")
        assert fallback_caps["CapEff"] == 0, fallback_caps
        active = machine.succeed(
            as_kyle(
                "systemctl --user list-units --no-legend --state=active "
                "'gimbal-*' 'app-gimbal-*'"
            )
        ).strip()
        assert active == "", f"gimbal units still active after fallback: {active}"

    with subtest("R3: two bad paths exit with a clean configuration error"):
        terminate_session()
        machine.succeed(
            "rm -f /etc/gimbal-session/config && "
            f"install -Dm0644 {both_broken_config} /etc/gimbal-session/config"
        )
        out = machine.fail(
            "sudo -u kyle XDG_RUNTIME_DIR=/run/user/1000 "
            "${gimbalSessionPkg}/bin/gimbal-session start 2>&1"
        )
        assert "configuration error" in out, out
        assert "/nonexistent/gimbal-test-mango" in out, out
        assert "falling back" not in out, out
        machine.fail("pgrep -x mango >/dev/null")
  '';
}
