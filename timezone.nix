# Handoff 11: the time zone the installer chose; M12: changed at runtime.
#
# Every profile leaves time.timeZone unset, so /etc/localtime is timedated's
# to change: Gimbal Manager's Settings → Time & language (as the user, with
# an administrator's password) and, where it's on, automatic-timezoned
# (laptops by default, laptop.nix L6; anyone through computer.json,
# computer.nix). gimbal.timeZone only seeds the link when it's missing (a
# new install, or the first switch from the old NixOS-managed link), so a
# zone picked at runtime survives rebuilds (seen on the laptop since Dec 3
# and in the build VM, M12 step 0).
#
# The default is the zone every install had before handoff 11, so existing
# installs, whose configuration.nix doesn't set it, keep what they have.
{ config, lib, ... }:
{
  options.gimbal.timeZone = lib.mkOption {
    type = lib.types.str;
    default = "America/New_York";
    example = "Europe/London";
    description = "The tz database zone chosen at install time; it seeds /etc/localtime.";
  };

  config = {
    time.timeZone = lib.mkDefault null;

    # NixOS removes the previous generation's managed link during etc setup.
    # Seed it again after that step and keep any zone set at runtime.
    system.activationScripts.gimbal-localtime = {
      deps = [ "etc" ];
      text = ''
        if [ ! -e /etc/localtime ] && [ ! -L /etc/localtime ]; then
          ln -s /etc/zoneinfo/${config.gimbal.timeZone} /etc/localtime
        fi
      '';
    };
  };
}
