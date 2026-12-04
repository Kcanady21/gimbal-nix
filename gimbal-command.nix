# The `gimbal` command on installed systems: `gimbal update`, `gimbal apply`,
# `gimbal status` (gimbal-command.sh). Not on the installer USB, which has no
# /etc/nixos to update.
{ config, lib, pkgs, ... }:
let
  gimbal = pkgs.writeShellApplication {
    name = "gimbal";
    # git: `status` asks GitHub for the newest commit. nix and nixos-rebuild
    # come from the system PATH, so they always match the running system.
    # gimbal-snapshots: `gimbal snapshots` and the snapshot line of `status`.
    runtimeInputs = [ pkgs.jq pkgs.git pkgs.coreutils (pkgs.callPackage ./snapshots { }) ];
    text = builtins.readFile ./gimbal-command.sh;
  };
in
{
  config = lib.mkIf (!config.gimbal.live) {
    environment.systemPackages = [ gimbal ];
  };
}
