{ config, lib, ... }:
{
  options.gimbal.user = lib.mkOption {
    type = lib.types.str;
    default = "kyle";
    description = "Name of the local Gimbal desktop user.";
  };

  config.home-manager = {
    useGlobalPkgs = true;
    useUserPackages = true;
    backupFileExtension = "gimbal-pre-home-manager";
    users.${config.gimbal.user}.home.stateVersion = "26.11";
  };
}
