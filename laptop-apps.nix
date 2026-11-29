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
    nixpkgs.config.allowUnfreePredicate = pkg:
      builtins.elem (lib.getName pkg) [ "chatgpt" "chatgpt-primary-runtime" ];

    services.flatpak.enable = true;

    # Start in the background so neither network readiness nor Flatpak
    # downloads can delay the boot targets.
    systemd.services.gimbal-flathub = {
      description = "Set up the Flathub remote and app catalog";
      wantedBy = [ "multi-user.target" ];
      serviceConfig.Type = "simple";
      script = ''
        flatpak=${pkgs.flatpak}/bin/flatpak
        if "$flatpak" remotes --system --columns=name | ${pkgs.gnugrep}/bin/grep -Fxq flathub; then
          exit 0
        fi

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
      '';
    };

    services.tailscale.enable = true;
    services.udev.packages = lib.optional (razeSource != null) raze;
    environment.systemPackages = with pkgs; [
      bazaar
      chatgpt
      (callPackage ./packages/artcraft-launcher.nix { })
      (callPackage ./packages/claude-desktop.nix { })
      (callPackage ./packages/zen.nix { })
    ] ++ lib.optional (razeSource != null) raze;
  };
}
