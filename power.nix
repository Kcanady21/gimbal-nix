# What the lid, the power button and a long sleep do (Gimbal Manager's
# Settings → Power, M9). gimbald writes power.json beside configuration.nix,
# and mkInstalledSystem passes its path as `powerFile`. Its values win over
# the defaults below (mkOverride 90), as keyboard.json's do (keyboard.nix).
#
# The defaults are Handoff 07 L5's: on a laptop the lid sleeps, then
# hibernates 90 minutes into the sleep, on battery and plugged in; docked it
# does nothing (laptop.nix). The power button powers off (logind's default).
#
# "menu" for the power button: logind ignores the key and Mango opens
# Noctalia's power menu (desktop/mango.nix adds the binding only then: logind
# doesn't grab the key, so a binding that is always there would also open
# the menu while the system goes to sleep or powers off).
{ config, lib, powerFile ? null, ... }:
let
  cfg = config.gimbal.power;
  chosen =
    if powerFile != null && builtins.pathExists powerFile
    then builtins.fromJSON (builtins.readFile powerFile)
    else null;
  lidActions = [ "suspend-then-hibernate" "suspend" "hibernate" "lock" "ignore" ];
in
{
  options.gimbal.power = {
    lid = lib.mkOption {
      type = lib.types.enum lidActions;
      default = "suspend-then-hibernate";
      description = "What closing the lid does on battery (logind's HandleLidSwitch).";
    };
    lidPluggedIn = lib.mkOption {
      type = lib.types.enum lidActions;
      default = "suspend-then-hibernate";
      description = "What closing the lid does when plugged in (HandleLidSwitchExternalPower).";
    };
    powerKey = lib.mkOption {
      type = lib.types.enum [ "poweroff" "suspend" "hibernate" "menu" "ignore" ];
      default = "poweroff";
      description = "What the power button does; \"menu\" opens Noctalia's power menu.";
    };
    hibernateDelayMinutes = lib.mkOption {
      type = lib.types.ints.between 1 1440;
      default = 90;
      description = "How long a lid sleep lasts before the laptop hibernates.";
    };
  };

  config = {
    gimbal.power = lib.mkIf (chosen != null) {
      lid = lib.mkOverride 90 chosen.lid;
      lidPluggedIn = lib.mkOverride 90 chosen."lid-plugged-in";
      powerKey = lib.mkOverride 90 chosen."power-key";
      hibernateDelayMinutes = lib.mkOverride 90 chosen."hibernate-delay-minutes";
    };

    services.logind.settings.Login.HandlePowerKey =
      if cfg.powerKey == "menu" then "ignore" else cfg.powerKey;

    # A switch reloads logind only when its unit changes, and logind.conf
    # isn't part of the unit: without this, a change made here waited for
    # the next restart (seen in the build VM, M9). logind reloads its config
    # on SIGHUP (Type=notify-reload), with sessions kept. nixpkgs sets
    # reloadIfChanged on logind, so a restart trigger reloads it (and a
    # reload trigger beside reloadIfChanged warns at every rebuild, M11).
    systemd.services.systemd-logind.restartTriggers = [
      config.environment.etc."systemd/logind.conf".source
    ];
  };
}
