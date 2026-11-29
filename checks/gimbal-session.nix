# N6: NixOS VM test that replaces the Ubuntu canary.
#
# Boots a Gimbal configuration, autologs in through greetd's initial_session
# into `gimbal-session start`, and checks readiness, app scopes, teardown and
# the broken-compositor path. Mango runs on wlroots' headless backend with
# Mesa's llvmpipe, because the test VM has no GLES display.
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

  # The gimbal.session NixOS module writes /etc/gimbal-session/config. The
  # test overrides it at runtime for the broken-compositor check.
  brokenConfig = pkgs.writeText "gimbal-session-broken-config" ''
    compositor.path = /nonexistent/gimbal-test-mango
    fallback.path = ${mangoPkg}/bin/mango
  '';
in
pkgs.testers.nixosTest {
  name = "gimbal-session";

  nodes.machine = { config, pkgs, ... }: {
    imports = [ gimbalSessionModule ];

    # A reduced Gimbal configuration: the gimbal.session module, the Mango
    # fork's package/session entry, greetd autologin and a normal user. The
    # hardware/storage/swap and home-manager desktop modules are intentionally
    # left out of the disposable test VM; the session core is what is tested.
    gimbal.session.enable = true;
    gimbal.session.compositor = mangoPkg;
    gimbal.session.package = gimbalSessionPkg;

    services.displayManager.sessionPackages = [ mangoPkg ];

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
    def as_kyle(cmd):
        """Run a command as kyle with the session bus and runtime dir set."""
        return (
            "sudo -u kyle HOME=/home/kyle XDG_RUNTIME_DIR=/run/user/1000 "
            "XDG_STATE_HOME=/home/kyle/.local/state "
            "DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus " + cmd
        )

    machine.wait_for_unit("multi-user.target")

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
            "/home/kyle/.local/state/gimbal-session/start.log",
            timeout=90,
        )
        machine.succeed(
            "grep -q 'compositor argv: .* -r 3 -s ' "
            "/home/kyle/.local/state/gimbal-session/start.log"
        )
        machine.succeed(
            as_kyle("systemctl --user show gimbal-mango.service -p ManagedOOMPreference")
            + " | grep -q avoid"
        )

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

    with subtest("broken compositor path fails cleanly (design §7)"):
        # Override /etc/gimbal-session/config with a nonexistent compositor.
        # validate_binary_paths() in config.rs rejects it before readiness, so
        # the code implements the "clean failure back to the greeter" branch,
        # NOT the exec-plain-mango fallback.
        # /etc/gimbal-session/config is a symlink into the read-only store.
        machine.succeed(
            "rm -f /etc/gimbal-session/config && "
            "install -Dm0644 ${brokenConfig} /etc/gimbal-session/config"
        )
        out = machine.fail(
            "sudo -u kyle XDG_RUNTIME_DIR=/run/user/1000 "
            "${gimbalSessionPkg}/bin/gimbal-session start 2>&1"
        )
        assert "configuration error" in out, out
        assert "/nonexistent/gimbal-test-mango" in out, out
        still_active = machine.succeed(
            "sudo -u kyle XDG_RUNTIME_DIR=/run/user/1000 systemctl --user "
            "list-units --no-legend --state=active gimbal-mango.service"
        ).strip()
        assert still_active == "", f"Mango still active after broken config: {still_active}"

    # A deliberately broken compositor in the *configuration* (rather than
    # at runtime) makes the readiness subtest above fail, which is what the
    # report's negative control changes.
  '';
}
