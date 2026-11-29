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

    # Bazaar needs a Flatpak remote; a fresh install has none. Add Flathub on
    # the first boot that has network and retry on every later boot. The
    # oneshot always exits 0, so an offline first boot neither leaves a
    # failed unit nor holds up the boot.
    systemd.services.gimbal-flathub = {
      description = "Add the Flathub Flatpak remote";
      wantedBy = [ "multi-user.target" ];
      wants = [ "network-online.target" ];
      after = [ "network-online.target" ];
      serviceConfig = { Type = "oneshot"; };
      script = ''
        url=https://dl.flathub.org/repo/flathub.flatpakrepo
        for attempt in 1 2 3 4 5; do
          if ${pkgs.flatpak}/bin/flatpak remote-add --if-not-exists --system flathub "$url"; then
            echo "Flathub remote is configured."
            exit 0
          fi
          echo "Could not reach Flathub (attempt $attempt); will retry." >&2
          ${pkgs.coreutils}/bin/sleep 5
        done
        echo "Flathub is not configured yet; it will be retried on the next boot." >&2
        exit 0
      '';
    };

    services.tailscale.enable = true;
    services.udev.packages = lib.optional (razeSource != null) raze;
    environment.systemPackages = with pkgs; [
      bazaar
      chatgpt
      (callPackage ./packages/gimbal-files.nix { })
      (callPackage ./packages/artcraft-launcher.nix { })
      (callPackage ./packages/claude-desktop.nix { })
      (callPackage ./packages/zen.nix { })
    ] ++ lib.optional (razeSource != null) raze;
  };
}
