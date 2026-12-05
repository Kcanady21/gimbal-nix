# The `gimbal` command on installed systems: `gimbal update`, `gimbal apply`,
# `gimbal status` (gimbal-command.sh). Not on the installer USB, which has no
# /etc/nixos to update.
{ config, lib, pkgs, ... }:
let
  # Gimbal Manager's package (gimbald's module option), for gimbal-client.
  gimbalManager = config.services.gimbald.package;
  gimbal = pkgs.writeShellApplication {
    name = "gimbal";
    # git: `status` asks GitHub for the newest commit. gimbal-client (from
    # Gimbal Manager) asks gimbald for `update` and `apply` (P5e).
    # gimbal-snapshots: `gimbal snapshots` and the snapshot line of `status`.
    runtimeInputs = [ pkgs.jq pkgs.git pkgs.coreutils gimbalManager (pkgs.callPackage ./snapshots { }) ];
    text = builtins.readFile ./gimbal-command.sh;
  };
in
{
  config = lib.mkIf (!config.gimbal.live) {
    environment.systemPackages = [ gimbal ];
    # The nightly prepare (P5e, S5): builds the next Gimbal OS ahead of time
    # through gimbald, without switching. gimbald decides whether now is a
    # good moment (on AC, not metered, 10 GB free) and steps aside for any
    # change the user starts.
    systemd.services.gimbal-prepare = {
      description = "Prepare the next Gimbal OS update";
      unitConfig.ConditionACPower = true;
      after = [ "network-online.target" ];
      wants = [ "network-online.target" ];
      serviceConfig = {
        Type = "oneshot";
        ExecStart = "${gimbalManager}/bin/gimbal-client prepare";
        # A run that ends "Not now" or "Stopped" isn't a failure of the unit.
        SuccessExitStatus = "1";
      };
    };
    systemd.timers.gimbal-prepare = {
      wantedBy = [ "timers.target" ];
      timerConfig = {
        OnCalendar = "*-*-* 02:00:00";
        Persistent = true;
        RandomizedDelaySec = "20min";
      };
    };
  };
}
