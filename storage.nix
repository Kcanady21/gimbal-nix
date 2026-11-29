{ config, lib, pkgs, ... }:
let
  user = config.users.users.${config.gimbal.user};
  snapshots = config.gimbal.snapshots.enable;
  qgroup = "1/0";
in
{
  options.gimbal.snapshots.enable =
    lib.mkEnableOption "automatic Btrfs snapshots of /home";

  config = {
    nix.gc = {
      automatic = true;
      dates = "weekly";
      options = "--delete-older-than 14d";
    };
    nix.settings.auto-optimise-store = true;

    services.snapper = lib.mkIf snapshots {
      snapshotRootOnBoot = false;
      snapshotInterval = "daily";
      persistentTimer = true;
      configs.home = {
        SUBVOLUME = "/home";
        FSTYPE = "btrfs";
        TIMELINE_CREATE = true;
        TIMELINE_CLEANUP = true;
        # Keep the retention maxima and allow cleanup to prune below them
        # when the snapshots' exclusive space exceeds SPACE_LIMIT.
        TIMELINE_LIMIT_HOURLY = 0;
        TIMELINE_LIMIT_DAILY = "0-7";
        TIMELINE_LIMIT_WEEKLY = "0-4";
        TIMELINE_LIMIT_MONTHLY = 0;
        TIMELINE_LIMIT_YEARLY = 0;
        NUMBER_CLEANUP = true;
        NUMBER_LIMIT = "0-10";
        NUMBER_LIMIT_IMPORTANT = "0-4";
        QGROUP = qgroup;
        SPACE_LIMIT = "0.01";
      };
    };

    # snapper setup-quota edits its config file. NixOS generates that file, so
    # configure the group there and provision it before Snapper can create snapshots.
    systemd.services.gimbal-home-snapshot-quota = lib.mkIf snapshots {
      description = "Set up Btrfs quota accounting for Gimbal home snapshots";
      wantedBy = [ "multi-user.target" ];
      requiredBy = [ "snapperd.service" "snapper-timeline.service" "snapper-cleanup.service" ];
      before = [ "snapperd.service" "snapper-timeline.service" "snapper-cleanup.service" ];
      after = [ "systemd-tmpfiles-setup.service" ];
      unitConfig.RequiresMountsFor = "/home";
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
      };
      path = [ pkgs.btrfs-progs pkgs.gawk ];
      script = ''
        btrfs quota enable /home
        btrfs quota rescan -W /home
        groups=$(btrfs qgroup show --raw /home)
        if ! awk '$1 == "${qgroup}" { found=1 } END { exit !found }' <<<"$groups"; then
          btrfs qgroup create ${qgroup} /home
        fi
      '';
    };

    # Btrfs snapshots of /home do not recurse into its nested subvolumes.
    # Installation: create these before the first user session. On an existing
    # system, stop the user session and move ordinary .cache or Downloads
    # directories out of /home before activating. After activation, confirm
    # the paths are subvolumes, then copy the saved contents back as the user.
    systemd.tmpfiles.rules = [
      "v ${user.home}/.cache 0700 ${user.name} ${user.group} -"
      "v ${user.home}/Downloads 0755 ${user.name} ${user.group} -"
    ] ++ lib.optional snapshots "v /home/.snapshots 0750 root root -";
  };
}
