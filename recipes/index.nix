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
# - packages: Debian package names it provides, so a recorded
#   `apt-get install` of only these (and base packages) is covered;
# - covers: other recorded lines it makes unnecessary; a line is covered
#   when it contains every word of one entry (as parts of its words);
# - distro: the Linux to show its script in the sandbox (ubuntu; scripts are
#   translated from their Debian path only, A13);
# - flathub: the Flatpak of the same app, so Gimbal Manager's search shows
#   the two as one app, the recipe as its NixOS kind (P5b follow-up);
# - unfree: package names (lib.getName) the recipe needs allowed when it
#   isn't open source; apps.nix allows them while the recipe is on;
# - debNote: what the vendor's .deb lacks without the recipe, shown beside
#   the .deb choice when its Package: is in `packages` (P5f, F2);
# - ownCovers: like covers, but only for the recipe's own install script
#   (the command is one of its links), for lines too general to claim in
#   other scripts (P6d, C3);
# - package: the nixpkgs attribute the recipe's NixOS module installs, for
#   recipes whose version the person chooses (M41, D19: "Most up to date"
#   from NixOS's rolling builds, or "Stable" from Gimbal OS's nixpkgs).
#   apps.nix adds its `version`, `latestVersion` and `pname` to the index.
#   Docker and Tailscale always follow the rolling builds (HANDOFF-21), and
#   R and Maya have their own (HANDOFF-16, HANDOFF-20), so they have none.
{
  docker = {
    name = "Docker";
    summary = "Runs containers. Gimbal turns on the Docker service and adds you to its group, so docker works without sudo.";
    changes = [ "Turn on the Docker service" "Add you to the docker group" ];
    links = [ "get.docker.com" "test.docker.com" ];
    packages = [
      "docker-ce" "docker-ce-cli" "containerd.io" "docker-compose-plugin"
      "docker-ce-rootless-extras" "docker-buildx-plugin" "docker-model-plugin"
      "docker.io" "docker-compose"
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
      "dockerd-rootless-setuptool"
    ];
    distro = "ubuntu";
  };

  steam = {
    name = "Steam";
    package = "steam";
    summary = "Valve's game store and launcher. Gimbal turns on NixOS's Steam setting, with what games and controllers need.";
    changes = [
      "Install Steam with the 32-bit graphics and libraries games need"
      "Let controllers like the Steam Controller and DualSense work"
      "Open the firewall for Remote Play and game transfers on your network"
    ];
    links = [ ];
    packages = [ "steam-launcher" "steam-installer" "steam" ];
    covers = [ ];
    distro = "ubuntu";
    flathub = "com.valvesoftware.Steam";
    unfree = [ "steam" "steam-unwrapped" ];
    debNote = "Without the setup, Steam can't start its games: it needs the 32-bit libraries and controller rules a .deb can't add.";
  };

  mullvad-vpn = {
    name = "Mullvad VPN";
    package = "mullvad-vpn";
    summary = "Mullvad's VPN app. Gimbal turns on NixOS's Mullvad setting, which runs the background service the app connects through.";
    changes = [
      "Install the Mullvad VPN app"
      "Run its background service (mullvad-daemon)"
      "Use systemd-resolved for DNS, as Mullvad expects"
    ];
    links = [ ];
    packages = [ "mullvad-vpn" ];
    covers = [ "systemctl mullvad-daemon" "repository.mullvad.net" "mullvad.list" "mullvad-keyring" ];
    distro = "ubuntu";
    debNote = "Without the setup, Mullvad VPN can't connect: it needs its background service (mullvad-daemon), which the .deb doesn't run here.";
  };

  proton-vpn = {
    name = "Proton VPN";
    package = "proton-vpn";
    summary = "Proton's VPN app, from NixOS. It connects through NetworkManager, which Gimbal OS already has.";
    changes = [ "Install the Proton VPN app" ];
    links = [ ];
    packages = [ "protonvpn-stable-release" "protonvpn-beta-release" "proton-vpn-gnome-desktop" ];
    covers = [ "repo.protonvpn.com" "protonvpn-stable-release" "protonvpn.list" ];
    distro = "ubuntu";
    debNote = "Proton's .deb only adds its download source for Ubuntu; there's no app in it.";
  };

  teamviewer = {
    name = "TeamViewer";
    package = "teamviewer";
    summary = "Remote control and support. Gimbal turns on NixOS's TeamViewer setting, which runs the background service the app needs.";
    changes = [
      "Install TeamViewer"
      "Run its background service (teamviewerd)"
    ];
    links = [ ];
    packages = [ "teamviewer" ];
    covers = [ "systemctl teamviewerd" "linux.teamviewer.com" "teamviewer.list" ];
    distro = "ubuntu";
    unfree = [ "teamviewer" ];
    debNote = "Without the setup, TeamViewer doesn't open: it needs its background service (teamviewerd), which the .deb doesn't run here.";
  };

  ollama = {
    name = "Ollama";
    package = "ollama-vulkan";
    summary = "Runs AI models on this computer. Gimbal turns on NixOS's Ollama service, using your graphics card where it can.";
    changes = [
      "Install Ollama and run its background service"
      "Use your graphics card where it can (Vulkan), or the processor"
      "Listen on this computer only"
    ];
    links = [ "ollama.com/install.sh" ];
    packages = [ ];
    covers = [
      "useradd ollama"
      "usermod ollama"
      "ollama.service"
      "systemctl ollama"
      "/bin/ollama"
      "/lib/ollama"
    ];
    # Ollama's script also makes /bin, unpacks its download into / and
    # reloads systemd: lines that only say what they are in its own script.
    ownCovers = [ "install -d /bin" "tar -C /" "systemctl daemon-reload" ];
    distro = "ubuntu";
  };

  # HANDOFF-17. Maya's own setup (./maya.sh) runs after the rebuild, through
  # gimbal-maya, with the models folder the person chose; its clone and
  # build stay in the person's home folder. AMD graphics cards only for now.
  maya = {
    name = "Project Maya";
    summary = "Runs big AI models on your own AMD graphics cards, with a dashboard in your browser and an API on this computer. You choose the drive its models go on.";
    changes = [
      "Install the tools Maya builds itself with"
      "Let Maya keep its models in memory while it runs"
      "Ask where its models go, then run Maya's own setup in a terminal"
    ];
    links = [ "github.com/mw00/project-maya" ];
    packages = [ ];
    covers = [
      "github.com/mw00/project-maya"
      "maya.sh --setup"
      "setup.sh --setup"
      "99-maya-memlock"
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
      "tailscale set --operator"
    ];
    distro = "ubuntu";
  };

  lact = {
    name = "LACT";
    package = "lact";
    summary = "Graphics card control: clocks, power limits and fan curves. Gimbal turns on LACT's background service, which needs to run as root.";
    changes = [ "Install LACT" "Turn on its background service (lactd)" ];
    links = [ ];
    packages = [ "lact" ];
    covers = [ "systemctl lactd" "lactd.service" ];
    distro = "ubuntu";
    flathub = "io.github.ilya_zlobintsev.LACT";
  };

  r = {
    name = "R";
    summary = "R, set up so installing packages works as on any computer: install.packages() finds the compilers and the libraries packages need, and RStudio uses the same R.";
    changes = [
      "Install R and the compilers packages need"
      "Add the libraries a package needs when you install it, just for you"
      "Point RStudio at this R"
    ];
    links = [ "cloud.r-project.org/bin/linux" ];
    packages = [ "r-base" "r-base-core" "r-base-dev" "r-recommended" ];
    covers = [
      "cloud.r-project.org/bin/linux"
      "marutter_pubkey"
      "cran_ubuntu_key"
      "cran-ubuntu"
      "cran40"
      "r-project.list"
      "R CMD javareconf"
    ];
    distro = "ubuntu";
  };

  syncthing = {
    name = "Syncthing";
    package = "syncthing";
    summary = "Keeps folders in step between your devices. Gimbal runs Syncthing as you, with its page at http://127.0.0.1:8384, and opens its ports on home networks only.";
    changes = [
      "Run Syncthing as you, in the background"
      "Open its sync ports on home networks only"
    ];
    links = [ "apt.syncthing.net" ];
    packages = [ "syncthing" ];
    covers = [ "systemctl syncthing" "apt.syncthing.net" "syncthing.list" "syncthing-archive-keyring" ];
    distro = "ubuntu";
  };

  # AI8 (AI-D16/AI-D21): web search and a browser for the AI tools, on this
  # computer only. Neither opens a firewall port.
  searxng = {
    name = "SearXNG";
    package = "searxng";
    summary = "Private web search for your AI tools, running on this computer only.";
    changes = [
      "Run SearXNG as you, on this computer only"
      "Let your AI tools search the web without sending searches to a company"
    ];
    links = [ ];
    packages = [ "searxng" ];
    covers = [ ];
    distro = "ubuntu";
  };

  camofox = {
    name = "Camofox";
    summary = "A real browser your AI tools can open, read and click in, running on this computer only.";
    changes = [
      "Run Camofox as you, on this computer only"
      "Let your AI tools read pages and use a browser"
    ];
    links = [ "github.com/jo-inc/camofox-browser" ];
    packages = [ ];
    covers = [ ];
    distro = "ubuntu";
  };

  # AI8c (AI-D21): Firecrawl for reading pages, on computers with 32 GB of
  # memory or more (Gimbal Manager only offers it there). Runs in Docker.
  firecrawl = {
    name = "Firecrawl";
    summary = "Reads web pages into clean text for your AI tools, on this computer only. Needs 32 GB of memory.";
    changes = [
      "Set up Docker and add you to its group, which can act as an administrator (Firecrawl runs in Docker)"
      "Run Firecrawl in Docker as you, on this computer only"
      "Let your AI tools read pages with Camoufox, a browser built to look like a normal visitor"
    ];
    links = [ "github.com/firecrawl/firecrawl" ];
    packages = [ ];
    covers = [ ];
    distro = "ubuntu";
  };
}
