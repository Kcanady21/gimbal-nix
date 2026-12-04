#!/usr/bin/env bash
set -euo pipefail
export LC_ALL=C

usage() {
  cat <<'HELP'
Usage: gimbal-install --disk DISK [--profile laptop|desktop]
                      [--user USER] [--full-name NAME] [--hostname HOST]
                      [--timezone ZONE] [--locale LOCALE] [--swap-gib N]
                      [--keyboard LAYOUT[:VARIANT]]
                      [--snapshots yes|no] [--encrypt yes|no]
                      [--raze-source DIRECTORY]
                      [--plan] [--allow-removable]
       gimbal-install probe --json
       gimbal-install run --answers FILE --confirm-erase DISK --events
                      [--allow-removable]

This installer uses an entire disk and requires UEFI and internet access.
The laptop profile uses a Btrfs swap file and zswap for hibernation.
The desktop profile uses zram, plus a disk swap file with 8 GiB of RAM or
less. Both suggest the detected RAM size rounded up for the swap file.
The installer asks for the keyboard layout before anything secret is typed;
Enter selects US QWERTY. --keyboard skips that menu (for example us or
us:workman). It also asks for the user name, the time zone and the locale
unless --user, --timezone and --locale are given.
Encryption is off unless chosen. It is recommended, especially on a laptop,
and means typing two passwords from power off or hibernation: the disk's at
boot, then your own at the login screen.
With --plan, snapshots and encryption default to no unless --snapshots yes or
--encrypt yes is supplied.
Removable disks and the installer media are refused as targets; pass
--allow-removable to override that safety check.

"probe --json" prints what a graphical installer needs to know about this
computer as one JSON object, and changes nothing.

"run" installs from an answers file (JSON, no secrets) and reads the secrets
as one JSON line on stdin: {"password": "...", "passphrase": "..."}. With
--events it prints one JSON event per line on stdout. A line "cancel" on stdin
after the secrets, or SIGTERM, cancels the install.
HELP
}

# --------------------------------------------------------------------------
# Output. The terminal path prints text as it always has. "run --events"
# writes JSON events to fd 3 (the real stdout) and turns everything else,
# including every child command's output, into "log" events and the log file.
# --------------------------------------------------------------------------
events=false
fail_code=
fail_message=
current_stage=
progress_now=0

emit() {
  $events || return 0
  jq -M -nc "$@" >&3
}

fail() {
  fail_code=$1
  fail_message=$2
  if ! $events; then
    printf 'gimbal-install: %s\n' "$fail_message" >&2
  fi
  exit 1
}

die() { fail install-failed "$*"; }

say() {
  if $events; then
    emit --arg m "$*" '{type: "notice", message: $m}'
  else
    printf '%s\n' "$*"
  fi
}

progress() {
  # Never go backwards.
  local fraction=$1
  if awk -v a="$fraction" -v b="$progress_now" 'BEGIN { exit !(a > b) }'; then
    progress_now=$fraction
    emit --argjson f "$fraction" '{type: "progress", fraction: $f, detail: null}'
  fi
}

stage_start() {
  current_stage=$1
  if $events; then
    emit --arg id "$1" --arg t "$2" '{type: "stage", id: $id, title: $t, state: "started"}'
  else
    printf '\n%s...\n' "$2"
  fi
}

stage_end() {
  if $events; then
    emit --arg id "$current_stage" '{type: "stage", id: $id, state: "finished"}'
  fi
  current_stage=
}

# Escape a string for a double-quoted Nix string.
nix_str() {
  local s=$1
  s=${s//\\/\\\\}
  s=${s//\"/\\\"}
  s=${s//\$\{/\\\$\{}
  printf '%s' "$s"
}

# --------------------------------------------------------------------------
# Keyboard (Handoff 08 B1).
#
# The live ISO boots in US QWERTY. The first question switches the console so
# the login password and the LUKS passphrase are typed in the chosen layout.
# The choice is written into configuration.nix and reaches the X server, the
# console, the initrd, the greeter and Mango through gimbal.keyboard.*.
# --------------------------------------------------------------------------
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

# --------------------------------------------------------------------------
# Time zone and locale (Handoff 11). The lists are the ISO's own tzdata and
# glibc's list of supported locales (installer/iso.nix sets both paths).
# --------------------------------------------------------------------------
zoneinfo_dir=${GIMBAL_ZONEINFO_DIR:-/etc/zoneinfo}
locales_file=${GIMBAL_LOCALES_FILE:-}

timezone_valid() {
  local zone=$1
  [[ $zone =~ ^[A-Za-z0-9_+-]+(/[A-Za-z0-9_+-]+)*$ ]] || return 1
  [[ -f $zoneinfo_dir/$zone ]] || return 1
  [[ $zone == UTC ]] && return 0
  local tab
  for tab in zone1970.tab zone.tab; do
    [[ -r $zoneinfo_dir/$tab ]] || continue
    awk -F '\t' -v zone="$zone" '!/^#/ && $3 == zone { found = 1 } END { exit(found ? 0 : 1) }' \
      "$zoneinfo_dir/$tab" && return 0
  done
  return 1
}

# Only UTF-8 locales, as NixOS builds them (`<name>/UTF-8` in glibc's list).
locale_valid() {
  local locale=$1
  [[ $locale =~ ^[A-Za-z0-9_@.-]+\.UTF-8(@[A-Za-z0-9]+)?$ ]] || return 1
  [[ -n $locales_file && -r $locales_file ]] || return 0
  grep -qxF -- "$locale/UTF-8" "$locales_file"
}

ask_timezone() {
  local answer
  while :; do
    printf 'Time zone, for example Europe/London or America/Chicago [UTC]: '
    read -r answer || die "Cancelled."
    answer=${answer:-UTC}
    if timezone_valid "$answer"; then timezone=$answer; break; fi
    printf 'Unknown time zone "%s". Try again.\n' "$answer"
  done
}

ask_locale() {
  local answer
  while :; do
    printf 'Language and formats, for example en_GB.UTF-8 or de_DE.UTF-8 [en_US.UTF-8]: '
    read -r answer || die "Cancelled."
    answer=${answer:-en_US.UTF-8}
    if locale_valid "$answer"; then locale=$answer; break; fi
    printf 'Unknown locale "%s". Use one ending in .UTF-8. Try again.\n' "$answer"
  done
}

# --------------------------------------------------------------------------
# Names.
# --------------------------------------------------------------------------
username_valid() { [[ $1 =~ ^[a-z_][a-z0-9_-]{0,30}$ && $1 != root ]]; }
hostname_valid() { [[ $1 =~ ^[a-zA-Z0-9]([a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?$ ]]; }
# Any printable text, including quotes and non-ASCII letters; no control
# characters (a newline or a colon would break /etc/passwd's GECOS field).
fullname_valid() {
  local name=$1
  ((${#name} <= 100)) || return 1
  [[ $name != *:* ]] || return 1
  ! printf '%s' "$name" | LC_ALL=C grep -q '[[:cntrl:]]'
}
secret_valid() {
  [[ -n $1 ]] || return 1
  ! printf '%s' "$1" | LC_ALL=C grep -q '[[:cntrl:]]'
}

asked_user=false
ask_user() {
  local answer
  if [[ -z $username ]]; then
    asked_user=true
    while :; do
      printf 'User name for logging in (lower case, for example ada): '
      read -r answer || die "Cancelled."
      if username_valid "$answer"; then username=$answer; break; fi
      printf 'Use lower-case letters, digits, "-" or "_", starting with a letter.\n'
    done
  fi
  if ! $full_name_set && $asked_user; then
    while :; do
      printf 'Full name (optional, for example Ada Lovelace): '
      IFS= read -r answer || die "Cancelled."
      if fullname_valid "$answer"; then full_name=$answer; break; fi
      printf 'The full name cannot contain a colon or control characters.\n'
    done
  fi
}

# Handoff 07 L2: ask for a secret twice, without echoing it and without
# writing it to a file, a log or a process's arguments. The only output is the
# secret itself on stdout, captured by command substitution into a shell
# variable; the caller feeds it to cryptsetup or chpasswd on stdin.
read_secret() {
  local what=$1 first second
  while :; do
    printf 'New %s: ' "$what" >&2
    IFS= read -rs first || die "Cancelled."
    printf '\n' >&2
    if ! secret_valid "$first"; then
      printf 'The %s cannot be empty or contain control characters.\n' "$what" >&2
      continue
    fi
    printf 'Repeat the %s: ' "$what" >&2
    IFS= read -rs second || die "Cancelled."
    printf '\n' >&2
    if [[ $first == "$second" ]]; then
      printf '%s' "$first"
      return 0
    fi
    printf 'They did not match. Try again.\n' >&2
  done
}

# --------------------------------------------------------------------------
# Disks.
# --------------------------------------------------------------------------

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

is_installer_media() {
  local media media_real disk_real
  media=$(installer_media_disk)
  [[ -n $media ]] || return 1
  media_real=$(realpath -e -- "$media" 2>/dev/null) || media_real=$media
  disk_real=$(realpath -e -- "$1" 2>/dev/null) || disk_real=$1
  [[ $media_real == "$disk_real" ]]
}

# Refuse removable media and the device the installer booted from, unless the
# user explicitly opts in with --allow-removable.
check_media_safety() {
  if $allow_removable; then return 0; fi
  local removable
  removable=$(lsblk -dnro RM "$disk" 2>/dev/null) || removable=
  if [[ $removable == 1 ]]; then
    fail disk-removable "$disk is a removable disk, so Gimbal OS won't install on it. Choose the computer's internal disk."
  fi
  if is_installer_media "$disk"; then
    fail disk-installer-media "$disk holds this installer, so it can't be erased. Choose the computer's internal disk."
  fi
}

check_disk() {
  check_media_safety
  [[ $(lsblk -dnro RO "$disk") == 0 ]] || fail disk-readonly "$disk is read-only."
  [[ -z $(lsblk -nro MOUNTPOINTS "$disk" | tr -d '[:space:]') ]] ||
    fail disk-busy "$disk is in use (a mounted filesystem or active swap). Unmount it and try again."
  local type
  while IFS= read -r type; do
    case "$type" in
      disk|part) ;;
      *) fail disk-busy "$disk is in use by an active device mapping ($type). Close it and try again." ;;
    esac
  done < <(lsblk -nro TYPE "$disk")
  # A filesystem can span devices. A mounted Btrfs member can lack a mountpoint in lsblk.
  local kernel_name member
  while IFS= read -r kernel_name; do
    for member in /sys/fs/btrfs/*/devices/"$kernel_name"; do
      if [[ -e $member ]]; then
        fail disk-busy "$kernel_name is part of a mounted Btrfs filesystem. Unmount it and try again."
      fi
    done
  done < <(lsblk -nro KNAME "$disk")
}

# Desktops at or below this much RAM get a disk swap file behind zram.
small_ram_gib=8

ram_gib() {
  awk '/^MemTotal:/ { print int(($2 + 1048575) / 1048576); exit }' /proc/meminfo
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

# A battery means a laptop.
suggested_profile() {
  local type
  for type in /sys/class/power_supply/*/type; do
    [[ -r $type && $(cat "$type" 2>/dev/null) == Battery ]] && { printf laptop; return; }
  done
  printf desktop
}

# --------------------------------------------------------------------------
# Network and the update source (Handoff 10 A4).
#
# Installed systems follow GitHub `stable`. If GitHub is reachable, its
# installer interface matches this ISO and its commit is not older, install
# that. Otherwise install the ISO's own copy; the installed flake still points
# at `stable`, so the next update comes from there.
#
# GIMBAL_FLAKE_URL replaces the GitHub URL for tests (for example a local Git
# server). A normal install never needs it.
# --------------------------------------------------------------------------
gimbal_url=${GIMBAL_FLAKE_URL:-github:Kcanady21/gimbal-nix/stable}
iso_rev=${GIMBAL_REV:-}
iso_rev_date=${GIMBAL_REV_DATE:-0}
iso_interface=${GIMBAL_INTERFACE:-}
nix_cmd=(nix --extra-experimental-features "nix-command flakes")

cache_reachable() {
  curl -fsS --max-time "${1:-15}" -o /dev/null https://cache.nixos.org/nix-cache-info
}

fmt_date() { date -u -d "@${1:-0}" +%F 2>/dev/null || printf 'unknown'; }

# Sets use_github, remote_rev, remote_date, remote_interface, fallback_reason.
check_update_source() {
  local timeout_s=${1:-30} metadata resolved
  use_github=false
  remote_rev=
  remote_date=
  remote_interface=
  fallback_reason=
  if metadata=$(timeout "$timeout_s" "${nix_cmd[@]}" flake metadata --json -- "$gimbal_url" 2>/dev/null); then
    remote_rev=$(jq -M -r '.locked.rev // empty' <<<"$metadata")
    remote_date=$(jq -M -r '.locked.lastModified // empty' <<<"$metadata")
    resolved=$(jq -M -r '.url // empty' <<<"$metadata")
    if [[ -z $remote_rev || -z $resolved ]]; then
      fallback_reason="The update source did not report a commit"
    elif ! remote_interface=$(timeout "$timeout_s" "${nix_cmd[@]}" eval --json -- "$resolved#lib.installerInterface" 2>/dev/null); then
      remote_interface=
      fallback_reason="The update source's installer interface could not be read"
    elif [[ $remote_interface != "$iso_interface" ]]; then
      fallback_reason="The update source needs installer interface $remote_interface, but this ISO has $iso_interface"
    elif [[ -n $remote_date && $remote_date =~ ^[0-9]+$ && $remote_date -lt $iso_rev_date ]]; then
      fallback_reason="The newest Gimbal OS (${remote_rev:0:7}, $(fmt_date "$remote_date")) is older than this ISO (${iso_rev:0:7}, $(fmt_date "$iso_rev_date"))"
    else
      use_github=true
    fi
  else
    fallback_reason="GitHub couldn't be reached"
  fi
}

# --------------------------------------------------------------------------
# probe --json
# --------------------------------------------------------------------------

# A guess at what is on a partition, from cheap, read-only looks: the ESP's
# EFI folders, and os-release on an ext4 or Btrfs root. Needs root (it mounts
# read-only, never replaying a journal). Prints a name or nothing.
probe_mounts=()
probe_cleanup() {
  local dir
  for dir in "${probe_mounts[@]}"; do
    umount "$dir" 2>/dev/null || true
    rmdir "$dir" 2>/dev/null || true
  done
}

os_guess() {
  local part=$1 fstype=$2 parttype=$3 dir name names=() release
  case "$fstype" in
    crypto_LUKS) printf 'Encrypted'; return ;;
    vfat|ext4|btrfs) ;;
    *) return 0 ;;
  esac
  if [[ $fstype == vfat && ${parttype,,} != c12a7328-f81f-11d2-ba4b-00a0c93ec93b ]]; then return 0; fi
  dir=$(mktemp -d /tmp/gimbal-probe.XXXXXX)
  probe_mounts+=("$dir")
  case "$fstype" in
    vfat) timeout 10 mount -t vfat -o ro,nosuid,nodev,noexec "$part" "$dir" 2>/dev/null || return 0 ;;
    ext4) timeout 10 mount -t ext4 -o ro,noload,nosuid,nodev,noexec "$part" "$dir" 2>/dev/null || return 0 ;;
    btrfs) timeout 10 mount -t btrfs -o ro,rescue=nologreplay,nosuid,nodev,noexec "$part" "$dir" 2>/dev/null || return 0 ;;
  esac
  if [[ $fstype == vfat ]]; then
    # FAT is case-insensitive: list EFI's folders once, whatever the case.
    local efi
    for efi in "$dir"/*; do [[ ${efi##*/} == [Ee][Ff][Ii] && -d $efi ]] && break; efi=; done
    for name in ${efi:+"$efi"/*}; do
      [[ -d $name ]] || continue
      name=${name##*/}
      case "${name,,}" in
        boot|tools) continue ;;
        microsoft) names+=(Windows) ;;
        ubuntu) names+=(Ubuntu) ;;
        fedora) names+=(Fedora) ;;
        debian) names+=(Debian) ;;
        nixos|limine) names+=(NixOS) ;;
        *) names+=("$name") ;;
      esac
    done
    if ((${#names[@]})); then
      printf '%s\n' "${names[@]}" | awk '!seen[$0]++' | paste -sd ',' | sed 's/,/, /g'
    fi
  else
    for release in "$dir/etc/os-release" "$dir/@/etc/os-release" "$dir/@rootfs/etc/os-release" "$dir/usr/lib/os-release"; do
      if [[ -r $release ]]; then
        sed -n 's/^PRETTY_NAME=//p' "$release" | head -1 | tr -d '"'
        break
      fi
    done
  fi
  umount "$dir" 2>/dev/null || true
}

by_id_name() {
  local disk_real=$1 link best=
  for link in /dev/disk/by-id/*; do
    [[ -L $link && $(realpath -e -- "$link" 2>/dev/null) == "$disk_real" ]] || continue
    case "${link##*/}" in
      wwn-*|nvme-eui.*|nvme-nvme.*) [[ -n $best ]] || best=$link ;;
      *) best=$link; break ;;
    esac
  done
  printf '%s' "$best"
}

cmd_probe() {
  local json=false
  while (($#)); do
    case "$1" in
      --json) json=true; shift ;;
      -h|--help) usage; exit ;;
      *) die "Unknown argument $1. Use --help." ;;
    esac
  done
  $json || die "Use probe --json."
  local root=false
  ((EUID == 0)) && root=true
  trap probe_cleanup EXIT

  local ram swap_laptop swap_desktop
  ram=$(ram_gib)
  swap_laptop=$ram
  swap_desktop=0
  ((ram <= small_ram_gib)) && swap_desktop=$ram

  # Per-disk facts lsblk doesn't give: by-id name, installer media, OS guesses.
  local extras='{}' path kind real byid media part fstype parttype os oses
  while read -r path kind; do
    [[ $kind == disk && $path != /dev/zram* && $path != /dev/ram* ]] || continue
    real=$(realpath -e -- "$path")
    byid=$(by_id_name "$real")
    media=false
    is_installer_media "$real" && media=true
    oses='{}'
    if $root; then
      # Unmounted partitions only, as "path fstype parttype" ("-" if empty).
      while read -r part fstype parttype; do
        [[ -n $part ]] || continue
        os=$(os_guess "$part" "$fstype" "$parttype" || true)
        if [[ -n $os ]]; then
          oses=$(jq -M -c --arg p "$part" --arg o "$os" '. + {($p): $o}' <<<"$oses")
        fi
      done < <(lsblk -J -p -o PATH,PKNAME,TYPE,FSTYPE,PARTTYPE,MOUNTPOINTS "$real" | jq -M -r --arg disk "$real" '
        .blockdevices[] | select(.type == "part" and .pkname == $disk)
        | select([(.mountpoints // [])[] | select(. != null)] | length == 0)
        | "\(.path) \(.fstype // "-") \(.parttype // "-")"')
    fi
    extras=$(jq -M -c --arg p "$real" --arg byid "$byid" --argjson media "$media" --argjson oses "$oses" \
      '. + {($p): {by_id: (if $byid == "" then null else $byid end), installer_media: $media, oses: $oses}}' <<<"$extras")
  done < <(lsblk -dnrpo PATH,TYPE)

  local network_cache=false github='null'
  if cache_reachable 8; then network_cache=true; fi
  check_update_source 20
  if [[ -n $remote_rev ]]; then
    github=$(jq -M -nc --arg rev "$remote_rev" --arg date "$remote_date" --arg iface "$remote_interface" \
      --argjson ok "$use_github" --arg reason "$fallback_reason" '{
        reachable: true,
        rev: $rev,
        date: (if $date == "" then null else ($date | tonumber | todate) end),
        interface: (if $iface == "" then null else ($iface | tonumber) end),
        will_install: $ok,
        fallback_reason: (if $reason == "" then null else $reason end)
      }')
  else
    github=$(jq -M -nc --arg reason "$fallback_reason" '{reachable: false, rev: null, date: null, interface: null, will_install: false, fallback_reason: $reason}')
  fi

  local uefi=false
  [[ -d /sys/firmware/efi/efivars ]] && uefi=true
  local hw
  hw=$(detect_hardware_profile)

  # lsblk's JSON is a flat list here (PATH, not NAME); PKNAME links a
  # partition to its disk and a mapping to its partition.
  lsblk -J -b -p -o PATH,PKNAME,TYPE,SIZE,MODEL,SERIAL,RM,RO,FSTYPE,LABEL,PARTLABEL,PARTTYPE,MOUNTPOINTS |
    jq -M -S --argjson extras "$extras" --argjson root "$root" \
      --argjson ram "$ram" --argjson swap_laptop "$swap_laptop" --argjson swap_desktop "$swap_desktop" \
      --arg profile "$(suggested_profile)" --arg hw "$hw" \
      --argjson uefi "$uefi" --argjson cache "$network_cache" --argjson github "$github" \
      --arg rev "$iso_rev" --arg iface "$iso_interface" '
      def gib: 1024 * 1024 * 1024;
      def need($p): if $p == "laptop" then ($swap_laptop + 25) * gib else ($swap_desktop + 25) * gib end;
      def mounted: [(.mountpoints // [])[] | select(. != null)] | length > 0;
      .blockdevices as $all |
      def kids($p): [$all[] | select(.pkname == $p)];
      def busy: (mounted) or ([kids(.path)[] | busy] | any);
      {
        interface: (if $iface == "" then null else ($iface | tonumber) end),
        iso_rev: (if $rev == "" then null else $rev end),
        root: $root,
        os_needs_root: ($root | not),
        uefi: $uefi,
        ram_gib: $ram,
        swap_gib: {laptop: $swap_laptop, desktop: $swap_desktop},
        profile: {
          suggested: $profile,
          hardware: (if $hw == "" then null else $hw end)
        },
        network: {cache_nixos_org: $cache, github: $github},
        disks: [
          # zram swap (in the live session) is memory, not a disk.
          .blockdevices[] | select(.type == "disk" and (.path | test("^/dev/(zram|ram)") | not)) |
          . as $d | ($extras[$d.path] // {by_id: null, installer_media: false, oses: {}}) as $x |
          {
            path: .path,
            by_id: $x.by_id,
            model: ((.model // "") | gsub("^\\s+|\\s+$"; "") | if . == "" then null else . end),
            serial: .serial,
            size_bytes: .size,
            removable: (.rm == true or .rm == "1" or .rm == 1),
            read_only: (.ro == true or .ro == "1" or .ro == 1),
            installer_media: $x.installer_media,
            mounted: busy,
            fits: {laptop: (.size >= need("laptop")), desktop: (.size >= need("desktop"))},
            partitions: [
              kids(.path)[] | select(.type == "part") | {
                path: .path,
                size_bytes: .size,
                fstype: .fstype,
                label: (.label // .partlabel),
                os: ($x.oses[.path] // null)
              }
            ]
          } |
          . + (
            if .installer_media then {usable: false, reason: "This is the USB stick Gimbal OS is running from."}
            elif .removable then {usable: false, reason: "This is a removable disk."}
            elif .read_only then {usable: false, reason: "This disk is read-only."}
            elif .mounted then {usable: false, reason: "This disk is in use."}
            elif (.fits.desktop | not) then {usable: false, reason: "This disk is too small. Gimbal OS needs at least \(need("desktop") / gib) GiB."}
            else {usable: true, reason: null} end
          )
        ]
      }'
}

# --------------------------------------------------------------------------
# Choices. Defaults, then the terminal flags or the answers file.
# --------------------------------------------------------------------------
disk=
profile=laptop
username=
full_name=
full_name_set=false
hostname=
timezone=
locale=
swap_gib=
keyboard=
layout=
variant=
snapshots=
encrypt=
raze_source=
plan=false
allow_removable=false
formatted=false
mounted=false
luks_open=false
point_of_no_return=false
finished=false
swap_active=false
build_swap=
passphrase=
password=

# Everything both paths check before any disk work.
validate_choices() {
  [[ $profile == laptop || $profile == desktop ]] || fail bad-answers "Choose laptop or desktop."
  hostname=${hostname:-gimbal-$profile}
  [[ -z $username ]] || username_valid "$username" || fail bad-answers "Invalid user name \"$username\". Use lower-case letters, digits, \"-\" or \"_\", starting with a letter."
  fullname_valid "$full_name" || fail bad-answers "The full name cannot contain a colon or control characters, or be longer than 100 characters."
  hostname_valid "$hostname" || fail bad-answers "Invalid computer name \"$hostname\". Use letters, digits and \"-\"."
  [[ -z $timezone ]] || timezone_valid "$timezone" || fail bad-answers "Unknown time zone \"$timezone\"."
  [[ -z $locale ]] || locale_valid "$locale" || fail bad-answers "Unknown locale \"$locale\". Use a UTF-8 locale such as en_US.UTF-8."
  # Validate the keyboard even with --plan, so a made-up layout is refused
  # before any disk work. Without it the interactive menu chooses it later.
  if [[ -n $keyboard ]]; then
    layout=${keyboard%%:*}
    if [[ $keyboard == *:* ]]; then variant=${keyboard#*:}; else variant=; fi
    keyboard_valid "$layout" "$variant" ||
      fail bad-answers "Unknown keyboard layout '$keyboard'. Use LAYOUT or LAYOUT:VARIANT, for example us or us:workman."
    keyboard=$(keyboard_spec "$layout" "$variant")
  fi
  [[ -n $disk ]] || fail bad-answers "Select a whole disk using --disk. Run lsblk to list disks."
  disk=$(realpath -e -- "$disk") || fail bad-answers "The disk $disk does not exist."
  [[ -b $disk && $(lsblk -dnro TYPE "$disk") == disk ]] || fail bad-answers "$disk is not a whole disk."
  check_media_safety

  ram_gib=$(ram_gib)
  swap_gib=${swap_gib:-$ram_gib}
  [[ $swap_gib =~ ^[1-9][0-9]{0,4}$ ]] || fail bad-answers "Swap size must be a positive whole number of GiB."
  # A disk swap file: always on a laptop (hibernation), and on a desktop with
  # 8 GiB of RAM or less, behind zram (Kyle, 2026-12-02).
  disk_swap=false
  if [[ $profile == laptop ]] || ((ram_gib <= small_ram_gib)); then disk_swap=true; fi
  if [[ $profile == laptop ]]; then
    ((swap_gib >= ram_gib)) || fail bad-answers "Laptop swap needs at least $ram_gib GiB for hibernation."
  fi
  if $disk_swap; then
    reserved_gib=$swap_gib
  else
    reserved_gib=0
  fi
  if [[ -n $raze_source ]]; then
    raze_source=$(realpath -e -- "$raze_source") || fail bad-answers "Raze Remap source does not exist."
    [[ -f $raze_source/Cargo.lock && -d $raze_source/crates/raze-remap-gui && -f $raze_source/dist/udev/70-naga-v2-hyperspeed.rules ]] ||
      fail bad-answers "Pass a Raze Remap source export."
  fi
  disk_bytes=$(lsblk -bdnro SIZE "$disk")
  ((disk_bytes >= (reserved_gib + 25) * 1024 ** 3)) ||
    fail disk-too-small "This disk is too small. Gimbal OS needs $((reserved_gib + 25)) GiB here: $( ((reserved_gib)) && printf '%s GiB for swap and ' "$reserved_gib")25 GiB for the system."

  hardware_profile=
  if [[ $profile == laptop ]]; then
    hardware_profile=$(detect_hardware_profile)
  fi
}

# Checks that need root and the live system, in both paths.
check_live_system() {
  ((EUID == 0)) || fail not-root "Run this from the installer with sudo."
  [[ -d /sys/firmware/efi/efivars ]] || fail not-uefi "This computer started the installer in legacy BIOS mode. Restart it and choose the USB stick's UEFI entry in the boot menu."
  [[ -d /mnt ]] || die "The live system needs a /mnt directory."
  ! mountpoint -q /mnt && [[ -z $(ls -A /mnt) ]] || die "/mnt is already in use."
  source_dir=${GIMBAL_SOURCE:-$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)}
  [[ -r $source_dir/flake.nix && -r $source_dir/flake.lock ]] || die "Gimbal's flake is missing."
  [[ $iso_rev =~ ^[0-9a-f]{40}$ ]] ||
    die "This installer does not know which Gimbal OS commit it was built from. Use an ISO built from a clean commit."
  [[ $iso_interface =~ ^[0-9]+$ ]] ||
    die "This installer does not know its installer interface. Use an ISO built from a clean commit."
}

choose_source() {
  local source_phrase=GitHub
  if [[ -n ${GIMBAL_FLAKE_URL:-} ]]; then
    source_phrase="the update source ($gimbal_url)"
  fi
  check_update_source 30
  if $use_github; then
    say "Installing Gimbal OS ${remote_rev:0:7} ($(fmt_date "$remote_date")) from $source_phrase. This ISO has ${iso_rev:0:7}."
  else
    say "$fallback_reason, so Gimbal OS ${iso_rev:0:7} is installed from this USB stick. Updates will come from $source_phrase later."
  fi
}

# --------------------------------------------------------------------------
# The install itself, shared by both paths. Everything is chosen and checked.
# --------------------------------------------------------------------------
cleanup() {
  local status=$?
  set +e
  trap '' TERM
  if [[ -n ${watcher_pid:-} ]]; then kill "$watcher_pid" 2>/dev/null; fi
  if ((status != 0)) && $formatted; then
    if $events; then
      printf 'The disk was erased and the install did not finish.\n'
    else
      cat >&2 <<'MSG'

gimbal-install: The disk was erased and the install did not finish.
  - Check the network with nmtui.
  - Then run gimbal-install again with the same options.
MSG
    fi
  fi
  if $swap_active; then
    swapoff "$build_swap" || printf 'Could not turn off the install swap %s.\n' "$build_swap" >&2
  fi
  if $mounted; then
    # After a cancel, killed builds can hold the target for a few seconds.
    local tries
    for tries in $(seq 1 30); do
      umount -R /mnt 2>/dev/null && { mounted=false; break; }
      sleep 1
    done
    $mounted && { umount -R /mnt || printf 'Could not unmount /mnt. Check the live system before rebooting.\n' >&2; }
  fi
  if $luks_open; then
    cryptsetup close gimbal-crypt || printf 'Could not close the gimbal-crypt mapping.\n' >&2
  fi
  if $events; then
    # Let the log pipe drain before the last event.
    exec 1>&- 2>&-
    [[ -n ${log_pid:-} ]] && wait "$log_pid" 2>/dev/null
    if ((status == 0)) && $finished; then
      emit --arg log "$log_file" '{type: "done", ok: true, log: $log}'
    else
      local code=${fail_code:-install-failed} message=$fail_message
      if [[ -z $message ]]; then
        message="The install stopped while ${current_stage_title:-starting}."
      fi
      if $formatted && [[ $code == cancelled ]]; then
        message="The install was cancelled after the disk was erased, so this computer can't start Gimbal OS yet. Run the installer again."
      elif $formatted; then
        message="$message The disk was erased and the install did not finish. Check the network, then try again."
      fi
      emit --arg code "$code" --arg m "$message" --arg log "$log_file" \
        '{type: "done", ok: false, code: $code, message: $m, log: $log}'
    fi
  fi
  exit "$status"
}

on_term() {
  trap '' TERM
  if [[ -z $fail_code ]]; then
    fail_code=cancelled
    if $point_of_no_return; then
      fail_message="The install was cancelled."
    else
      fail_message="The install was cancelled. Nothing on the disk was changed."
    fi
  fi
  # Stop whatever is running (this script is its own process group in run
  # mode, and ignores TERM now; the log pipe ignores it too), and wait for
  # the long step to end before cleanup unmounts.
  kill -TERM -- -$$ 2>/dev/null
  if [[ -n ${bg_child:-} ]]; then wait "$bg_child" 2>/dev/null; fi
  exit 143
}

# Run a long step in the background so SIGTERM is handled at once.
bg_child=
bg_run() {
  "$@" &
  bg_child=$!
  wait "$bg_child"
  bg_child=
}

# The Gimbal packages that compile from source during an install (they're not
# in cache.nixos.org). Each takes minutes where everything else takes
# seconds, so the progress bar gives them half of the download stage.
heavy_regex="-(gimbal-files|gimbal-text|gimage|gimbal-session|mango|raze-remap)-([0-9][0-9.]*|nightly)\.drv('|$)"

# Turn Nix's internal-json log (stdin) into log and progress events between
# $1 and $1 + $2. $3 is how many heavy builds the dry run listed.
#
# From the copyPaths (103) and builds (104) activities' progress results
# (105): light = (paths copied + derivations built - heavy built) /
# (expected paths + expected derivations - heavy). Without heavy builds the
# fraction is light; with them it is (light + heavy built / heavy) / 2. A
# heavy build counts when its build activity (105) stops, and while one runs
# the progress events name it in "detail". Human lines go to the log file.
nix_events() {
  jq -M -nRc --unbuffered --argjson base "$1" --argjson span "$2" --argjson heavy "$3" \
    --arg heavy_regex "$heavy_regex" '
    def ev($l): {type: "log", line: ($l | gsub("\u001b\\[[0-9;?]*[A-Za-z]|\r"; "") | .[0:2000])};
    def pretty: {
      "gimbal-files": "Gimbal Files", "gimbal-text": "Gimbal Text", "gimage": "Gimage",
      "gimbal-session": "Gimbal Session", "mango": "Mango", "raze-remap": "Raze Remap"
    }[.] // .;
    foreach (inputs) as $line (
      {types: {}, running: {}, pd: 0, pe: 0, bd: 0, be: 0, hd: 0, last: -1, detail: null, out: []};
      .out = [] | .changed = false |
      if ($line | startswith("@nix ")) then
        (try ($line[5:] | fromjson) catch null) as $j |
        if $j == null then .out = [ev($line)]
        elif $j.action == "start" then
          .types[($j.id | tostring)] = $j.type |
          (if ($j.type == 105 or $j.type == 108) and (($j.text // "") != "") then .out = [ev($j.text)] else . end) |
          ([($j.text // "") | match($heavy_regex)] | .[0]) as $m |
          if $j.type == 105 and $m != null then
            .running[($j.id | tostring)] = ($m.captures[0].string | pretty) | .changed = true
          else . end
        elif $j.action == "stop" then
          if .running[($j.id | tostring)] then
            del(.running[($j.id | tostring)]) | .hd += 1 | .changed = true
          else . end
        elif $j.action == "msg" then
          if ($j.level // 9) <= 3 then .out = [ev($j.msg // "")] else . end
        elif $j.action == "result" then
          (.types[($j.id | tostring)] // -1) as $t |
          if $j.type == 101 then .out = [ev($j.fields[0] // "")]
          elif $j.type == 105 and $t == 103 then .pd = $j.fields[0] | .pe = $j.fields[1]
          elif $j.type == 105 and $t == 104 then .bd = $j.fields[0] | .be = $j.fields[1]
          else . end
        else . end
      else .out = [ev($line)] end |
      ([.running[]] | if length > 0 then "Building " + (sort | join(" and ")) else null end) as $detail |
      ((.pe + .be - $heavy) as $le |
       (if $le > 0 then ([(.pd + .bd - .hd) / $le, 1] | min) else 0 end) as $light |
       if $heavy > 0 then ($light + ([.hd / $heavy, 1] | min)) / 2 else $light end) as $f |
      ($base + $span * $f | . * 1000 | floor / 1000) as $p |
      if $p > .last or $detail != .detail then
        .last = ([$p, .last] | max) | .detail = $detail |
        .out += [{type: "progress", fraction: .last, detail: $detail}]
      else . end;
      .out[]
    )' | tee >(jq -M -r --unbuffered 'select(.type == "log") | .line' >>"$log_file") >&3
}

# Build the system into /mnt (the long part). Same attribute nixos-install
# builds for --flake (nixos-install.sh: `nix build "$flake#$flakeAttr.config.
# system.build.toplevel" --store "$mountPoint" --extra-substituters "$sub"`),
# and like nixos-install (`export TMPDIR=${TMPDIR:-$tmpdir}`, a folder in the
# target) the build's temporary files go on the target disk, not the live
# system's RAM: handoff 11's first install ran out of memory compiling the
# Gimbal apps in a 6 GB VM.
#
# The Gimbal apps compile from source, and Rust builds take 1–1.5 GB per
# compiler process. Nix's defaults (max-jobs = CPUs, cores = all) ran four
# app builds with five compilers each in handoff 11's 6 GB VM, and the kernel
# killed them. So: about one compile process per 2 GiB of RAM, at most four
# builds at once, and swap on the target disk while it builds.
build_limits() {
  local ram cpus units
  ram=$(ram_gib)
  cpus=$(nproc)
  units=$((ram / 2))
  ((units >= 1)) || units=1
  ((units <= cpus)) || units=$cpus
  build_jobs=$((units < 4 ? units : 4))
  build_cores=$((units / build_jobs))
  ((build_cores >= 1)) || build_cores=1
}

swap_on() {
  if [[ -f /mnt/swap/swapfile ]]; then
    build_swap=/mnt/swap/swapfile
  else
    build_swap=/mnt/gimbal-install-swapfile
    btrfs filesystem mkswapfile --size "$(ram_gib)g" "$build_swap" >/dev/null
  fi
  swapon "$build_swap" && swap_active=true
}

# Wi-Fi networks joined on the live USB (from the installer's Internet page or
# the top bar's network menu) are NetworkManager profiles in
# /etc/NetworkManager/system-connections. Copy the Wi-Fi ones to the installed
# system, which keeps profiles in the same place, so it rejoins the network on
# its first boot (Kyle, Dec 3). A password NetworkManager stored stays in the
# file, which is root-only (0600) as NetworkManager itself writes it; one held
# by the live user's keyring is not in the file and is asked for again.
copy_wifi_profiles() {
  local src=/etc/NetworkManager/system-connections
  local dst=/mnt/etc/NetworkManager/system-connections
  local profile copied=0
  [[ -d $src ]] || return 0
  install -d -m 0700 -o root -g root -- "$dst" || return 0
  for profile in "$src"/*.nmconnection; do
    [[ -f $profile && ! -L $profile ]] || continue
    grep -qxE 'type=(wifi|802-11-wireless)' "$profile" || continue
    # permissions= would tie the profile to the live user "nixos", who doesn't
    # exist on the installed system; interface-name= to the live system's
    # device name. Without them any user and any Wi-Fi card can use it.
    install -D -m 0600 -o root -g root -- "$profile" "$dst/${profile##*/}" || continue
    sed -i -e '/^permissions=/d' -e '/^interface-name=/d' -- "$dst/${profile##*/}" || true
    copied=$((copied + 1))
  done
  if ((copied > 0)); then
    say "Saved $copied Wi-Fi network(s) for the installed system."
  fi
  return 0
}

swap_off() {
  if $swap_active; then
    swapoff "$build_swap" && swap_active=false
  fi
  if [[ $build_swap == /mnt/gimbal-install-swapfile ]]; then
    rm -f -- "$build_swap"
  fi
}

build_system() {
  local out_link=$1 build_tmp heavy=0 attr limits
  attr="path:$config_dir#nixosConfigurations.gimbal.config.system.build.toplevel"
  build_tmp=$(mktemp -d -p /mnt gimbal-build.XXXXXX)
  build_limits
  limits=(--max-jobs "$build_jobs" --cores "$build_cores")
  printf 'Build limits: %s builds at once, %s cores each (%s GiB RAM, %s CPUs)\n' \
    "$build_jobs" "$build_cores" "$(ram_gib)" "$(nproc)"
  if $events; then
    # The dry run lists the derivations that will be built, so the bar knows
    # how many heavy builds are coming before they start.
    TMPDIR=$build_tmp "${nix_cmd[@]}" build "$attr" --dry-run \
      --store /mnt --extra-substituters 'auto?trusted=1' 2>"$build_tmp/dry-run.txt" || true
    heavy=$(grep -cE "^ +/nix/store/[a-z0-9]{32}$heavy_regex" "$build_tmp/dry-run.txt" || true)
    printf 'Dry run: %s\n' "$(grep -E '^these [0-9]+ ' "$build_tmp/dry-run.txt" | tr '\n' ' ')"
    printf 'Builds that compile from source: %s\n' "${heavy:-0}"
    TMPDIR=$build_tmp "${nix_cmd[@]}" build "$attr" "${limits[@]}" \
      --store /mnt --extra-substituters 'auto?trusted=1' --out-link "$out_link" \
      --log-format internal-json 2>&1 | nix_events 0.15 0.75 "${heavy:-0}"
  else
    TMPDIR=$build_tmp "${nix_cmd[@]}" build "$attr" "${limits[@]}" \
      --store /mnt --extra-substituters 'auto?trusted=1' --out-link "$out_link"
  fi
  rm -rf -- "$build_tmp"
}

install_system() {
  trap cleanup EXIT
  point_of_no_return=true
  emit '{type: "point_of_no_return"}'

  stage_start disk "Preparing the disk"
  current_stage_title="preparing the disk"
  parted --script "$disk" mklabel gpt \
    mkpart ESP fat32 1MiB 1025MiB set 1 esp on \
    mkpart gimbal btrfs 1025MiB 100%
  formatted=true
  partprobe "$disk"
  udevadm settle
  esp=$(lsblk -npro NAME,PARTN "$disk" | awk '$2 == 1 { print $1 }')
  root_part=$(lsblk -npro NAME,PARTN "$disk" | awk '$2 == 2 { print $1 }')
  [[ -b $esp && -b $root_part ]] || die "The new partitions did not appear."
  mkfs.fat -F32 -n GIMBALEFI "$esp"
  progress 0.03

  # When encryption is on, partition 2 becomes LUKS2 and the Btrfs filesystem
  # (with every subvolume, including @swap) lives inside the mapping. The ESP
  # stays plain. The passphrase is fed to cryptsetup on stdin only.
  if [[ $encrypt == yes ]]; then
    stage_end
    stage_start encrypt "Encrypting the disk"
    current_stage_title="encrypting the disk"
    printf '%s' "$passphrase" | cryptsetup luksFormat --type luks2 --batch-mode --key-file=- "$root_part"
    printf '%s' "$passphrase" | cryptsetup open --type luks --batch-mode --key-file=- "$root_part" gimbal-crypt
    root=/dev/mapper/gimbal-crypt
    luks_open=true
    progress 0.06
    stage_end
    stage_start filesystems "Preparing the disk"
    current_stage_title="preparing the disk"
  else
    root=$root_part
  fi
  unset passphrase
  mkfs.btrfs -f -L gimbal "$root"

  mount -o subvolid=5 "$root" /mnt
  mounted=true
  subvolumes=(/=@ /home=@home /nix=@nix /var/log=@log)
  if $disk_swap; then subvolumes+=(/swap=@swap); fi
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
  if $disk_swap; then
    btrfs filesystem mkswapfile --size "${swap_gib}g" /mnt/swap/swapfile
  fi
  if [[ $profile == laptop ]]; then
    mode=hibernate
    offset=$(btrfs inspect-internal map-swapfile -r /mnt/swap/swapfile)
    [[ $offset =~ ^[1-9][0-9]*$ ]] || die "Could not determine the hibernation resume offset."
    offset_setting="gimbal.swap.resumeOffset = $offset;"
  elif $disk_swap; then
    offset_setting="gimbal.swap.diskFallback = true;"
  fi
  progress 0.08
  stage_end

  stage_start download "Downloading Gimbal OS"
  current_stage_title="downloading Gimbal OS"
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
  snapshots_enabled=false
  if [[ $snapshots == yes ]]; then snapshots_enabled=true; fi
  description_setting=
  if [[ -n $full_name ]]; then
    description_setting="users.users.\"$username\".description = \"$(nix_str "$full_name")\";"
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
  $description_setting
  gimbal.keyboard.layout = "$layout";
  gimbal.keyboard.variant = "$variant";
  gimbal.timeZone = "$timezone";
  i18n.defaultLocale = "$locale";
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
    bg_run "${nix_cmd[@]}" flake lock "path:$config_dir"
    locked_rev=$(jq -M -r '.nodes.gimbal.locked.rev // empty' "$config_dir/flake.lock")
    [[ -n $locked_rev ]] || die "Could not lock the Gimbal OS input."
  else
    write_fallback_lock
  fi

  # Put the flake and every locked input source in the installed store too, so
  # the installed system can rebuild without the update source. This is what T1
  # checks with GitHub blocked.
  bg_run "${nix_cmd[@]}" flake archive --to /mnt --no-check-sigs "$config_dir" >/dev/null
  progress 0.15

  local out_link
  out_link=$(mktemp -u /mnt/gimbal-system.XXXXXX)
  swap_on
  bg_run build_system "$out_link"
  swap_off
  system_path=$(readlink -f "$out_link")
  [[ $system_path == /nix/store/* ]] || die "The system build did not produce a result."
  progress 0.90
  stage_end

  stage_start install "Installing Gimbal OS"
  current_stage_title="installing Gimbal OS"
  bg_run nixos-install --no-root-passwd --system "$system_path"
  rm -f -- "$out_link"
  copy_wifi_profiles
  if [[ $profile == laptop ]]; then
    ln -sfn "/etc/zoneinfo/$timezone" /mnt/etc/localtime
  fi
  progress 0.96
  stage_end

  stage_start account "Setting up your account"
  current_stage_title="setting up your account"
  # The password goes to chpasswd on stdin only. users.mutableUsers is true
  # (the NixOS default), so the hash in /etc/shadow survives rebuilds.
  printf '%s:%s\n' "$username" "$password" | nixos-enter --root /mnt -c 'chpasswd' ||
    die "Could not set the password for $username."
  unset password
  progress 0.98
  stage_end

  stage_start finish "Finishing up"
  current_stage_title="finishing up"
  if $events && [[ -n $log_file ]]; then
    install -m 0600 "$log_file" /mnt/var/log/gimbal-install.log
  fi
  umount -R /mnt
  mounted=false
  if $luks_open; then
    cryptsetup close gimbal-crypt
    luks_open=false
  fi
  progress 1
  stage_end
  finished=true
  if ! $events; then
    printf '\nInstallation complete. Remove the installer media and reboot.\n'
  fi
}

write_fallback_lock() {
  local narhash spec owner rest repo ref base query pair fallback_locked fallback_original
  narhash=$("${nix_cmd[@]}" hash path --sri "$source_dir")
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
      # lastModified is the commit's time, as Nix records it for a github
      # input; `gimbal status` and `gimbal update` read it (handoff 13).
      fallback_locked=$(jq -M -nc \
        --arg rev "$iso_rev" --arg nar "$narhash" --arg owner "$owner" --arg repo "$repo" \
        --argjson modified "$iso_rev_date" \
        '{type: "github", owner: $owner, repo: $repo, rev: $rev, narHash: $nar, lastModified: $modified}')
      fallback_original=$(jq -M -nc \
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
      fallback_locked=$(jq -M -nc \
        --arg rev "$iso_rev" --arg nar "$narhash" --arg url "${base#git+}" --arg ref "$ref" \
        --argjson modified "$iso_rev_date" \
        '{type: "git", url: $url, ref: $ref, rev: $rev, narHash: $nar, lastModified: $modified}')
      fallback_original=$(jq -M -nc --arg url "$base" --arg ref "$ref" \
        '{type: "git", url: $url, ref: $ref}')
      ;;
    *)
      die "GIMBAL_FLAKE_URL=$gimbal_url cannot be used for the offline fallback (use GitHub or git+http)."
      ;;
  esac
  jq -M --argjson locked "$fallback_locked" --argjson original "$fallback_original" '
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
  jq -M -e . "$config_dir/flake.lock" >/dev/null ||
    die "Could not write the fallback flake.lock."
}

# --------------------------------------------------------------------------
# run --answers FILE --confirm-erase DISK --events
# --------------------------------------------------------------------------
cmd_run() {
  local answers= confirm= want_events=false
  while (($#)); do
    case "$1" in
      --answers|--confirm-erase)
        (($# >= 2)) || die "Missing value for $1."
        case "$1" in
          --answers) answers=$2 ;;
          --confirm-erase) confirm=$2 ;;
        esac
        shift 2 ;;
      --events) want_events=true; shift ;;
      --allow-removable) allow_removable=true; shift ;;
      -h|--help) usage; exit ;;
      *) die "Unknown argument $1. Use --help." ;;
    esac
  done
  $want_events || die "Use run with --events."

  # Its own process group, so a cancel can stop every child and nothing else
  # (pkexec runs this in the caller's group).
  if [[ ${GIMBAL_INSTALL_SETSID:-} != 1 && $(ps -o pgid= -p $$ | tr -d ' ') != "$$" ]]; then
    GIMBAL_INSTALL_SETSID=1 exec setsid --wait bash "${BASH_SOURCE[0]}" run "${original_args[@]}"
  fi

  events=true
  log_file=/tmp/gimbal-install-$(date -u +%Y%m%dT%H%M%SZ).log
  (umask 077; : >"$log_file")
  exec 3>&1
  # Every child's output becomes a log event and a log file line. The pipe
  # ignores TERM so a cancel never cuts off the last lines.
  exec 1> >(trap '' TERM; tee -a "$log_file" | jq -M -Rc --unbuffered '{type: "log", line: (gsub("\u001b\\[[0-9;?]*[A-Za-z]|\r"; "") | .[0:2000])}' >&3) 2>&1
  log_pid=$!
  trap cleanup EXIT
  trap on_term TERM INT
  say "The install log is $log_file."

  # The secrets: one JSON line on stdin, read before anything else.
  local secrets_line=
  IFS= read -r secrets_line <&0 || true
  # A later "cancel" line on stdin cancels; children never read stdin.
  exec 4<&0 0</dev/null
  ( trap - TERM; while IFS= read -r line <&4; do [[ $line == cancel ]] && kill -TERM $$; done ) &
  watcher_pid=$!
  exec 4<&-

  stage_start check "Checking the computer"
  current_stage_title="checking the computer"
  [[ -n $answers && -r $answers ]] || fail bad-answers "The answers file is missing."
  jq -M -e 'type == "object"' "$answers" >/dev/null 2>&1 || fail bad-answers "The answers file is not a JSON object."
  local problem
  problem=$(jq -M -r '
    def str: type == "string";
    def bool: type == "boolean";
    ["disk","profile","full_name","user","hostname","keyboard","timezone","locale","swap_gib","snapshots","encrypt"] as $known |
    ["disk","profile","full_name","user","keyboard","timezone","locale","snapshots","encrypt"] as $required |
    ([keys[] | select(IN($known[]) | not)] | if length > 0 then "Unknown answers: \(join(", "))." else empty end),
    ([$required[] as $k | select(has($k) | not) | $k] | if length > 0 then "Missing answers: \(join(", "))." else empty end),
    (if has("disk") and (.disk | str | not) then "disk must be a string." else empty end),
    (if has("profile") and (.profile | str | not) then "profile must be a string." else empty end),
    (if has("full_name") and (.full_name | str | not) then "full_name must be a string." else empty end),
    (if has("user") and (.user | str | not) then "user must be a string." else empty end),
    (if has("hostname") and (.hostname | str | not) then "hostname must be a string." else empty end),
    (if has("timezone") and (.timezone | str | not) then "timezone must be a string." else empty end),
    (if has("locale") and (.locale | str | not) then "locale must be a string." else empty end),
    (if has("swap_gib") and (.swap_gib | if type != "number" then true else . != floor end) then "swap_gib must be a whole number." else empty end),
    (if has("snapshots") and (.snapshots | bool | not) then "snapshots must be true or false." else empty end),
    (if has("encrypt") and (.encrypt | bool | not) then "encrypt must be true or false." else empty end),
    (if has("keyboard") then
       (.keyboard | if type != "object" then "keyboard must be an object."
        elif ([keys[] | select(IN("layout","variant") | not)] | length) > 0 then "keyboard has unknown fields."
        elif ((.layout | str) and (.variant | str)) | not then "keyboard needs layout and variant strings."
        else empty end)
     else empty end)
  ' "$answers" | head -1)
  [[ -z $problem ]] || fail bad-answers "$problem"

  disk=$(jq -M -r .disk "$answers")
  profile=$(jq -M -r .profile "$answers")
  full_name=$(jq -M -r .full_name "$answers")
  full_name_set=true
  username=$(jq -M -r .user "$answers")
  [[ -n $username ]] || fail bad-answers "The user name is empty."
  hostname=$(jq -M -r '.hostname // ""' "$answers")
  layout=$(jq -M -r .keyboard.layout "$answers")
  variant=$(jq -M -r .keyboard.variant "$answers")
  [[ $layout != *:* && $variant != *:* ]] || fail bad-answers "Unknown keyboard layout."
  keyboard=$(keyboard_spec "$layout" "$variant")
  timezone=$(jq -M -r .timezone "$answers")
  locale=$(jq -M -r .locale "$answers")
  [[ -n $timezone ]] || fail bad-answers "The time zone is empty."
  [[ -n $locale ]] || fail bad-answers "The locale is empty."
  swap_gib=$(jq -M -r '.swap_gib // "" | tostring' "$answers")
  snapshots=$(jq -M -r 'if .snapshots then "yes" else "no" end' "$answers")
  encrypt=$(jq -M -r 'if .encrypt then "yes" else "no" end' "$answers")

  # The secrets, checked against the answers.
  printf '%s' "$secrets_line" | jq -M -e 'type == "object"' >/dev/null 2>&1 ||
    fail missing-secret "The installer didn't receive the password."
  local extra
  extra=$(printf '%s' "$secrets_line" | jq -M -r '[keys[] | select(IN("password","passphrase") | not)] | join(", ")')
  [[ -z $extra ]] || fail bad-answers "Unknown secrets: $extra."
  password=$(printf '%s' "$secrets_line" | jq -M -r '.password // "" | strings')
  secret_valid "$password" || fail missing-secret "The account password is missing, or contains control characters."
  if [[ $encrypt == yes ]]; then
    passphrase=$(printf '%s' "$secrets_line" | jq -M -r '.passphrase // "" | strings')
    secret_valid "$passphrase" || fail missing-secret "The disk passphrase is missing, or contains control characters."
  elif [[ $(printf '%s' "$secrets_line" | jq -M -r 'has("passphrase")') == true ]]; then
    fail bad-answers "A disk passphrase was given, but encryption is off."
  fi
  unset secrets_line

  validate_choices
  [[ -n $confirm ]] || fail confirm-mismatch "The erase confirmation is missing."
  local confirm_real
  confirm_real=$(realpath -e -- "$confirm" 2>/dev/null) || confirm_real=
  [[ $confirm_real == "$disk" ]] || fail confirm-mismatch "The erase confirmation names a different disk than the answers."
  progress 0.005
  check_live_system
  check_disk
  cache_reachable 15 || fail no-network "Gimbal OS needs the internet to install. Connect to a network, then try again."
  choose_source
  # Tests only: hold the check stage open so a cancel before the point of no
  # return can be tested (the real checks take about two seconds).
  if [[ ${GIMBAL_INSTALL_TEST_PAUSE:-} =~ ^[0-9]+$ ]]; then bg_run sleep "$GIMBAL_INSTALL_TEST_PAUSE"; fi
  progress 0.02
  stage_end

  install_system
}

# --------------------------------------------------------------------------
# The terminal path.
# --------------------------------------------------------------------------
cmd_terminal() {
  while (($#)); do
    case "$1" in
      --disk|--profile|--user|--full-name|--hostname|--timezone|--locale|--swap-gib|--keyboard|--snapshots|--encrypt|--raze-source)
        (($# >= 2)) || die "Missing value for $1."
        case "$1" in
          --disk) disk=$2 ;;
          --profile) profile=$2 ;;
          --user) username=$2 ;;
          --full-name) full_name=$2; full_name_set=true ;;
          --hostname) hostname=$2 ;;
          --timezone) timezone=$2 ;;
          --locale) locale=$2 ;;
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

  validate_choices

  lsblk -d -o NAME,SIZE,MODEL,SERIAL "$disk"
  printf 'Profile: %s\nHost: %s\nUser: %s\nDetected RAM: %s GiB (rounded up)\nSwap: %s GiB\n' \
    "$profile" "$hostname" "${username:-(asked)}" "$ram_gib" "$swap_gib"
  if [[ -n $hardware_profile ]]; then
    printf 'Hardware profile: %s\n' "$hardware_profile"
  else
    printf 'Hardware profile: none (no Framework 13 hardware module for this machine)\n'
  fi
  if $plan; then
    # --plan is not interactive; show the choices a real install would start
    # with. Without the options those are the prompts' defaults.
    if [[ -z $keyboard ]]; then keyboard=us; layout=us; variant=; fi
    printf 'Keyboard layout: %s (%s)\n' "$(keyboard_name "$layout" "$variant")" "$keyboard"
    printf 'Time zone: %s\n' "${timezone:-UTC}"
    printf 'Locale: %s\n' "${locale:-en_US.UTF-8}"
    printf 'Home snapshots: %s\n' "${snapshots:-no}"
    printf 'Encryption: %s\n' "${encrypt:-no}"
    exit
  fi

  check_live_system
  [[ -t 0 ]] || die "Use an interactive terminal for disk confirmation and password setup."
  check_disk
  cache_reachable 15 || die "Connect to the internet before installing. Use nmtui for Wi-Fi."
  choose_source

  # Handoff 08 B1: first question, before the snapshots/encryption prompts and
  # before any password or passphrase. Switching the console here means every
  # later secret is typed in the chosen layout.
  if [[ -z $keyboard ]]; then
    ask_keyboard
  else
    apply_keyboard "$layout" "$variant" || die "Could not load the $layout keyboard layout."
    printf 'Keyboard layout: %s (%s)\n' "$(keyboard_name "$layout" "$variant")" "$keyboard"
  fi

  printf '\n'
  ask_user
  [[ -n $timezone ]] || ask_timezone
  [[ -n $locale ]] || ask_locale
  printf 'User: %s\nTime zone: %s\nLocale: %s\n' "$username" "$timezone" "$locale"

  if [[ -z $snapshots ]]; then
    cat <<'PROMPT'

Snapshots save copies of your home folder (your files and app settings)
every hour, so you can get back a file you deleted or an earlier version of
it. Hourly copies are kept for a day, daily ones for a week and weekly ones
for a month. They only store what changed, and caches and downloads are left
out. They don't cover the system itself: every Gimbal OS update can already
be undone from the boot menu. They stay on this same disk, so they don't
protect against a failed disk.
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

  # Handoff 11 (D4): encryption is recommended but off unless chosen. Enter
  # (an empty answer) means no.
  if [[ -z $encrypt ]]; then
    cat <<'PROMPT'

Encryption locks everything on this disk with a passphrase, so nobody can
read your files if the computer is lost or stolen. It is recommended,
especially on a laptop. It means typing two passwords from power off and
when the computer wakes from hibernation (not from sleep): the disk's
passphrase at boot, then your own password at the login screen. If you
forget the passphrase, there is no way to get your files back.
PROMPT
    while [[ -z $encrypt ]]; do
      printf 'Encrypt this disk? [y/N] '
      read -r answer || die "Cancelled."
      case "${answer,,}" in
        y|yes) encrypt=yes ;;
        ""|n|no) encrypt=no ;;
        *) printf 'Enter yes or no.\n' ;;
      esac
    done
  fi
  printf 'Encryption: %s\n' "$encrypt"

  if [[ $encrypt == yes ]]; then
    passphrase=$(read_secret "encryption passphrase")
  fi
  printf '\nThe login and sudo password for %s.\n' "$username"
  password=$(read_secret "password")

  printf '\nThis will erase the entire disk %s. Type ERASE %s to continue: ' "$disk" "$disk"
  read -r confirmation
  [[ $confirmation == "ERASE $disk" ]] || die "Cancelled."
  check_disk

  install_system
}

original_args=("$@")
case "${1:-}" in
  probe) shift; cmd_probe "$@" ;;
  run) shift; original_args=("$@"); cmd_run "$@" ;;
  *) cmd_terminal "$@" ;;
esac
