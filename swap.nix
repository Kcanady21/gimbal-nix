{ config, lib, pkgs, ... }:
let
  cfg = config.gimbal.swap;
  swapFile = "/swap/swapfile";
  swapUnit = "swap-swapfile.swap";
  validator = "gimbal-hibernate-swap";
  failureFile = "/run/${validator}/failure";
  swapFilesystem = config.fileSystems."/swap" or { };
  gibibyte = 1024 * 1024 * 1024;
  notifySwapFailure = pkgs.writeShellScript "gimbal-notify-swap-failure" ''
    [[ ":$XDG_CURRENT_DESKTOP:" == *:mango:* ]] || exit 0
    ${pkgs.systemd}/bin/systemctl --quiet is-failed ${validator}.service || exit 0

    message="The swap check failed. Run journalctl -b -u ${validator}.service for details."
    if [[ -s ${failureFile} ]]; then
      message=$(< ${failureFile})
    fi
    ${pkgs.libnotify}/bin/notify-send --app-name=Gimbal --urgency=critical \
      "Hibernation swap is off" "$message"
  '';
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

    diskFallback = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = ''
        With zram, also swap to /swap/swapfile (a Btrfs swap file on its own
        @swap subvolume) at a lower priority than zram. The installer turns
        it on for desktops with 8 GiB of RAM or less (Kyle, 2026-12-02: 8 GB
        is 8 GB, laptop or desktop, and swap is mandatory there).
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

      # Noctalia runs this hook once its notification service is ready.
      environment.etc."xdg/noctalia/gimbal-swap.toml".text = ''
        [hooks]
        started = ["${notifySwapFailure}"]
      '';

      systemd.services.${validator} = {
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
          RuntimeDirectory = validator;
          # Leave the latest failure available to the desktop after the service exits.
          RuntimeDirectoryPreserve = true;
        };
        path = [ pkgs.btrfs-progs pkgs.gawk ];
        script = ''
          fail() {
            printf '%s\n' "$1" >&2
            printf '%s\n' "$1" > ${failureFile}
            exit 1
          }

          rm -f ${failureFile}
          if ! size=$(stat -c %s ${swapFile}); then
            fail "Cannot read ${swapFile}. Check the /swap mount and create the Btrfs swap file."
          fi
          ram_kib=$(awk '/^MemTotal:/ { print $2; exit }' /proc/meminfo)
          if (( size < ${toString cfg.sizeGiB} * ${toString gibibyte} || size < ram_kib * 1024 )); then
            fail "Swap file too small. Recreate it to fit RAM and the ${toString cfg.sizeGiB} GiB minimum. Update resumeOffset."
          fi

          if ! actual_offset=$(btrfs inspect-internal map-swapfile -r ${swapFile}); then
            fail "Cannot map swap. Recreate it with btrfs filesystem mkswapfile. Update resumeOffset."
          fi
          if [ "$actual_offset" != "${toString cfg.resumeOffset}" ]; then
            fail "Swap offset changed. Set gimbal.swap.resumeOffset to $actual_offset."
          fi
        '';
      };
    })

    (lib.mkIf (cfg.mode == "zram" && cfg.diskFallback) {
      assertions = [
        {
          assertion = (swapFilesystem.fsType or "") == "btrfs";
          message = "gimbal.swap.diskFallback requires a dedicated /swap Btrfs mount.";
        }
      ];
      # Below zram (zramSwap.priority, 5 by default): the disk takes only what
      # zram can't hold.
      swapDevices = [ { device = swapFile; priority = 0; } ];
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
