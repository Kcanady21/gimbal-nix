# M45 A3: Docker and Tailscale pinned across a package-set move.
#   nix build .#checks.x86_64-linux.apps-pinned-vm
#
# The recipes' modules still come from Gimbal OS, while their packages come
# from the pinned set (Gimbal OS's stable set) rather than the moved rolling
# inputs. The VM has no network: dockerd starts, the docker group's user
# runs `docker run hello-world` from a local image, and tailscaled starts and
# answers `tailscale status --json`. Evaluation of apps.nix's own pin wiring
# is checks/apps-pinned.nix.
{ pkgs, lib, rollingFor, dockerModule }:
let
  pinned = (import (builtins.fetchTree {
    type = "github";
    owner = "NixOS";
    repo = "nixpkgs";
    rev = "58ac2f0e900fb9d4929b18f4e4c5864aeabeb978";
    narHash = "sha256-cYyke1a3amlesLdu33moyhg7741pkxk5mSHfta6kYyo=";
  }) { system = "x86_64-linux"; });
  hello = pinned.dockerTools.buildImage {
    name = "hello-world";
    tag = "latest";
    copyToRoot = [ pinned.busybox ];
    config.Cmd = [ "/bin/sh" "-c" "echo hello-world" ];
  };
in
pkgs.testers.runNixOSTest {
  name = "apps-pinned-vm";

  nodes.machine = { pkgs, ... }: {
    imports = [
      dockerModule
      ../recipes/docker.nix
      ../recipes/tailscale.nix
      ({ lib, ... }: {
        options.gimbal.recipePkgs = lib.mkOption {
          type = lib.types.attrsOf lib.types.raw;
          default = { };
        };
      })
    ];
    _module.args = { inherit rollingFor; };
    gimbal.recipePkgs = {
      docker = pinned;
      tailscale = pinned;
    };
    gimbal.recipes.docker.users = [ "alice" ];
    gimbal.recipes.tailscale.users = [ "alice" ];
    users.users.alice.isNormalUser = true;
    documentation.enable = false;
    system.stateVersion = "26.11";
    virtualisation.memorySize = 2048;
    virtualisation.diskSize = 4096;
  };

  testScript = ''
    import json

    def fail(msg):
      print(f"FAIL: {msg}")
      raise Exception(msg)

    def check(cond, msg):
      if not cond:
        fail(msg)

    def alice(cmd):
      code, out = machine.execute(f"sudo -u alice {cmd} 2>&1")
      print(f"$ {cmd}\n{out}")
      check(code == 0, f"{cmd} failed: {out.strip()[-200:]}")
      return out

    with subtest("Docker's pinned package starts"):
      machine.wait_for_unit("sockets.target")
      machine.succeed("systemctl start docker.service")
      machine.wait_for_unit("docker.service")
      start = machine.succeed("systemctl show -p ExecStart --value docker")
      check("${pinned.docker}/bin/dockerd" in start,
            "docker.service doesn't run pinned ${pinned.docker}/bin/dockerd")
      check("${pinned.docker}/bin/dockerd" != "${rollingFor.docker.docker}/bin/dockerd",
            "the pinned Docker is on the moved input, not the pinned set")
      v = alice("docker version")
      check("${pinned.docker.version}" in v, "docker version isn't the pinned one")

    with subtest("docker run hello-world"):
      alice("docker load -i ${hello}")
      out = alice("docker run --rm hello-world")
      check("hello-world" in out, "docker run hello-world didn't print its line")

    with subtest("Tailscale's pinned package starts and answers status"):
      machine.wait_for_unit("tailscaled.service")
      exe = machine.succeed("readlink -f /proc/$(systemctl show -p MainPID --value tailscaled)/exe").strip()
      check(exe.startswith("${pinned.tailscale}"), f"tailscaled runs {exe}, not pinned ${pinned.tailscale}")
      check("${pinned.tailscale}" != "${rollingFor.tailscale.tailscale}",
            "the pinned Tailscale is on the moved input, not the pinned set")
      out = machine.succeed("tailscale version")
      check(out.splitlines()[0].strip() == "${pinned.tailscale.version}",
            f"tailscale version says {out.splitlines()[0]!r}, not pinned ${pinned.tailscale.version}")
      machine.wait_until_succeeds("tailscale status --json >/dev/null", timeout=60)
      s = json.loads(machine.succeed("tailscale status --json"))
      check(s.get("BackendState") in ("NeedsLogin", "Stopped", "NoState", "Starting"),
            f"signed-out BackendState is {s.get('BackendState')!r}")
  '';
}
