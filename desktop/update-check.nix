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
#
# The update icon (gimbal-manager-prompts/M38-update-indicator.md, U5):
# `gimbal-manager --update-indicator`, for the whole session. An icon in the
# bar's tray (the standard StatusNotifierItem protocol, so any tray shows it)
# for as long as anything is waiting, gone once it's installed; it asks for
# the newest Gimbal OS hourly. With no tray running it waits for one. The
# Library's switch writes ~/.config/gimbal-manager/update-icon-off and stops
# it; while that file is there it doesn't start. Only with a Gimbal Manager
# that has the flag (0.71.0 on): an older one would open its window instead.
#
# Entries apps write for themselves (gimbal-manager-prompts/M54-apps-with-
# their-own-updater.md, Part D): `gimbal-room fix-entries`. An imported app
# that turns on its own "Open at login" writes a login entry that names the
# file it runs as. That file is one version's, so after an update the old
# version started at login, outside its room and without the options Gimbal
# gives it. The entry gets the app's command instead, which is always the
# installed version. Run at login and whenever one of the two folders
# changes; it writes only what needs changing, so it doesn't set itself off.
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
    systemd.user.services.gimbal-update-indicator =
      lib.mkIf (lib.versionAtLeast gimbalManager.version "0.71.0") {
        description = "Gimbal: an update icon in the bar while updates wait";
        path = runPath;
        partOf = [ "graphical-session.target" ];
        after = [ "graphical-session.target" ];
        wantedBy = [ "graphical-session.target" ];
        unitConfig = {
          ConditionPathExists = "!%h/.config/gimbal-manager/update-icon-off";
          StartLimitIntervalSec = 600;
          StartLimitBurst = 10;
        };
        serviceConfig = {
          Type = "exec";
          ExecStart = "${gimbalManager}/bin/gimbal-manager --update-indicator";
          Restart = "on-failure";
          RestartSec = 20;
          Nice = 10;
        };
      };
    systemd.user.services.gimbal-app-entries =
      lib.mkIf (lib.versionAtLeast gimbalManager.version "0.76.0") {
        description = "Gimbal: login entries start the installed version of an app";
        wantedBy = [ "default.target" ];
        # An app that rewrites its entry again and again is left alone after
        # a while, not fought over.
        unitConfig = {
          StartLimitIntervalSec = 60;
          StartLimitBurst = 20;
        };
        serviceConfig = {
          Type = "oneshot";
          ExecStart = "${gimbalManager}/bin/gimbal-room fix-entries";
          Nice = 10;
        };
      };
    systemd.user.paths.gimbal-app-entries =
      lib.mkIf (lib.versionAtLeast gimbalManager.version "0.76.0") {
        description = "Gimbal: watch for login entries apps write";
        wantedBy = [ "default.target" ];
        pathConfig.PathChanged = [
          "%h/.config/autostart"
          "%h/.local/share/applications"
        ];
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
