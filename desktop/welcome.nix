# The welcome (gimbal-manager-prompts/M29-welcome.md): Gimbal Manager's
# welcome opens at every login while its own "Show at every login" switch is
# on (`gimbal-manager --welcome-at-login` reads ~/.config/gimbal/welcome.json
# and quits at once when it's off). Never on the installer USB.
#
# KillMode=process: apps the welcome starts (Gimbal Files from the tour,
# Gimbal Manager's own window) aren't killed when the welcome closes
# (handoff 13: a notifier service's exit killed the terminal it started).
#
# Also Gimbal OS's changelog, for Settings → About's What's new and the
# welcome (WL7): it matches the running system, not GitHub.
{ gimbalManager }:
{ config, lib, pkgs, ... }:
let
  start = pkgs.writeShellScript "gimbal-welcome" ''
    # Wait for Noctalia, so the window lands on a finished desktop.
    for _ in $(seq 1 30); do
      noctalia msg config-get bar >/dev/null 2>&1 && break
      sleep 1
    done
    exec ${gimbalManager}/bin/gimbal-manager --welcome-at-login
  '';
in
{
  environment.etc."gimbal/CHANGELOG.md".source = ../CHANGELOG.md;

  systemd.user.services.gimbal-welcome = lib.mkIf (!config.gimbal.live) {
    description = "Gimbal OS's welcome";
    partOf = [ "graphical-session.target" ];
    after = [ "graphical-session.target" ];
    wantedBy = [ "graphical-session.target" ];
    path = [ "/run/current-system/sw" ];
    serviceConfig = {
      Type = "simple";
      ExecStart = start;
      KillMode = "process";
      Restart = "no";
    };
  };
}
