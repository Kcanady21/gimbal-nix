# The weekly update check (gimbal-manager-prompts/P5d-deb-updates.md, U6):
# `gimbal-manager --check-updates`, no window, for every user. The timer
# starts it hourly; the program itself goes ahead only when a week has passed
# and the moment is right: on AC power (also checked here), not on a metered
# connection, 2 GB free, and the night window (01:00-05:59) or a computer idle
# for 15 minutes. It checks imported .debs and AppImages, and downloads the
# apps whose link never names their version, keeping a download only when
# it's newer (anything else is deleted at once, not trashed). Gimbal Manager
# shows what it found.
{ gimbalManager }:
{ config, lib, ... }:
{
  config = lib.mkIf (!config.gimbal.live) {
    systemd.user.services.gimbal-update-check = {
      description = "Gimbal weekly update check for imported apps";
      unitConfig.ConditionACPower = true;
      serviceConfig = {
        Type = "oneshot";
        ExecStart = "${gimbalManager}/bin/gimbal-manager --check-updates";
        Nice = 19;
        CPUSchedulingPolicy = "idle";
        IOSchedulingClass = "idle";
      };
    };
    systemd.user.timers.gimbal-update-check = {
      description = "Start the Gimbal update check hourly (it runs weekly)";
      wantedBy = [ "timers.target" ];
      timerConfig = {
        OnCalendar = "hourly";
        RandomizedDelaySec = "10min";
      };
    };
  };
}
