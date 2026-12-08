{ config, lib, pkgs, ... }:
let
  razeSource = config.gimbal.razeSource;
  raze = pkgs.callPackage ./packages/raze-remap.nix { src = razeSource; };
in
{
  options.gimbal.razeSource = lib.mkOption {
    type = lib.types.nullOr lib.types.path;
    default = null;
    description = "A local source tree for the private Raze Remap application.";
  };

  config = {
    services.flatpak.enable = true;

    # Start in the background so neither network readiness nor Flatpak
    # downloads can delay the boot targets.
    systemd.services.gimbal-flathub = {
      description = "Set up the Flathub remote and app catalog";
      wantedBy = [ "multi-user.target" ];
      serviceConfig.Type = "simple";
      script = ''
        flatpak=${pkgs.flatpak}/bin/flatpak

        retry() {
          for attempt in 1 2 3 4 5; do
            if "$@"; then
              return 0
            fi
            if [ "$attempt" -lt 5 ]; then
              ${pkgs.coreutils}/bin/sleep 5
            fi
          done
          return 1
        }

        if ! "$flatpak" remotes --system --columns=name | ${pkgs.gnugrep}/bin/grep -Fxq flathub; then
          url=https://dl.flathub.org/repo/flathub.flatpakrepo
          if ! retry "$flatpak" remote-add --if-not-exists --system flathub "$url"; then
            echo "Flathub is not configured yet; it will be retried on the next boot." >&2
            exit 0
          fi
          if ! retry "$flatpak" update --appstream --system --noninteractive; then
            echo "Flathub is configured, but its app catalog could not be downloaded." >&2
            exit 0
          fi
          echo "Flathub remote and app catalog are ready."
        fi

        # Flatpak GTK 3 apps follow Noctalia's colours (Gimbal Manager M25,
        # TH3): the adw-gtk3 theme in both its light and dark forms, since
        # Noctalia switches between them and Flatpak only pulls in the one
        # matching the theme at the time an app is installed.
        arch=$("$flatpak" --default-arch)
        for theme in org.gtk.Gtk3theme.adw-gtk3 org.gtk.Gtk3theme.adw-gtk3-dark; do
          ref="runtime/$theme/$arch/3.22"
          if "$flatpak" info --system "$ref" >/dev/null 2>&1; then
            continue
          fi
          if retry "$flatpak" install --system --noninteractive -y flathub "$ref"; then
            echo "Installed $theme for Flatpak apps."
          else
            echo "$theme could not be installed; it will be retried on the next boot." >&2
          fi
        done
      '';
    };

    # Flatpak apps read Noctalia's GTK colours (Gimbal Manager M25, TH5):
    # after each switch, and so at every boot, the person's global Flatpak
    # override gets (or loses) its two read-only entries as Settings →
    # Appearance says. A failure only leaves Flatpak apps in Adwaita's look.
    home-manager.sharedModules = [ ({ lib, ... }: {
      home.activation.gimbalFlatpakTheme = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
        run ${config.services.gimbald.package}/bin/gimbal-manager --apply-theming || true
      '';
    }) ];

    services.udev.packages = lib.optional (razeSource != null) raze;
    # Kyle, 2026-12-02: ChatGPT, Claude Desktop, the ArtCraft launcher and
    # Tailscale are no longer installed by default; the installed system stays
    # minimal, and they come back later as optional apps in Gimbal Manager.
    # packages/claude-desktop.nix and packages/artcraft-launcher.nix stay for
    # that.
    # Bazaar left the default install on Dec 4, 2026 (Kyle, architecture
    # D15): Gimbal Manager searches, installs, updates and removes Flatpaks
    # itself. It can still be installed; it can't put anything out of step,
    # since Flatpak keeps the only record.
    environment.systemPackages = lib.optional (razeSource != null) raze;
  };
}
