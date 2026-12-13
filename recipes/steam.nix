# The Steam recipe: NixOS's own Steam setting, which a plain `steam` package
# can't give: the 32-bit graphics and libraries games need, the device
# rules for controllers (Steam Controller, DualSense and others), and the
# firewall openings for Remote Play and transfers between computers on the
# same network. Steam isn't open source; recipes/index.nix lists the names
# apps.nix allows for it.
{ config, lib, pkgs, ... }:
let
  users = config.gimbal.recipes.steam.users;
  # M41: Gimbal OS's nixpkgs or NixOS's rolling builds (apps.nix).
  p = config.gimbal.recipePkgs.steam or pkgs;
in
{
  options.gimbal.recipes.steam.users = lib.mkOption {
    type = lib.types.listOf lib.types.str;
    default = [ ];
    description = "Users who set up Steam with Gimbal Manager (apps.json).";
  };

  config = lib.mkIf (users != [ ]) {
    programs.steam = {
      enable = true;
      package = p.steam;
      remotePlay.openFirewall = true;
      localNetworkGameTransfers.openFirewall = true;
    };
  };
}
