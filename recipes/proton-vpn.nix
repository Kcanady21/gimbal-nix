# The Proton VPN recipe (gimbal-manager-prompts/P5f-smarter-deb-imports.md,
# F3): Proton's app from nixpkgs (`proton-vpn`). Proton's own .deb only adds
# its apt source, which Gimbal OS doesn't use. The app connects through
# NetworkManager's WireGuard support, which Gimbal OS has.
#
# Nothing else is needed: the firewall's reverse-path check in Gimbal's
# nixpkgs (8ce6465) defaults to "loose", which lets a NetworkManager
# WireGuard tunnel that routes everything through (checked in the build VM,
# Dec 5, against a local test peer; gimbal-nix-prompts/p5f-logs/).
{ config, lib, pkgs, ... }:
let
  users = config.gimbal.recipes.proton-vpn.users;
in
{
  options.gimbal.recipes.proton-vpn.users = lib.mkOption {
    type = lib.types.listOf lib.types.str;
    default = [ ];
    description = "Users who set up Proton VPN with Gimbal Manager (apps.json).";
  };

  config = lib.mkIf (users != [ ]) {
    environment.systemPackages = [ pkgs.proton-vpn ];
  };
}
