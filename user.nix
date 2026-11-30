{ config, lib, ... }:
{
  # No default: a public distro must not assume a user name. The installer
  # writes it for installed systems, and the test VM sets it in
  # configuration.nix.
  options.gimbal.user = lib.mkOption {
    type = lib.types.str;
    description = "Name of the local Gimbal desktop user.";
  };

  config.home-manager = {
    useGlobalPkgs = true;
    useUserPackages = true;
    backupFileExtension = "gimbal-pre-home-manager";
    users.${config.gimbal.user}.home.stateVersion = "26.11";
  };
}
