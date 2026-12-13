# The Mullvad VPN recipe (gimbal-manager-prompts/P5f-smarter-deb-imports.md,
# F3): NixOS's Mullvad setting, which runs the `mullvad-daemon` service the
# app needs (the vendor's .deb installs the app but nothing starts the
# service, so its window can't connect), with the app itself. NixOS's module
# also turns on systemd-resolved for DNS, as Mullvad expects.
{ config, lib, pkgs, ... }:
let
  users = config.gimbal.recipes.mullvad-vpn.users;
  # M41: Gimbal OS's nixpkgs or NixOS's rolling builds (apps.nix): the
  # daemon (`mullvad`) and the app (`mullvad-vpn`) from the same set.
  p = config.gimbal.recipePkgs.mullvad-vpn or pkgs;
in
{
  options.gimbal.recipes.mullvad-vpn.users = lib.mkOption {
    type = lib.types.listOf lib.types.str;
    default = [ ];
    description = "Users who set up Mullvad VPN with Gimbal Manager (apps.json).";
  };

  config = lib.mkIf (users != [ ]) {
    services.mullvad-vpn = {
      enable = true;
      package = p.mullvad;
      gui.enable = true;
      gui.package = p.mullvad-vpn;
    };
  };
}
