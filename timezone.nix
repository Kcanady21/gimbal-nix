# Handoff 11: the time zone the installer chose.
#
# Desktops use it as time.timeZone. Laptops run automatic-timezoned, which
# sets time.timeZone = null and needs /etc/localtime writable
# (nixos/modules/services/system/automatic-timezoned.nix), so there it only
# seeds /etc/localtime when the link is missing (laptop.nix, L6).
#
# The default is the zone every install had before handoff 11, so existing
# installs, whose configuration.nix doesn't set it, keep what they have.
{ config, lib, ... }:
{
  options.gimbal.timeZone = lib.mkOption {
    type = lib.types.str;
    default = "America/New_York";
    example = "Europe/London";
    description = "The tz database zone chosen at install time.";
  };

  config.time.timeZone = lib.mkDefault config.gimbal.timeZone;
}
