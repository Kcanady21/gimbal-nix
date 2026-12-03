# Verified recipes (gimbal-manager-prompts/SCOPE-APPS.md, A12 and P6c1):
# apps that need the system set up, not just a package. Each id has a
# module beside this file (recipes/<id>.nix) that says what the recipe
# means in NixOS settings; Gimbal Manager only adds `{ id, users }` to
# apps.json, and the rebuild does the rest. Nothing here is a script.
#
# Fields, all read by Gimbal Manager through the index:
# - name, summary: for the screen;
# - changes: what turning it on does, in plain words;
# - links: install-command links it stands for, normalized like
#   lib/install-commands.nix keys (a key also matches longer paths);
# - packages: Debian/Fedora package names it provides, so a recorded
#   `apt-get install` of only these (and base packages) is covered;
# - covers: other recorded lines it makes unnecessary; a line is covered
#   when it contains every word of one entry (as parts of its words);
# - distro: the Linux to show its script in the sandbox (ubuntu, fedora).
{
  docker = {
    name = "Docker";
    summary = "Runs containers. Gimbal turns on the Docker service and adds you to its group, so docker works without sudo.";
    changes = [ "Turn on the Docker service" "Add you to the docker group" ];
    links = [ "get.docker.com" "test.docker.com" ];
    packages = [
      "docker-ce" "docker-ce-cli" "containerd.io" "docker-compose-plugin"
      "docker-ce-rootless-extras" "docker-buildx-plugin" "docker-model-plugin"
      "docker.io" "docker-compose" "docker" "moby-engine"
    ];
    covers = [
      "usermod docker"
      "gpasswd docker"
      "groupadd docker"
      "systemctl docker"
      "service docker"
      "download.docker.com"
      "docker.list"
      "docker.asc"
      "docker.gpg"
      "docker-ce.repo"
      "dockerd-rootless-setuptool"
    ];
    distro = "ubuntu";
  };

  tailscale = {
    name = "Tailscale";
    summary = "A private network between your devices. Gimbal turns on the Tailscale service and makes you its operator, so tailscale up works without sudo.";
    changes = [ "Turn on the Tailscale service" "Let you run tailscale up without sudo" ];
    links = [ "tailscale.com/install.sh" "pkgs.tailscale.com" ];
    packages = [ "tailscale" "tailscale-archive-keyring" ];
    covers = [
      "systemctl tailscaled"
      "service tailscaled"
      "pkgs.tailscale.com"
      "tailscale.list"
      "tailscale-archive-keyring"
      "tailscale.repo"
      "tailscale set --operator"
    ];
    distro = "ubuntu";
  };
}
