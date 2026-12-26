{ config, lib, pkgs, ... }:
let
  cfg = config.gimbal.snapshots;
  user = config.users.users.${config.gimbal.user};
  snapshots = cfg.enable;
  qgroup = "1/0";
  tool = pkgs.callPackage ./snapshots { };
  stateDir = "/var/lib/gimbal-snapshots";

  # Read by gimbal-snapshots (snapshots/gimbal_snapshots.py).
  toolConfig = {
    user = config.gimbal.user;
    inherit (cfg) autoExcludeCaches trimCaches thresholds;
    # Big data that can be downloaded again: suggested for leaving out when
    # they exist and are large (S4, S10). Relative to the home folder.
    bigFolders = [
      ".local/share/Steam/steamapps/common"
      ".local/share/gnome-boxes/images"
      ".local/share/libvirt/images"
    ];
    modelFolders = [
      ".ollama/models"
      ".lmstudio/models"
      "Documents/Strata/models"
      ".local/share/strata"
      ".hermes"
      # Project Maya (HANDOFF-17): gimbal-maya makes these subvolumes when
      # it creates them; folders made by hand are suggested here.
      "Maya-models"
      ".local/share/gimbal-maya"
    ];
  };
in
{
  options.gimbal.snapshots = {
    enable = lib.mkEnableOption "automatic Btrfs snapshots of /home";

    excludeDirs = lib.mkOption {
      type = lib.types.attrsOf lib.types.str;
      default = {
        ".cache" = "0700";
        "Downloads" = "0755";
      };
      description = ''
        Folders in the user's home (relative path = mode) created as their own
        Btrfs subvolumes, which snapshots skip. Only folders that are harmless
        to create empty before any app exists belong here; `gimbal snapshots
        exclude` converts existing ones.
      '';
    };

    autoExcludeCaches = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        The daily check turns folders marked with CACHEDIR.TAG (Cargo's
        target/, Python's .venv, ...) into their own subvolumes, so build
        output never fills the snapshots. Folders in use are skipped.
      '';
    };

    trimCaches = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        The daily check clears old build files from Cargo's target folders
        in the user's home, as the user (HANDOFF-18): per build unit only the
        newest copy and what it still depends on stay, and incremental/
        keeps each crate's latest run. Profiles in use are skipped. The only
        cost of a wrong guess is a rebuild. Also by hand:
        `gimbal-snapshots trim-caches [--dry-run]`.
      '';
    };

    thresholds = lib.mkOption {
      type = lib.types.attrsOf lib.types.number;
      default = { };
      description = ''
        Overrides of gimbal-snapshots' limits (DEFAULTS in
        snapshots/gimbal_snapshots.py). The VM test uses small ones.
      '';
    };
  };

  config = lib.mkMerge [
    {
      nix.gc = {
        automatic = true;
        dates = "weekly";
        options = "--delete-older-than 14d";
      };
      nix.settings.auto-optimise-store = true;

      # Btrfs snapshots of /home do not recurse into its nested subvolumes.
      # Installation: these are created before the first user session. On an
      # existing system, `gimbal snapshots exclude` converts a folder safely.
      systemd.tmpfiles.rules =
        lib.mapAttrsToList (dir: mode: "v ${user.home}/${dir} ${mode} ${user.name} ${user.group} -") cfg.excludeDirs
        ++ lib.optionals snapshots [
          "v /home/.snapshots 0750 root root -"
          "d ${stateDir} 0755 root root -"
        ];
    }

    (lib.mkIf snapshots {
      # Handoff 12. Snapshots are for getting files back after a bad day, so
      # running short of space must never delete them: that's exactly when a
      # mass rewrite (ransomware, a broken sync) has made them large. Fixed
      # counts, not ranges, so Snapper's SPACE_LIMIT/FREE_LIMIT cleanup has
      # nothing it may delete (snapper 0.13.1 client/cleanup.cc: a config
      # whose limits are all "degenerated", min = max, skips the quota and
      # free-space passes). Snapshots go only when they age out; low space
      # gives a warning instead (gimbal-snapshot-space).
      services.snapper = {
        snapshotRootOnBoot = false;
        snapshotInterval = "hourly";
        persistentTimer = true;
        configs.home = {
          SUBVOLUME = "/home";
          FSTYPE = "btrfs";
          TIMELINE_CREATE = true;
          TIMELINE_CLEANUP = true;
          TIMELINE_LIMIT_HOURLY = "24";
          TIMELINE_LIMIT_DAILY = "7";
          TIMELINE_LIMIT_WEEKLY = "4";
          TIMELINE_LIMIT_MONTHLY = "0";
          TIMELINE_LIMIT_QUARTERLY = "0";
          TIMELINE_LIMIT_YEARLY = "0";
          # Nothing on Gimbal OS takes "number" snapshots (no package-manager
          # hooks); fixed numbers keep that cleanup degenerate too.
          NUMBER_CLEANUP = true;
          NUMBER_LIMIT = "10";
          NUMBER_LIMIT_IMPORTANT = "4";
          # The qgroup only measures now (gimbal-snapshots); it limits nothing.
          QGROUP = qgroup;
        };
      };

      environment.etc."gimbal/snapshots.json".text = builtins.toJSON toolConfig;
      environment.systemPackages = [ tool ];
      # Gimbal Manager's Settings → Storage frees snapshot space through
      # gimbald (M16 ST7): `gimbal-snapshots free FOLDER --yes`.
      systemd.services.gimbald.environment.GIMBALD_SNAPSHOTS_TOOL = "${tool}/bin/gimbal-snapshots";

      # snapper setup-quota edits its config file. NixOS generates that file, so
      # configure the group there and provision it before Snapper can create snapshots.
      systemd.services.gimbal-home-snapshot-quota = {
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
        # Quotas stay on once they are. Turning them on starts Btrfs's own
        # first scan, in the background; nothing here waits for one (a boot
        # and a switch wait for this unit). The daily check's measurement
        # brings the numbers up to date.
        script = ''
          if ! groups=$(btrfs qgroup show --raw /home 2>/dev/null); then
            btrfs quota enable /home
            groups=$(btrfs qgroup show --raw /home)
          fi
          if ! awk '$1 == "${qgroup}" { found=1 } END { exit !found }' <<<"$groups"; then
            btrfs qgroup create ${qgroup} /home
          fi
        '';
      };

      # S3: the free space and the number of snapshots after every snapshot
      # and cleanup, also one that failed (a full drive), so the low-space
      # warning is never more than an hour late. Read at once: the space the
      # snapshots use needs a Btrfs quota rescan, up to a minute on a 1 TB
      # drive, and that's measured by the daily check.
      #
      # Not wanted by multi-user.target: every switch starts that again and
      # waited for the measurement, 725 of 793 s over 27 switches (Dec 24,
      # 2026). Type exec, for this and the check: a start job that ends when
      # the program runs, so no switch, boot or login (greetd is Type=idle)
      # can wait for either, whatever starts them.
      systemd.services.snapper-timeline = {
        onSuccess = [ "gimbal-snapshot-space.service" ];
        onFailure = [ "gimbal-snapshot-space.service" ];
      };
      systemd.services.snapper-cleanup = {
        onSuccess = [ "gimbal-snapshot-space.service" ];
        onFailure = [ "gimbal-snapshot-space.service" ];
      };
      systemd.services.gimbal-snapshot-space = {
        description = "Read the free space beside Gimbal home snapshots";
        after = [ "gimbal-home-snapshot-quota.service" "snapperd.service" ];
        wants = [ "gimbal-home-snapshot-quota.service" ];
        unitConfig.RequiresMountsFor = "/home";
        restartIfChanged = false;
        serviceConfig = {
          Type = "exec";
          ExecStart = "${tool}/bin/gimbal-snapshots space";
        };
      };

      # S6-S10: the daily check.
      systemd.services.gimbal-snapshot-check = {
        description = "Check Gimbal home snapshots for unusual growth and big data";
        after = [ "gimbal-home-snapshot-quota.service" "snapperd.service" "snapper-timeline.service" ];
        wants = [ "gimbal-home-snapshot-quota.service" ];
        unitConfig.RequiresMountsFor = "/home";
        # A switch lets a running check finish (it may be moving a folder).
        restartIfChanged = false;
        serviceConfig = {
          Type = "exec";
          ExecStart = "${tool}/bin/gimbal-snapshots check";
          Nice = 10;
          IOSchedulingClass = "idle";
        };
      };
      systemd.timers.gimbal-snapshot-check = {
        wantedBy = [ "timers.target" ];
        timerConfig = {
          OnCalendar = "daily";
          Persistent = true;
          RandomizedDelaySec = "30m";
        };
      };

      # Notifications in the desktop session: on login, and whenever the
      # measurements or the check's findings change. The service stays up while
      # a notification with a "Show details" button is open.
      systemd.user.services.gimbal-snapshot-notify = {
        description = "Tell the user about Gimbal snapshot findings";
        wantedBy = [ "graphical-session.target" ];
        partOf = [ "graphical-session.target" ];
        after = [ "graphical-session.target" ];
        environment = {
          PATH = lib.mkForce "/etc/profiles/per-user/%u/bin:/run/current-system/sw/bin";
          # The default terminal (desktop/terminal.nix).
          GIMBAL_TERMINAL = "xdg-terminal-exec";
        };
        serviceConfig = {
          Type = "exec";
          ExecStart = "${tool}/bin/gimbal-snapshots notify";
          RuntimeMaxSec = "1h";
        };
      };
      systemd.user.paths.gimbal-snapshot-notify = {
        description = "Watch Gimbal snapshot findings";
        wantedBy = [ "graphical-session.target" ];
        partOf = [ "graphical-session.target" ];
        pathConfig = {
          PathChanged = [
            "${stateDir}/space.json"
            "${stateDir}/user-%U/check.json"
          ];
          Unit = "gimbal-snapshot-notify.service";
        };
      };
    })
  ];
}
