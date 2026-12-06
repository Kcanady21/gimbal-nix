# Hold a key for accents (gimbal-manager-prompts/M7-hold-for-accents.md):
# Gimbal Manager's gimbal-accents, a small input method, runs with the
# graphical session. Mango gives it the keyboard only while a text field has
# focus. Switched off in Settings → Keyboard, it ends by itself; switched on,
# Gimbal Manager starts it again.
{ config, ... }:
{
  systemd.user.services.gimbal-accents = {
    description = "Gimbal: hold a key for accents";
    wantedBy = [ "graphical-session.target" ];
    partOf = [ "graphical-session.target" ];
    after = [ "graphical-session.target" ];
    # mmsg: the focused app, for terminals and the per-app list.
    path = [ config.programs.mango.package ];
    serviceConfig = {
      ExecStart = "${config.services.gimbald.package}/bin/gimbal-accents";
      Restart = "on-failure";
      RestartSec = 2;
    };
  };
}
