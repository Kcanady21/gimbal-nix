#!/usr/bin/env bash
set -euo pipefail
export LC_ALL=C

usage() {
  cat <<'HELP'
Usage: gimbal-install --disk DISK [--profile laptop|desktop]
                     [--user USER] [--hostname HOST] [--swap-gib N]
                     [--raze-source DIRECTORY] [--plan]

This installer uses an entire disk and requires UEFI and internet access.
The laptop profile uses a Btrfs swap file and zswap for hibernation.
The desktop profile uses zram. Both suggest the detected RAM size rounded up.
HELP
}

die() { printf 'gimbal-install: %s\n' "$*" >&2; exit 1; }

disk=
profile=laptop
username=kyle
hostname=
swap_gib=
raze_source=
plan=false
while (($#)); do
  case "$1" in
    --disk|--profile|--user|--hostname|--swap-gib|--raze-source)
      (($# >= 2)) || die "Missing value for $1."
      case "$1" in
        --disk) disk=$2 ;;
        --profile) profile=$2 ;;
        --user) username=$2 ;;
        --hostname) hostname=$2 ;;
        --swap-gib) swap_gib=$2 ;;
        --raze-source) raze_source=$2 ;;
      esac
      shift 2 ;;
    --plan) plan=true; shift ;;
    -h|--help) usage; exit ;;
    *) die "Unknown argument $1. Use --help." ;;
  esac
done

[[ $profile == laptop || $profile == desktop ]] || die "Choose laptop or desktop."
hostname=${hostname:-gimbal-$profile}
[[ $username =~ ^[a-z_][a-z0-9_-]{0,30}$ && $username != root ]] || die "Invalid username."
[[ $hostname =~ ^[a-zA-Z0-9]([a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?$ ]] || die "Invalid hostname."
[[ -n $disk ]] || die "Select a whole disk using --disk. Run lsblk to list disks."
disk=$(realpath -e -- "$disk") || die "Disk does not exist."
[[ -b $disk && $(lsblk -dnro TYPE "$disk") == disk ]] || die "$disk is not a whole disk."

ram_gib=$(awk '/^MemTotal:/ { print int(($2 + 1048575) / 1048576); exit }' /proc/meminfo)
swap_gib=${swap_gib:-$ram_gib}
[[ $swap_gib =~ ^[1-9][0-9]{0,4}$ ]] || die "Swap size must be a positive whole number of GiB."
if [[ $profile == laptop ]]; then
  ((swap_gib >= ram_gib)) || die "Laptop swap needs at least $ram_gib GiB for hibernation."
  reserved_gib=$swap_gib
else
  reserved_gib=0
fi
if [[ -n $raze_source ]]; then
  raze_source=$(realpath -e -- "$raze_source") || die "Raze Remap source does not exist."
  [[ -f $raze_source/Cargo.lock && -d $raze_source/crates/raze-remap-gui && -f $raze_source/dist/udev/70-naga-v2-hyperspeed.rules ]] ||
    die "Pass a Raze Remap source export."
fi
disk_bytes=$(lsblk -bdnro SIZE "$disk")
((disk_bytes >= (reserved_gib + 25) * 1024 ** 3)) || die "Target needs space for the disk swap (if selected), plus 25 GiB for the installed system."

check_disk() {
  [[ $(lsblk -dnro RO "$disk") == 0 ]] || die "$disk is read-only."
  [[ -z $(lsblk -nro MOUNTPOINTS "$disk" | tr -d '[:space:]') ]] ||
    die "$disk has a mounted filesystem or active swap."
  local type
  while IFS= read -r type; do
    case "$type" in
      disk|part) ;;
      *) die "$disk has an active device mapping ($type)." ;;
    esac
  done < <(lsblk -nro TYPE "$disk")
  # A filesystem can span devices. A mounted Btrfs member can lack a mountpoint in lsblk.
  local kernel_name member
  while IFS= read -r kernel_name; do
    for member in /sys/fs/btrfs/*/devices/"$kernel_name"; do
      if [[ -e $member ]]; then
        die "$kernel_name is part of a mounted Btrfs filesystem."
      fi
    done
  done < <(lsblk -nro KNAME "$disk")
}

lsblk -d -o NAME,SIZE,MODEL,SERIAL "$disk"
printf 'Profile: %s\nHost: %s\nUser: %s\nDetected RAM: %s GiB (rounded up)\nSwap: %s GiB\n' \
  "$profile" "$hostname" "$username" "$ram_gib" "$swap_gib"
if $plan; then exit; fi

((EUID == 0)) || die "Run this from the installer with sudo."
[[ -t 0 ]] || die "Use an interactive terminal for disk confirmation and password setup."
[[ -d /sys/firmware/efi/efivars ]] || die "Boot the installer in UEFI mode."
[[ -d /mnt ]] || die "The live system needs a /mnt directory."
! mountpoint -q /mnt && [[ -z $(ls -A /mnt) ]] || die "/mnt is already in use."
source_dir=${GIMBAL_SOURCE:-$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)}
[[ -r $source_dir/flake.nix && -r $source_dir/flake.lock ]] || die "Gimbal's flake is missing."
check_disk
curl -fsS --max-time 15 -o /dev/null https://cache.nixos.org/nix-cache-info ||
  die "Connect to the internet before installing. Use nmtui for Wi-Fi."

printf '\nThis will erase the entire disk %s. Type ERASE %s to continue: ' "$disk" "$disk"
read -r confirmation
[[ $confirmation == "ERASE $disk" ]] || die "Cancelled."
check_disk

parted --script "$disk" mklabel gpt \
  mkpart ESP fat32 1MiB 1025MiB set 1 esp on \
  mkpart gimbal btrfs 1025MiB 100%
partprobe "$disk"
udevadm settle
esp=$(lsblk -npro NAME,PARTN "$disk" | awk '$2 == 1 { print $1 }')
root=$(lsblk -npro NAME,PARTN "$disk" | awk '$2 == 2 { print $1 }')
[[ -b $esp && -b $root ]] || die "New partitions did not appear."
mkfs.fat -F32 -n GIMBALEFI "$esp"
mkfs.btrfs -f -L gimbal "$root"

mounted=false
cleanup() {
  if $mounted; then
    umount -R /mnt || printf 'Could not unmount /mnt. Check the live system before rebooting.\n' >&2
  fi
}
trap cleanup EXIT

mount -o subvolid=5 "$root" /mnt
mounted=true
subvolumes=(/=@ /home=@home /nix=@nix /var/log=@log)
if [[ $profile == laptop ]]; then subvolumes+=(/swap=@swap); fi
for entry in "${subvolumes[@]}"; do
  btrfs subvolume create "/mnt/${entry#*=}"
done
umount /mnt
for entry in "${subvolumes[@]}"; do
  target=/mnt${entry%=*}
  mkdir -p "$target"
  mount -o "subvol=${entry#*=},compress=zstd:1,noatime" "$root" "$target"
done
mkdir -p /mnt/boot
mount -o umask=0077 "$esp" /mnt/boot

mode=zram
offset_setting=
if [[ $profile == laptop ]]; then
  mode=hibernate
  btrfs filesystem mkswapfile --size "${swap_gib}g" /mnt/swap/swapfile
  offset=$(btrfs inspect-internal map-swapfile -r /mnt/swap/swapfile)
  [[ $offset =~ ^[1-9][0-9]*$ ]] || die "Could not determine the hibernation resume offset."
  offset_setting="gimbal.swap.resumeOffset = $offset;"
fi

nixos-generate-config --root /mnt
config_dir=/mnt/etc/nixos
mkdir "$config_dir/gimbal"
tar -C "$source_dir" --exclude=.git --exclude=result --exclude='result-*' -cf - . |
  tar -C "$config_dir/gimbal" --no-same-owner -xf -
chmod -R u+w "$config_dir/gimbal"
raze_setting=
if [[ -n $raze_source ]]; then
  mkdir "$config_dir/raze-source"
  tar -C "$raze_source" --exclude=.git --exclude=target -cf - . |
    tar -C "$config_dir/raze-source" --no-same-owner -xf -
  raze_setting="gimbal.razeSource = ./raze-source;"
fi
cat > "$config_dir/flake.nix" <<'NIX'
{
  inputs.gimbal.url = "path:./gimbal";
  outputs = { gimbal, ... }: {
    nixosConfigurations.gimbal = gimbal.lib.mkInstalledSystem ./configuration.nix;
  };
}
NIX
cat > "$config_dir/configuration.nix" <<NIX
{
  imports = [ ./hardware-configuration.nix ];
  networking.hostName = "$hostname";
  gimbal.user = "$username";
  gimbal.swap.mode = "$mode";
  gimbal.swap.sizeGiB = $swap_gib;
  $offset_setting
  $raze_setting
}
NIX
nix --extra-experimental-features "nix-command flakes" flake lock "path:$config_dir"
nixos-install --no-root-passwd --flake "path:$config_dir#gimbal"
printf '\nSet the local login and sudo password for %s.\n' "$username"
nixos-enter --root /mnt -c "passwd -- $username"
umount -R /mnt
mounted=false
printf '\nInstallation complete. Remove the installer media and reboot.\n'
