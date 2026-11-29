{ config, lib, pkgs, ... }:
let
  cfg = config.gimbal.swap;
  swapFile = "/swap/swapfile";
  swapUnit = "swap-swapfile.swap";
  swapFilesystem = config.fileSystems."/swap" or { };
  gibibyte = 1024 * 1024 * 1024;
in
{
  options.gimbal.swap = {
    mode = lib.mkOption {
      type = lib.types.enum [ "hibernate" "zram" ];
      description = "Swap mode selected during installation for this machine.";
    };

    sizeGiB = lib.mkOption {
      type = lib.types.nullOr lib.types.ints.positive;
      default = null;
      description = ''
        Minimum size of the hibernation swap file, or an optional GiB cap on
        the RAM-sized zram device.
      '';
    };

    resumeOffset = lib.mkOption {
      type = lib.types.nullOr lib.types.ints.positive;
      default = null;
      description = "Btrfs resume offset of /swap/swapfile, in pages.";
    };
  };

  config = lib.mkMerge [
    (lib.mkIf (cfg.mode == "hibernate") {
      assertions = [
        {
          assertion = (swapFilesystem.fsType or "") == "btrfs";
          message = "gimbal.swap.mode = hibernate requires a dedicated /swap Btrfs mount.";
        }
        {
          assertion = cfg.sizeGiB != null && cfg.resumeOffset != null;
          message = "Set gimbal.swap.sizeGiB and resumeOffset after provisioning the Btrfs swap file.";
        }
      ];

      boot.resumeDevice = swapFilesystem.device or "";
      boot.initrd.kernelModules = [ "zstd" ];
      boot.kernelParams = [
        "resume_offset=${toString cfg.resumeOffset}"
        "zswap.enabled=1"
        "zswap.compressor=zstd"
        "zswap.max_pool_percent=25"
        "zswap.shrinker_enabled=1"
      ];

      swapDevices = [ { device = swapFile; } ];

      systemd.services.gimbal-hibernate-swap = {
        description = "Check Btrfs hibernation swap size and resume offset";
        requiredBy = [ swapUnit ];
        before = [ swapUnit "shutdown.target" ];
        conflicts = [ "shutdown.target" ];
        unitConfig = {
          # Swap is part of early boot, before the usual service dependencies.
          DefaultDependencies = false;
          RequiresMountsFor = [ "/nix/store" "/swap" ];
        };
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
        };
        path = [ pkgs.btrfs-progs pkgs.gawk ];
        script = ''
          size=$(stat -c %s ${swapFile})
          ram_kib=$(awk '/^MemTotal:/ { print $2; exit }' /proc/meminfo)
          if (( size < ${toString cfg.sizeGiB} * ${toString gibibyte} || size < ram_kib * 1024 )); then
            echo "${swapFile} must be at least the configured size and as large as RAM." >&2
            exit 1
          fi

          actual_offset=$(btrfs inspect-internal map-swapfile -r ${swapFile})
          if [ "$actual_offset" != "${toString cfg.resumeOffset}" ]; then
            echo "Update gimbal.swap.resumeOffset to $actual_offset before using ${swapFile}." >&2
            exit 1
          fi
        '';
      };
    })

    (lib.mkIf (cfg.mode == "zram") {
      boot.kernelParams = [ "zswap.enabled=0" ];
      zramSwap = {
        enable = true;
        memoryPercent = 100;
        memoryMax = if cfg.sizeGiB == null then null else cfg.sizeGiB * gibibyte;
      };
    })
  ];
}
