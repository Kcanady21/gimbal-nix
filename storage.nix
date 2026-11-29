{ config, ... }:
let
  user = config.users.users.${config.gimbal.user};
in
{
  nix.gc = {
    automatic = true;
    dates = "weekly";
    options = "--delete-older-than 14d";
  };
  nix.settings.auto-optimise-store = true;

  services.snapper = {
    snapshotRootOnBoot = false;
    configs.home = {
      SUBVOLUME = "/home";
      FSTYPE = "btrfs";
      TIMELINE_CREATE = true;
      TIMELINE_CLEANUP = true;
      TIMELINE_LIMIT_HOURLY = 6;
      TIMELINE_LIMIT_DAILY = 7;
      TIMELINE_LIMIT_WEEKLY = 4;
      TIMELINE_LIMIT_MONTHLY = 0;
      TIMELINE_LIMIT_YEARLY = 0;
      NUMBER_CLEANUP = true;
      NUMBER_LIMIT = 10;
      NUMBER_LIMIT_IMPORTANT = 4;
    };
  };

  # Btrfs snapshots of /home do not recurse into its nested subvolumes.
  # Installation: create these before the first user session. On an existing
  # system, stop the user session and move ordinary .cache or Downloads
  # directories out of /home before activating. After activation, confirm
  # the paths are subvolumes, then copy the saved contents back as the user.
  systemd.tmpfiles.rules = [
    "v /home/.snapshots 0750 root root -"
    "v ${user.home}/.cache 0700 ${user.name} ${user.group} -"
    "v ${user.home}/Downloads 0755 ${user.name} ${user.group} -"
  ];
}
