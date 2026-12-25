# HANDOFF-21 T5: the core desktop packages the weekly report watches. For
# each, checks/os-weekly/behind.py compares the version on NixOS 26.11
# (`nixpkgs`), on unstable (`nixpkgs-unstable`) and what Gimbal OS uses
# with its developer's newest release, and reads that release's notes for
# "security" or a CVE. The list comes from the Dec 12, 2026 check
# (gimbal-nix-prompts/stable-lag-check-dec12.md). A report only: moving a
# package to unstable is Kyle's decision, one by one (D19).
#
# Each entry:
#   attr      the package's attribute in nixpkgs;
#   group     the report's section (what the package touches);
#   repology  its project on repology.org (the newest release upstream);
#   notes     where its developer keeps release notes, newest first:
#               { github = "owner/repo"; }   GitHub releases
#               { gitlab = "host/group/project"; }   GitLab releases
#               { url = "https://…"; }   a changelog page; {version}
#                 in it becomes the newest release (GNOME's NEWS at its tag:
#                 the stable point releases aren't in main's NEWS)
#             A project can list several (Tailscale's GitHub releases only
#             say "see the changelog"; its fixes are on its own pages).
#   rolling   the HANDOFF-21 group whose copy of unstable Gimbal takes it
#             from (it "follows unstable"), if any;
#   flag      optional: { below; after; text; }: from the date `after`, the
#             report raises `text` for Kyle while 26.11 is below `below`.
[
  # ---- Login and passwords
  { attr = "noctalia"; group = "login"; repology = "noctalia"; rolling = "noctalia";
    notes = [ { github = "noctalia-dev/noctalia"; } ]; }
  { attr = "noctalia-greeter"; group = "login"; repology = "noctalia-greeter"; rolling = "noctalia";
    notes = [ { github = "noctalia-dev/noctalia-greeter"; } ]; }
  { attr = "greetd"; group = "login"; repology = "greetd";
    notes = [ { url = "https://git.sr.ht/~kennylevinsen/greetd/refs"; } ]; }
  { attr = "linux-pam"; group = "login"; repology = "pam";
    notes = [ { github = "linux-pam/linux-pam"; } ]; }
  { attr = "polkit"; group = "login"; repology = "polkit";
    notes = [ { github = "polkit-org/polkit"; } ]; }
  { attr = "gnome-keyring"; group = "login"; repology = "gnome-keyring";
    notes = [ { url = "https://gitlab.gnome.org/GNOME/gnome-keyring/-/raw/{version}/NEWS"; } ]; }
  { attr = "gcr_4"; group = "login"; repology = "gcr";
    notes = [ { url = "https://gitlab.gnome.org/GNOME/gcr/-/raw/{version}/NEWS"; } ]; }
  { attr = "libsecret"; group = "login"; repology = "libsecret";
    notes = [ { url = "https://gitlab.gnome.org/GNOME/libsecret/-/raw/{version}/NEWS"; } ]; }
  { attr = "sudo"; group = "login"; repology = "sudo";
    notes = [ { url = "https://www.sudo.ws/releases/changelog/"; } { url = "https://www.sudo.ws/security/advisories/"; } ]; }
  { attr = "openssh"; group = "login"; repology = "openssh";
    notes = [ { url = "https://www.openssh.com/releasenotes.html"; } ]; }
  { attr = "systemd"; group = "login"; repology = "systemd";
    notes = [ { github = "systemd/systemd"; } ]; }
  { attr = "fprintd"; group = "login"; repology = "fprintd";
    notes = [ { gitlab = "gitlab.freedesktop.org/libfprint/fprintd"; } ]; }
  { attr = "accountsservice"; group = "login"; repology = "accountsservice";
    notes = [ { gitlab = "gitlab.freedesktop.org/accountsservice/accountsservice"; } ]; }

  # ---- Screen and clipboard
  { attr = "mesa"; group = "screen"; repology = "mesa"; rolling = "mesa";
    notes = [ { url = "https://docs.mesa3d.org/relnotes/{version}.html"; } ]; }
  { attr = "xdg-desktop-portal"; group = "screen"; repology = "xdg-desktop-portal";
    notes = [ { github = "flatpak/xdg-desktop-portal"; } ]; }
  { attr = "xdg-desktop-portal-gtk"; group = "screen"; repology = "xdg-desktop-portal-gtk";
    notes = [ { github = "flatpak/xdg-desktop-portal-gtk"; } ]; }
  { attr = "xdg-desktop-portal-wlr"; group = "screen"; repology = "xdg-desktop-portal-wlr";
    notes = [ { github = "emersion/xdg-desktop-portal-wlr"; } ]; }
  { attr = "pipewire"; group = "screen"; repology = "pipewire";
    notes = [ { gitlab = "gitlab.freedesktop.org/pipewire/pipewire"; } ]; }
  { attr = "wireplumber"; group = "screen"; repology = "wireplumber";
    notes = [ { gitlab = "gitlab.freedesktop.org/pipewire/wireplumber"; } ];
    # 0.5.20 fixes "sandboxed screencast clients being given access to all
    # objects" (a Flatpak sharing the screen could reach every PipeWire
    # object). WirePlumber is tied to PipeWire's version: never move it alone.
    flag = { below = "0.5.20"; after = "2026-12-26";
      text = "26.11 still hasn't taken WirePlumber's screen-sharing sandbox fix (0.5.20). Kyle decides: take PipeWire and WirePlumber from unstable together, or a backport."; }; }
  { attr = "xwayland"; group = "screen"; repology = "xwayland";
    notes = [ { url = "https://lists.x.org/archives/xorg-announce/"; } ]; }
  { attr = "wl-clipboard"; group = "screen"; repology = "wl-clipboard";
    notes = [ { github = "bugaevc/wl-clipboard"; } ]; }
  { attr = "sunshine"; group = "screen"; repology = "sunshine";
    notes = [ { github = "LizardByte/Sunshine"; } ]; }

  # ---- Network and devices
  { attr = "networkmanager"; group = "network"; repology = "networkmanager";
    notes = [ { gitlab = "gitlab.freedesktop.org/NetworkManager/NetworkManager"; } ]; }
  { attr = "networkmanager-libreswan"; group = "network"; repology = "networkmanager-libreswan";
    notes = [ { url = "https://gitlab.gnome.org/GNOME/NetworkManager-libreswan/-/raw/main/NEWS"; } ]; }
  { attr = "networkmanager-openconnect"; group = "network"; repology = "networkmanager-openconnect";
    notes = [ { url = "https://gitlab.gnome.org/GNOME/NetworkManager-openconnect/-/raw/main/NEWS"; } ]; }
  { attr = "networkmanager-openvpn"; group = "network"; repology = "networkmanager-openvpn";
    notes = [ { url = "https://gitlab.gnome.org/GNOME/NetworkManager-openvpn/-/raw/main/NEWS"; } ]; }
  { attr = "libreswan"; group = "network"; repology = "libreswan";
    notes = [ { github = "libreswan/libreswan"; } ]; }
  { attr = "openconnect"; group = "network"; repology = "openconnect";
    notes = [ { url = "https://www.infradead.org/openconnect/changelog.html"; } ]; }
  { attr = "wpa_supplicant"; group = "network"; repology = "wpa-supplicant";
    notes = [ { url = "https://git.w1.fi/cgit/hostap/plain/wpa_supplicant/ChangeLog"; } ]; }
  { attr = "bluez"; group = "network"; repology = "bluez";
    notes = [ { url = "https://git.kernel.org/pub/scm/bluetooth/bluez.git/plain/ChangeLog"; } ]; }
  { attr = "tailscale"; group = "network"; repology = "tailscale"; rolling = "tailscale";
    notes = [ { url = "https://tailscale.com/changelog"; } { url = "https://tailscale.com/security-bulletins"; } ]; }
  { attr = "udisks"; group = "network"; repology = "udisks";
    notes = [ { github = "storaged-project/udisks"; } ]; }
  { attr = "fwupd"; group = "network"; repology = "fwupd";
    notes = [ { github = "fwupd/fwupd"; } ]; }
  { attr = "cups"; group = "network"; repology = "cups";
    notes = [ { github = "OpenPrinting/cups"; } ]; }
  { attr = "avahi"; group = "network"; repology = "avahi";
    notes = [ { github = "avahi/avahi"; } ]; }
  { attr = "firewalld"; group = "network"; repology = "firewalld";
    notes = [ { github = "firewalld/firewalld"; } ]; }

  # ---- Apps and web content
  { attr = "webkitgtk_6_0"; group = "apps"; repology = "webkitgtk";
    notes = [ { url = "https://webkitgtk.org/security.html"; } ]; }
  { attr = "gtk4"; group = "apps"; repology = "gtk";
    notes = [ { url = "https://gitlab.gnome.org/GNOME/gtk/-/raw/{version}/NEWS"; } ]; }
  { attr = "flatpak"; group = "apps"; repology = "flatpak";
    notes = [ { github = "flatpak/flatpak"; } ]; }
  { attr = "ghostty"; group = "apps"; repology = "ghostty";
    notes = [ { github = "ghostty-org/ghostty"; } ]; }
  { attr = "keyd"; group = "apps"; repology = "keyd";
    notes = [ { github = "rvaiya/keyd"; } ]; }

  # ---- Containers (HANDOFF-21 T7: Docker follows unstable; what it
  # brings is reported too)
  { attr = "docker"; group = "containers"; repology = "moby"; rolling = "docker";
    notes = [ { github = "moby/moby"; } ]; }
  { attr = "containerd"; group = "containers"; repology = "containerd";
    notes = [ { github = "containerd/containerd"; } ]; }
  { attr = "runc"; group = "containers"; repology = "runc";
    notes = [ { github = "opencontainers/runc"; } ]; }
  { attr = "docker-compose"; group = "containers"; repology = "docker-compose";
    notes = [ { github = "docker/compose"; } ]; }
]
