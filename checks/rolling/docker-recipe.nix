# HANDOFF-21 T7: Docker from unstable, with unstable's NixOS module, and
# Gimbal's Docker recipe.
#   nix build .#checks.x86_64-linux.rolling-docker
#
# A sandboxed VM with the recipe on (recipes/docker.nix) for one user, no
# network: dockerd starts and is the package the recipe chose; the user
# (in the docker group, not root) runs `docker version` and `docker info`;
# a tiny image built offline with dockerTools is loaded and run and prints
# its line; `docker compose version` and `docker buildx version` answer.
# The versions of Docker, containerd, runc, Compose and Buildx are kept in
# the result (docker/versions.txt). Every failure prints "FAIL:".
{ pkgs, lib, rollingFor, dockerModule }:
let
  docker = rollingFor.docker.docker;
  image = pkgs.dockerTools.buildImage {
    name = "gimbal-hello";
    tag = "test";
    copyToRoot = [ pkgs.busybox ];
    config.Cmd = [ "/bin/sh" "-c" "echo gimbal-docker-ok" ];
  };
in
pkgs.testers.runNixOSTest {
  name = "rolling-docker";

  nodes.machine = { ... }: {
    imports = [ dockerModule ../../recipes/docker.nix ];
    _module.args = { inherit rollingFor; };
    gimbal.recipes.docker.users = [ "alice" ];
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
        check(code == 0, f"{cmd} failed for the docker group's user: {out.strip()[-200:]}")
        return out

    machine.wait_for_unit("sockets.target")
    machine.succeed("systemctl start docker.service")
    machine.wait_for_unit("docker.service")

    with subtest("dockerd is the recipe's package"):
        start = machine.succeed("systemctl show -p ExecStart --value docker")
        check("${docker}/bin/dockerd" in start, f"docker.service doesn't start ${docker}/bin/dockerd: {start[:200]}")

    with subtest("the docker group's user runs docker without root"):
        check(machine.succeed("id -u alice").strip() != "0", "alice is root")
        v = alice("docker version")
        check("${docker.version}" in v, "docker version doesn't say ${docker.version}")
        alice("docker info")

    with subtest("an image loads and runs"):
        alice("docker load -i ${image}")
        out = alice("docker run --rm --network=none gimbal-hello:test")
        check("gimbal-docker-ok" in out, "the container didn't print its line")

    with subtest("compose and buildx answer"):
        compose = alice("docker compose version")
        buildx = alice("docker buildx version")

    with subtest("what Docker brings"):
        server = machine.succeed("sudo -u alice docker version --format '{{json .Server.Components}}'")
        comps = {c["Name"]: c["Version"] for c in json.loads(server)}
        text = "\n".join(
            [f"{name} {version}" for name, version in comps.items()]
            + ["compose " + compose.strip(), "buildx " + buildx.strip()]
        )
        print(text)
        machine.succeed(f"mkdir -p /tmp/keep && cat > /tmp/keep/versions.txt <<'GIMBAL_EOF'\n{text}\nGIMBAL_EOF")
        machine.copy_from_machine("/tmp/keep/versions.txt", "docker")
  '';
}
