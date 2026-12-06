# The weekly update check (gimbal-manager-prompts/P5d-deb-updates.md, U6):
# `gimbal-manager --check-updates`, no window, for every user. The timer
# starts it hourly; the program itself goes ahead only when a week has passed
# and the moment is right: on AC power (also checked here), not on a metered
# connection, 2 GB free, and the night window (01:00-05:59) or a computer idle
# for 15 minutes. It checks imported .debs and AppImages, and downloads the
# apps whose link never names their version, keeping a download only when
# it's newer (anything else is deleted at once, not trashed). Gimbal Manager
# shows what it found. From P5e (S6) it's due once a week from Saturday 01:00.
#
# The weekly notification (P5e, S6): `gimbal-manager --notify-updates`,
# hourly, with no AC condition. From Saturday 06:00, once a week, when
# anything is waiting, it sends one notification that stays until it's
# dismissed (critical urgency, no expiry: standard hints only, nothing of
# Noctalia's own), then waits for the answer; "Open Library" opens Gimbal
# Manager there. So the service may stay active for days.
#
# The boot check (gimbal-manager-prompts/H1-go-back-and-history.md, H4):
# `gimbal-manager --check-boot` once per session. When the computer was
# started on an older system from the boot menu, one notification a boot
# says so; "Open History" opens Settings → History, where Keep this system
# makes it the default. It does nothing otherwise.
{ gimbalManager }:
{ config, lib, pkgs, ... }:
let
  # User units get NixOS's minimal PATH (coreutils, grep, sed, systemd), so
  # what the runs call is listed (found in the build VM, P5e): git asks for
  # Gimbal OS's newest commit, gzip reads apt indexes, dpkg-deb reads a
  # downloaded .deb, flatpak lists Flatpak updates.
  runPath = [ pkgs.git pkgs.gzip pkgs.dpkg config.services.flatpak.package ];
in
{
  config = lib.mkIf (!config.gimbal.live) {
    systemd.user.services.gimbal-update-check = {
      description = "Gimbal weekly update check for imported apps";
      path = runPath;
      unitConfig.ConditionACPower = true;
      serviceConfig = {
        Type = "oneshot";
        ExecStart = "${gimbalManager}/bin/gimbal-manager --check-updates";
        Nice = 19;
        CPUSchedulingPolicy = "idle";
        IOSchedulingClass = "idle";
      };
    };
    systemd.user.services.gimbal-update-notify = {
      description = "Gimbal weekly update notification";
      path = runPath;
      serviceConfig = {
        Type = "oneshot";
        ExecStart = "${gimbalManager}/bin/gimbal-manager --notify-updates";
        # It waits until the notification is answered or dismissed.
        TimeoutStartSec = "infinity";
      };
    };
    systemd.user.services.gimbal-check-boot = {
      description = "Gimbal: say when an older system was started from the boot menu";
      partOf = [ "graphical-session.target" ];
      after = [ "graphical-session.target" ];
      wantedBy = [ "graphical-session.target" ];
      # The notification server may come up after the session target.
      unitConfig = {
        StartLimitIntervalSec = 600;
        StartLimitBurst = 10;
      };
      serviceConfig = {
        Type = "exec";
        ExecStart = "${gimbalManager}/bin/gimbal-manager --check-boot";
        Restart = "on-failure";
        RestartSec = 20;
      };
    };
    systemd.user.timers.gimbal-update-notify = {
      description = "Start the Gimbal update notification hourly (it sends one a week)";
      wantedBy = [ "timers.target" ];
      timerConfig = {
        OnCalendar = "hourly";
        RandomizedDelaySec = "2min";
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
