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
