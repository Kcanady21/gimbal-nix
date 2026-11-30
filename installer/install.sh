#!/usr/bin/env bash
set -euo pipefail
export LC_ALL=C

usage() {
  cat <<'HELP'
Usage: gimbal-install --disk DISK [--profile laptop|desktop]
                      [--user USER] [--hostname HOST] [--swap-gib N]
                      [--keyboard LAYOUT[:VARIANT]]
                      [--snapshots yes|no] [--encrypt yes|no]
                      [--raze-source DIRECTORY]
                      [--plan] [--allow-removable]

This installer uses an entire disk and requires UEFI and internet access.
The laptop profile uses a Btrfs swap file and zswap for hibernation.
The desktop profile uses zram. Both suggest the detected RAM size rounded up.
The installer asks for the keyboard layout before anything secret is typed;
Enter selects US QWERTY. --keyboard skips that menu (for example us or
us:workman) and is required for a scripted install.
With --plan, snapshots default to no and encryption defaults to yes unless
--snapshots yes or --encrypt no is supplied.
Removable disks and the installer media are refused as targets; pass
--allow-removable to override that safety check.
HELP
}

die() { printf 'gimbal-install: %s\n' "$*" >&2; exit 1; }

# Handoff 08 B1: keyboard layout selection.
#
# The live ISO boots in US QWERTY. The first question switches the console so
# the login password and the LUKS passphrase are typed in the chosen layout.
# The choice is written into configuration.nix and reaches the X server, the
# console, the initrd, the greeter and Mango through gimbal.keyboard.*.
xkb_dir=${GIMBAL_XKB_DIR:-/usr/share/X11/xkb}

# Check a name in xkeyboard-config's evdev.lst. For a variant, layout ties it
# to the layout (the second column is "layout:"). On a live ISO the file is
# always present; if it is not, ckbcomp still rejects an unknown layout.
xkb_list_has() {
  local section=$1 name=$2 layout=${3:-}
  [[ -r $xkb_dir/rules/evdev.lst ]] || return 0
  awk -v section="! $section" -v name="$name" -v layout="$layout" '
    $0 == section { inside = 1; next }
    /^!/ { inside = 0 }
    inside && $1 == name {
      if (layout == "" || $2 == layout ":") found = 1
    }
    END { exit(found ? 0 : 1) }
  ' "$xkb_dir/rules/evdev.lst"
}

keyboard_valid() {
  local layout=$1 variant=$2
  [[ $layout =~ ^[a-z0-9_+-]+$ ]] || return 1
  [[ -z $variant || $variant =~ ^[a-z0-9_+-]+$ ]] || return 1
  if [[ -r $xkb_dir/rules/evdev.lst ]]; then
    xkb_list_has layout "$layout" || return 1
    [[ -z $variant ]] || xkb_list_has variant "$variant" "$layout" || return 1
    return 0
  fi
  # No list available (for example running the script outside the ISO): let
  # ckbcomp reject an unknown layout, and treat its unknown-variant warning
  # as a rejection too.
  local err
  err=$(ckbcomp -model pc105 -layout "$layout" -option '' -variant "$variant" 2>&1 >/dev/null) || return 1
  [[ $err != *"WARNING"* && $err != *"Can not find"* ]]
}

keyboard_spec() {
  local layout=$1 variant=$2
  if [[ -n $variant ]]; then printf '%s:%s' "$layout" "$variant"; else printf '%s' "$layout"; fi
}

keyboard_name() {
  local layout=$1 variant=$2
  case "$layout:$variant" in
    us:)                                  printf 'US QWERTY' ;;
    us:workman)                           printf 'US Workman' ;;
    us:dvorak)                            printf 'US Dvorak' ;;
    us:colemak)                           printf 'US Colemak' ;;
    gb:)                                  printf 'UK' ;;
    de:)                                  printf 'German' ;;
    fr:)                                  printf 'French' ;;
    es:)                                  printf 'Spanish' ;;
    *)
      if [[ -n $variant ]]; then printf '%s (%s)' "$layout" "$variant"; else printf '%s' "$layout"; fi ;;
  esac
}

# Generate the console keymap exactly as console.useXkbConfig does (same
# ckbcomp, model and empty XKB options) and load it into the live console.
apply_keyboard() {
  local layout=$1 variant=$2
  ckbcomp -model pc105 -layout "$layout" -option '' -variant "$variant" 2>/dev/null |
    loadkeys - >/dev/null
}

ask_other_keyboard() {
  while :; do
    printf 'XKB layout (for example de): '
    read -r layout || die "Cancelled."
    printf 'XKB variant (optional, for example nodeadkeys): '
    read -r variant || die "Cancelled."
    if keyboard_valid "$layout" "$variant"; then return 0; fi
    printf 'Unknown layout or variant "%s". Try again.\n' "$(keyboard_spec "$layout" "$variant")"
  done
}

ask_keyboard() {
  local choice
  cat <<'PROMPT'

Choose the keyboard layout. Press Enter for US QWERTY. The digits are on the
same keys in every layout below, so the number works whatever the keyboard.
  1) US QWERTY
  2) US Workman
  3) US Dvorak
  4) US Colemak
  5) UK
  6) German
  7) French
  8) Spanish
  9) Other
PROMPT
  while :; do
    printf 'Keyboard layout [1]: '
    read -r choice || die "Cancelled."
    case "${choice:-1}" in
      1) layout=us; variant=; break ;;
      2) layout=us; variant=workman; break ;;
      3) layout=us; variant=dvorak; break ;;
      4) layout=us; variant=colemak; break ;;
      5) layout=gb; variant=; break ;;
      6) layout=de; variant=; break ;;
      7) layout=fr; variant=; break ;;
      8) layout=es; variant=; break ;;
      9) ask_other_keyboard; break ;;
      *) printf 'Enter a number from 1 to 9.\n' ;;
    esac
  done
  keyboard=$(keyboard_spec "$layout" "$variant")
  apply_keyboard "$layout" "$variant" || die "Could not load the $layout keyboard layout."
  printf 'Keyboard layout: %s (%s)\n' "$(keyboard_name "$layout" "$variant")" "$keyboard"
}

# Resolve the whole disk that backs the live installer media (normally the
# /iso mount). With the "copytoram" boot entry /iso is absent and this returns
# nothing; the removable-disk check below still covers that case.
installer_media_disk() {
  local src line kname parent
  src=$(findmnt -n -o SOURCE /iso 2>/dev/null) || return 0
  [[ -n $src && $src == /dev/* && -b $src ]] || return 0
  line=$(lsblk -dnro KNAME,PKNAME "$src" 2>/dev/null) || return 0
  read -r kname parent <<<"$line"
  printf '/dev/%s\n' "${parent:-$kname}"
}

# Refuse removable media and the device the installer booted from, unless the
# user explicitly opts in with --allow-removable.
check_media_safety() {
  if $allow_removable; then return 0; fi
  local removable media media_real disk_real
  removable=$(lsblk -dnro RM "$disk" 2>/dev/null) || removable=
  if [[ $removable == 1 ]]; then
    die "$disk is a removable disk. Refusing to use it as the install target. Pass --allow-removable to override."
  fi
  media=$(installer_media_disk)
  if [[ -n $media ]]; then
    media_real=$(realpath -e -- "$media" 2>/dev/null) || media_real=$media
    disk_real=$(realpath -e -- "$disk" 2>/dev/null) || disk_real=$disk
    if [[ $media_real == "$disk_real" ]]; then
      die "$disk holds the installer media. Refusing to erase it. Pass --allow-removable to override."
    fi
  fi
}

# Handoff 07 L2: ask for the LUKS passphrase twice, without echoing it and
# without writing it to a file, a log or a process's arguments. The only
# output is the passphrase itself on stdout, captured by command substitution
# into a shell variable; the caller feeds it to cryptsetup on stdin.
read_passphrase() {
  local first second
  while :; do
    printf 'New encryption passphrase: ' >&2
    IFS= read -rs first || die "Cancelled."
    printf '\n' >&2
    if [[ -z $first ]]; then
      printf 'The passphrase cannot be empty.\n' >&2
      continue
    fi
    printf 'Repeat encryption passphrase: ' >&2
    IFS= read -rs second || die "Cancelled."
    printf '\n' >&2
    if [[ $first == "$second" ]]; then
      printf '%s' "$first"
      return 0
    fi
    printf 'The passphrases did not match. Try again.\n' >&2
  done
}

# Handoff 07 L7: nixos-hardware has one module per Framework 13 generation
# and does not encode DMI strings. Map sys_vendor + product_name to the flake
# output name. Type-1 product_version is a board revision code, not a
# generation, so it is deliberately ignored. Only the laptop profile gets a
# hardware module; the desktop profile and the VM get none.
detect_hardware_profile() {
  local vendor product
  vendor=$(cat /sys/class/dmi/id/sys_vendor 2>/dev/null || true)
  product=$(cat /sys/class/dmi/id/product_name 2>/dev/null || true)
  [[ $vendor == "Framework" ]] || return 0
  case "$product" in
    "Laptop")                                      printf '%s' 'framework-11th-gen-intel' ;;
    "Laptop (12th Gen Intel Core)")                 printf '%s' 'framework-12th-gen-intel' ;;
    "Laptop (13th Gen Intel Core)")                 printf '%s' 'framework-13th-gen-intel' ;;
    "Laptop 13 (Intel Core Ultra Series 1)")        printf '%s' 'framework-intel-core-ultra-series1' ;;
    "Laptop 13 Pro (Intel Core Ultra Series 3)")     printf '%s' 'framework-intel-core-ultra-series3' ;;
    "Laptop 13 (AMD Ryzen 7040Series)" | \
    "Laptop 13 (AMD Ryzen 7040 Series)")              printf '%s' 'framework-13-7040-amd' ;;
    "Laptop 13 (AMD Ryzen AI 300 Series)")           printf '%s' 'framework-amd-ai-300-series' ;;
    *) return 0 ;;
  esac
}

disk=
profile=laptop
username=kyle
hostname=
swap_gib=
keyboard=
snapshots=
encrypt=
raze_source=
plan=false
allow_removable=false
formatted=false
while (($#)); do
  case "$1" in
    --disk|--profile|--user|--hostname|--swap-gib|--keyboard|--snapshots|--encrypt|--raze-source)
      (($# >= 2)) || die "Missing value for $1."
      case "$1" in
        --disk) disk=$2 ;;
        --profile) profile=$2 ;;
        --user) username=$2 ;;
        --hostname) hostname=$2 ;;
        --swap-gib) swap_gib=$2 ;;
        --keyboard) keyboard=$2 ;;
        --snapshots)
          [[ $2 == yes || $2 == no ]] || die "Choose --snapshots yes or no."
          snapshots=$2 ;;
        --encrypt)
          [[ $2 == yes || $2 == no ]] || die "Choose --encrypt yes or no."
          encrypt=$2 ;;
        --raze-source) raze_source=$2 ;;
      esac
      shift 2 ;;
    --plan) plan=true; shift ;;
    --allow-removable) allow_removable=true; shift ;;
    -h|--help) usage; exit ;;
    *) die "Unknown argument $1. Use --help." ;;
  esac
done

[[ $profile == laptop || $profile == desktop ]] || die "Choose laptop or desktop."
hostname=${hostname:-gimbal-$profile}
[[ $username =~ ^[a-z_][a-z0-9_-]{0,30}$ && $username != root ]] || die "Invalid username."
[[ $hostname =~ ^[a-zA-Z0-9]([a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?$ ]] || die "Invalid hostname."
# Validate --keyboard even with --plan, so a made-up layout is refused before
# any disk work. Without the option the interactive menu chooses it later.
if [[ -n $keyboard ]]; then
  layout=${keyboard%%:*}
  if [[ $keyboard == *:* ]]; then variant=${keyboard#*:}; else variant=; fi
  keyboard_valid "$layout" "$variant" ||
    die "Unknown keyboard layout '$keyboard'. Use LAYOUT or LAYOUT:VARIANT, for example us or us:workman."
  keyboard=$(keyboard_spec "$layout" "$variant")
fi
[[ -n $disk ]] || die "Select a whole disk using --disk. Run lsblk to list disks."
disk=$(realpath -e -- "$disk") || die "Disk does not exist."
[[ -b $disk && $(lsblk -dnro TYPE "$disk") == disk ]] || die "$disk is not a whole disk."
check_media_safety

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
  check_media_safety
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

hardware_profile=
if [[ $profile == laptop ]]; then
  hardware_profile=$(detect_hardware_profile)
fi

lsblk -d -o NAME,SIZE,MODEL,SERIAL "$disk"
printf 'Profile: %s\nHost: %s\nUser: %s\nDetected RAM: %s GiB (rounded up)\nSwap: %s GiB\n' \
  "$profile" "$hostname" "$username" "$ram_gib" "$swap_gib"
if [[ -n $hardware_profile ]]; then
  printf 'Hardware profile: %s\n' "$hardware_profile"
else
  printf 'Hardware profile: none (no Framework 13 hardware module for this machine)\n'
fi
if $plan; then
  # --plan is not interactive; show the layout a real install would start
  # with. Without --keyboard that is the menu default, US QWERTY.
  if [[ -z $keyboard ]]; then keyboard=us; layout=us; variant=; fi
  printf 'Keyboard layout: %s (%s)\n' "$(keyboard_name "$layout" "$variant")" "$keyboard"
  printf 'Home snapshots: %s\n' "${snapshots:-no}"
  printf 'Encryption: %s\n' "${encrypt:-yes}"
  exit
fi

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

# Handoff 10 A4: where does this install get Gimbal OS?
#
# Installed systems follow GitHub `stable`. If GitHub is reachable, its
# installer interface matches this ISO and its commit is not older, install
# that. Otherwise install the ISO's own copy; the installed flake still points
# at `stable`, so the next update comes from there.
#
# GIMBAL_FLAKE_URL replaces the GitHub URL for tests (for example a local Git
# server). A normal install never needs it.
gimbal_url=${GIMBAL_FLAKE_URL:-github:Kcanady21/gimbal-nix/stable}
iso_rev=${GIMBAL_REV:-}
iso_rev_date=${GIMBAL_REV_DATE:-0}
iso_interface=${GIMBAL_INTERFACE:-}
[[ $iso_rev =~ ^[0-9a-f]{40}$ ]] ||
  die "This installer does not know which Gimbal OS commit it was built from. Use an ISO built from a clean commit."
[[ $iso_interface =~ ^[0-9]+$ ]] ||
  die "This installer does not know its installer interface. Use an ISO built from a clean commit."
iso_short=${iso_rev:0:7}
iso_date=$(date -u -d "@$iso_rev_date" +%F 2>/dev/null || printf 'unknown')
source_phrase=GitHub
if [[ -n ${GIMBAL_FLAKE_URL:-} ]]; then
  source_phrase="the update source ($gimbal_url)"
fi

use_github=false
remote_rev=
remote_date=
fallback_reason=
if metadata=$(timeout 30 nix --extra-experimental-features "nix-command flakes" \
    flake metadata --json -- "$gimbal_url" 2>/dev/null); then
  remote_rev=$(jq -r '.locked.rev // empty' <<<"$metadata")
  remote_date=$(jq -r '.locked.lastModified // empty' <<<"$metadata")
  resolved=$(jq -r '.url // empty' <<<"$metadata")
  if [[ -z $remote_rev || -z $resolved ]]; then
    fallback_reason="The update source did not report a commit"
  elif ! remote_interface=$(timeout 30 nix --extra-experimental-features "nix-command flakes" \
        eval --json -- "$resolved#lib.installerInterface" 2>/dev/null); then
    fallback_reason="The update source's installer interface could not be read"
  elif [[ $remote_interface != "$iso_interface" ]]; then
    fallback_reason="The update source needs installer interface $remote_interface, but this ISO has $iso_interface"
  elif [[ -n $remote_date && $remote_date =~ ^[0-9]+$ && $remote_date -lt $iso_rev_date ]]; then
    fallback_reason="The newest Gimbal OS (${remote_rev:0:7}, $(date -u -d "@$remote_date" +%F 2>/dev/null || printf 'unknown')) is older than this ISO ($iso_short, $iso_date)"
  else
    use_github=true
  fi
else
  fallback_reason="GitHub couldn't be reached"
fi

if $use_github; then
  printf 'Installing Gimbal OS %s (%s) from %s. This ISO has %s.\n' \
    "${remote_rev:0:7}" \
    "$(date -u -d "@${remote_date:-0}" +%F 2>/dev/null || printf 'unknown')" \
    "$source_phrase" "$iso_short"
else
  printf '%s: installing Gimbal OS %s from this ISO. Updates will come from %s later.\n' \
    "$fallback_reason" "$iso_short" "$source_phrase"
fi

# Handoff 08 B1: first question, before the snapshots/encryption prompts and
# before any password or passphrase. Switching the console here means every
# later secret is typed in the chosen layout.
if [[ -z $keyboard ]]; then
  ask_keyboard
else
  apply_keyboard "$layout" "$variant" || die "Could not load the $layout keyboard layout."
  printf 'Keyboard layout: %s (%s)\n' "$(keyboard_name "$layout" "$variant")" "$keyboard"
fi

if [[ -z $snapshots ]]; then
  cat <<'PROMPT'

Snapshots save a copy of your home folder (your files and app settings) once
a day, so you can get back a file you deleted or an earlier version of it.
Daily copies are kept for a week and weekly ones for a month. Snapshots
don't cover the system itself: every Gimbal OS update can already be undone
from the boot menu. Snapshots stay on this same disk, so they don't protect
against a failed disk. Gimbal keeps their space around 1% of the disk.
PROMPT
  while [[ -z $snapshots ]]; do
    printf 'Turn on snapshots? [y/N] '
    read -r answer || die "Cancelled."
    case "${answer,,}" in
      y|yes) snapshots=yes ;;
      ""|n|no) snapshots=no ;;
      *) printf 'Enter yes or no.\n' ;;
    esac
  done
fi
printf 'Home snapshots: %s\n' "$snapshots"
snapshots_enabled=false
if [[ $snapshots == yes ]]; then snapshots_enabled=true; fi

# Handoff 07 L2: encryption is an installer question, after snapshots and
# before ERASE. Enter (an empty answer) means yes.
if [[ -z $encrypt ]]; then
  cat <<'PROMPT'

Encryption locks everything on this disk with a passphrase, so nobody can
read your files if the computer is lost or stolen. You type the passphrase
every time the computer starts, and when it wakes from hibernation (not from
sleep). If you forget the passphrase, there is no way to get your files back.
PROMPT
  while [[ -z $encrypt ]]; do
    printf 'Encrypt this disk? [Y/n] '
    read -r answer || die "Cancelled."
    case "${answer,,}" in
      y|yes|"") encrypt=yes ;;
      n|no) encrypt=no ;;
      *) printf 'Enter yes or no.\n' ;;
    esac
  done
fi
printf 'Encryption: %s\n' "$encrypt"

passphrase=
if [[ $encrypt == yes ]]; then
  passphrase=$(read_passphrase)
fi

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
root_part=$(lsblk -npro NAME,PARTN "$disk" | awk '$2 == 2 { print $1 }')
[[ -b $esp && -b $root_part ]] || die "New partitions did not appear."
mkfs.fat -F32 -n GIMBALEFI "$esp"
formatted=true
mounted=false
luks_open=false
cleanup() {
  local status=$?
  if ((status != 0)) && $formatted; then
    cat >&2 <<'MSG'

gimbal-install: The disk was erased and the install did not finish.
  - Check the network with nmtui.
  - Then run gimbal-install again with the same options.
MSG
  fi
  if $mounted; then
    umount -R /mnt || printf 'Could not unmount /mnt. Check the live system before rebooting.\n' >&2
  fi
  if $luks_open; then
    cryptsetup close gimbal-crypt || printf 'Could not close the gimbal-crypt mapping.\n' >&2
  fi
  exit "$status"
}
trap cleanup EXIT

# When encryption is on, partition 2 becomes LUKS2 and the Btrfs filesystem
# (with every subvolume, including @swap) lives inside the mapping. The ESP
# stays plain. The passphrase is fed to cryptsetup on stdin only.
if [[ $encrypt == yes ]]; then
  printf '%s' "$passphrase" | cryptsetup luksFormat --type luks2 --batch-mode --key-file=- "$root_part"
  printf '%s' "$passphrase" | cryptsetup open --type luks --batch-mode --key-file=- "$root_part" gimbal-crypt
  root=/dev/mapper/gimbal-crypt
  luks_open=true
else
  root=$root_part
fi
unset passphrase
mkfs.btrfs -f -L gimbal "$root"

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
raze_setting=
if [[ -n $raze_source ]]; then
  mkdir "$config_dir/raze-source"
  tar -C "$raze_source" --exclude=.git --exclude=target -cf - . |
    tar -C "$config_dir/raze-source" --no-same-owner -xf -
  raze_setting="gimbal.razeSource = ./raze-source;"
fi

# nixos-generate-config writes the device line for the opened mapping; the
# extra LUKS tuning is added here. allowDiscards keeps fstrim working on the
# SSD (at the cost of revealing free blocks to someone holding the disk);
# bypassWorkqueues avoids dm-crypt's read/write workqueue overhead on SSDs.
encryption_enabled=false
luks_settings=
if [[ $encrypt == yes ]]; then
  grep -q 'boot.initrd.luks.devices' "$config_dir/hardware-configuration.nix" ||
    die "nixos-generate-config did not write a LUKS device for the encrypted root."
  encryption_enabled=true
  luks_settings='boot.initrd.luks.devices."gimbal-crypt" = {
    allowDiscards = true;
    bypassWorkqueues = true;
  };'
fi

# Existing installs call mkInstalledSystem with a single path; when a Framework
# model was detected, pass the profile key as well.
if [[ -n $hardware_profile ]]; then
  mk_call="gimbal.lib.mkInstalledSystem { machine = ./configuration.nix; hardwareProfile = \"$hardware_profile\"; }"
else
  mk_call="gimbal.lib.mkInstalledSystem ./configuration.nix"
fi
cat > "$config_dir/flake.nix" <<NIX
# Gimbal OS. Installed systems follow this input, normally the \`stable\`
# branch on GitHub. Update with:
#   nix flake update gimbal --flake /etc/nixos
#   nixos-rebuild switch --flake /etc/nixos#gimbal
{
  inputs.gimbal.url = "$gimbal_url";
  outputs = { gimbal, ... }: {
    nixosConfigurations.gimbal = $mk_call;
  };
}
NIX
cat > "$config_dir/configuration.nix" <<NIX
{
  imports = [ ./hardware-configuration.nix ];
  networking.hostName = "$hostname";
  gimbal.user = "$username";
  gimbal.keyboard.layout = "$layout";
  gimbal.keyboard.variant = "$variant";
  gimbal.snapshots.enable = $snapshots_enabled;
  gimbal.encryption.enable = $encryption_enabled;
  gimbal.swap.mode = "$mode";
  gimbal.swap.sizeGiB = $swap_gib;
  $offset_setting
  $raze_setting
  $luks_settings
}
NIX

# Online: lock the input to the commit checked above (and its whole input
# graph) from the network. The lock's `original` keeps following `stable`.
#
# Fallback: build the lock from the ISO's own flake.lock. That pins every
# input, and the `gimbal` node claims this ISO's commit with the NAR hash of
# the source store path that is already in the live system's store, so
# installing it needs no fetch from the blocked update source.
if $use_github; then
  nix --extra-experimental-features "nix-command flakes" flake lock "path:$config_dir"
  locked_rev=$(jq -r '.nodes.gimbal.locked.rev // empty' "$config_dir/flake.lock")
  [[ -n $locked_rev ]] || die "Could not lock the Gimbal OS input."
else
  narhash=$(nix --extra-experimental-features "nix-command flakes" hash path --sri "$source_dir")
  case "$gimbal_url" in
    github:*)
      spec=${gimbal_url#github:}
      owner=${spec%%/*}
      rest=${spec#*/}
      repo=${rest%%/*}
      ref=
      if [[ $rest == */* ]]; then ref=${rest#*/}; fi
      [[ $repo =~ ^[A-Za-z0-9._-]+$ ]] ||
        die "Could not read the GitHub repository from $gimbal_url."
      fallback_locked=$(jq -nc \
        --arg rev "$iso_rev" --arg nar "$narhash" --arg owner "$owner" --arg repo "$repo" \
        '{type: "github", owner: $owner, repo: $repo, rev: $rev, narHash: $nar}')
      fallback_original=$(jq -nc \
        --arg owner "$owner" --arg repo "$repo" --arg ref "$ref" \
        '{type: "github", owner: $owner, repo: $repo}
         + (if $ref == "" then {} else {ref: $ref} end)')
      ;;
    git+http://*|git+https://*)
      base=${gimbal_url%%\?*}
      query=
      if [[ $gimbal_url == *\?* ]]; then query=${gimbal_url#*\?}; fi
      ref=
      for pair in ${query//&/ }; do
        if [[ $pair == ref=* ]]; then ref=${pair#ref=}; fi
      done
      [[ -n $ref ]] || die "GIMBAL_FLAKE_URL needs a ?ref= for the offline fallback."
      fallback_locked=$(jq -nc \
        --arg rev "$iso_rev" --arg nar "$narhash" --arg url "${base#git+}" --arg ref "$ref" \
        --argjson modified "$iso_rev_date" \
        '{type: "git", url: $url, ref: $ref, rev: $rev, narHash: $nar, lastModified: $modified}')
      fallback_original=$(jq -nc --arg url "$base" --arg ref "$ref" \
        '{type: "git", url: $url, ref: $ref}')
      ;;
    *)
      die "GIMBAL_FLAKE_URL=$gimbal_url cannot be used for the offline fallback (use GitHub or git+http)."
      ;;
  esac
  jq --argjson locked "$fallback_locked" --argjson original "$fallback_original" '
    . as $src
    | .nodes = ($src.nodes | with_entries(select(.key != $src.root)))
    | .nodes |= with_entries(
        if .value.inputs then
          .value.inputs |= with_entries(
            if (.value | type) == "array" then .value = (["gimbal"] + .value) else . end)
        else . end)
    | .nodes.gimbal = {
        inputs: ($src.nodes[$src.root].inputs // {}),
        locked: $locked,
        original: $original
      }
    | .nodes.root = { inputs: { gimbal: "gimbal" } }
  ' "$source_dir/flake.lock" > "$config_dir/flake.lock"
  jq -e . "$config_dir/flake.lock" >/dev/null ||
    die "Could not write the fallback flake.lock."
fi

# Put the flake and every locked input source in the installed store too, so
# the installed system can rebuild without the update source. This is what T1
# checks with GitHub blocked.
nix --extra-experimental-features "nix-command flakes" \
  flake archive --to /mnt --no-check-sigs "$config_dir" >/dev/null

nixos-install --no-root-passwd --flake "path:$config_dir#gimbal"
if [[ $profile == laptop ]]; then
  ln -sfn /etc/zoneinfo/America/New_York /mnt/etc/localtime
fi
printf '\nSet the local login and sudo password for %s.\n' "$username"
until nixos-enter --root /mnt -c "passwd -- $username"; do
  printf 'Passwords did not match. Try again.\n' >&2
done
umount -R /mnt
mounted=false
printf '\nInstallation complete. Remove the installer media and reboot.\n'
