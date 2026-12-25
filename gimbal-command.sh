# SPDX-License-Identifier: GPL-3.0-or-later
# `gimbal`: short commands for updating an installed Gimbal OS (Kyle, Dec 3).
#
# `install`, `remove`, `search`, `list` and `try` (M39) are Gimbal Manager's:
# `gimbal-manager --apps` uses the Store's own search, its choice of kind and
# gimbald, so what they install shows in the Library and updates with the
# rest. They're handed over untouched.
#
# `update`, `apply`, `back` (H1) and `good` (M55) ask gimbald through gimbal-client
# (gimbal-manager, P5e): gimbald runs the rebuild, one change at a time, and puts the lock
# back when an update fails; polkit asks for the password. `snapshots` still
# uses sudo. Built with writeShellApplication (gimbal-command.nix), which adds
# `set -euo pipefail` and checks this file with ShellCheck.

config_dir=${GIMBAL_CONFIG_DIR:-/etc/nixos}

usage() {
  cat <<'EOF'
Usage: gimbal <command>

Commands:
  update   Download the latest Gimbal OS and switch to it. Asks first whether
           to mark the system you have now as known good (see good)
  update --mark-good | --no-mark
           The same, with that question answered
  update --keep-kernel
           The same, keeping your current kernel when the new one isn't
           built yet (instead of compiling it here)
  apply    Switch to your own changes in /etc/nixos/configuration.nix
  back     Go back to the previous system (also from a text console, when
           the desktop doesn't start). Settings → History in Gimbal Manager
           does the same
  back --list
           Show the systems still kept, newest first
  back NUMBER
           Go back to that system (a number from back --list)
  back --good
           Go back to the newest system you marked as known good
  good     Mark the system you have now as known good: it stays in the boot
           menu and in back --list until you remove the mark. Up to three
  good NUMBER
           Mark that system instead (a number from back --list)
  good --remove NUMBER
           Remove the mark from that system
  status   Show which Gimbal OS this computer runs, and whether a newer one exists
  install NAME
           Install an app or a command-line tool: anything in NixOS's
           packages (uv, ripgrep, gimp…), Gimbal's set-ups or Flathub. It
           goes into Gimbal OS and the Library, like the Store's Install
  install FILE | LINK
           Install a .deb or an AppImage you downloaded, or its link
  install NAME --flatpak | --nixos
           Pick which kind, when an app comes as both
  remove NAME
           Remove something installed with gimbal install or the Store
  search WORDS
           Look for apps and tools, as the Store would (--json for scripts)
  list     Show what's installed through Gimbal (--json for scripts)
  try NAME Use a NixOS package in this terminal without installing it;
           try NAME -- ARGS runs it once with ARGS
           (install and remove ask first; -y says yes)
  snapshots
           Show your home folder's snapshots: their space, what's left out of
           them, and anything unusual the daily check found
  snapshots measure
           Measure the space the snapshots use now, which can take a minute.
           Gimbal OS does it once a day.
  snapshots exclude [FOLDER]
           Leave FOLDER out of snapshots from now on (caches, games, AI models:
           anything that can be downloaded again). Without FOLDER: suggestions
  snapshots free FOLDER
           Delete the snapshots that keep FOLDER's deleted files, after you
           confirm
  snapshots trim-caches [--dry-run] [FOLDER]
           Clear old build files from Rust (Cargo) build folders, keeping the
           latest build; --dry-run only shows what would go. The daily check
           does this too
  help     Show this help

update, apply, back, install, remove, snapshots measure,
snapshots exclude FOLDER and snapshots free ask for your password. good asks
for one only on an account that isn't an administrator's.
EOF
}

die() {
  printf 'gimbal: %s\n' "$*" >&2
  exit 1
}

need_config() {
  [[ -f $config_dir/flake.nix && -f $config_dir/flake.lock ]] ||
    die "$config_dir has no Gimbal OS configuration. These commands work on an installed Gimbal OS, not on the USB stick."
}

# Run as root: directly when already root, otherwise through sudo.
as_root() {
  if [[ $EUID -eq 0 ]]; then
    "$@"
  else
    sudo -- "$@"
  fi
}

# "<short commit> <date>" of the Gimbal OS commit the lock file pins.
# Installs from the USB stick's own copy before handoff 13 have no
# lastModified in the lock, so the date can be missing.
locked() {
  jq -r '.nodes.gimbal.locked
    | "\(.rev[0:7]) \(if (.lastModified | type) == "number"
        then (.lastModified | strftime("%b %d %Y")) else "date unknown" end)"' \
    "$config_dir/flake.lock"
}

# The branch the config follows, as owner/repo and ref (github: inputs only).
followed() {
  jq -r '.nodes.gimbal.original
    | select(.type == "github")
    | "\(.owner)/\(.repo) \(.ref // "HEAD")"' "$config_dir/flake.lock"
}

cmd_status() {
  need_config
  local rev date
  read -r rev date < <(locked)
  printf 'Gimbal OS %s (%s)\n' "$rev" "$date"
  gimbal-snapshots status-line || true
  # The nightly prepare's result (P5e): printed whatever the branch check
  # below finds, as it never needs the network.
  local state=/var/lib/gimbal/prepared/state.json
  if [[ -r $state ]]; then
    local prev pok pmsg
    prev=$(jq -r '.rev[0:7]' "$state")
    pok=$(jq -r '.ok' "$state")
    pmsg=$(jq -r '.message' "$state")
    if [[ $pok == true ]]; then
      printf 'Gimbal OS %s is prepared: the update will be quick.\n' "$prev"
    else
      printf 'Preparing Gimbal OS %s: %s\n' "$prev" "$pmsg"
    fi
  fi

  local repo ref latest
  read -r repo ref < <(followed) || true
  if [[ -z ${repo:-} ]]; then
    printf 'This computer follows a local copy of Gimbal OS, so there is nothing to check online.\n'
    return 0
  fi
  if ! latest=$(timeout 20 git ls-remote "https://github.com/$repo" "$ref" 2>/dev/null | cut -c1-7) ||
    [[ -z $latest ]]; then
    printf "Couldn't reach GitHub to check for a newer version.\n"
    return 0
  fi
  if [[ $latest == "$rev" ]]; then
    printf 'This is the latest version on %s.\n' "$ref"
  else
    printf 'A newer version is available (%s). Run: gimbal update\n' "$latest"
  fi
}

cmd_update() {
  need_config
  local option
  for option in "$@"; do
    case $option in
      --keep-kernel | --mark-good | --no-mark) ;;
      *) die "unknown option \"$option\". Try: gimbal update, gimbal update --keep-kernel, gimbal update --mark-good, gimbal update --no-mark" ;;
    esac
  done
  gimbal-client update "$@"
}

cmd_apply() {
  need_config
  gimbal-client apply
}

# H1: going back to an earlier system, through gimbald like an update.
cmd_back() {
  case ${1:-} in
    "") gimbal-client back ;;
    --list) gimbal-client back --list ;;
    --good) gimbal-client back --good ;;
    *[!0-9]*) die "unknown option \"$1\". Try: gimbal back, gimbal back --good, gimbal back --list, gimbal back NUMBER" ;;
    *) gimbal-client back "$1" ;;
  esac
}

# M55: systems marked as known good.
cmd_good() {
  case ${1:-} in
    "") gimbal-client good ;;
    --remove)
      case ${2:-} in
        "" | *[!0-9]*) die "Usage: gimbal good --remove NUMBER (a number from gimbal back --list)" ;;
        *) gimbal-client good --remove "$2" ;;
      esac
      ;;
    *[!0-9]*) die "unknown option \"$1\". Try: gimbal good, gimbal good NUMBER, gimbal good --remove NUMBER" ;;
    *) gimbal-client good "$1" ;;
  esac
}

# Handoff 12: the snapshot commands live in gimbal-snapshots. Changing
# subvolumes and deleting snapshots needs root; showing doesn't.
cmd_snapshots() {
  local tool
  tool=$(command -v gimbal-snapshots)
  case ${1:-show} in
    show) "$tool" show ;;
    measure) as_root "$tool" measure ;;
    exclude)
      if [[ $# -lt 2 ]]; then
        "$tool" suggest
      else
        as_root "$tool" exclude "$2"
      fi
      ;;
    free)
      [[ $# -ge 2 ]] || die "Usage: gimbal snapshots free FOLDER"
      as_root "$tool" free "$2"
      ;;
    trim-caches) shift; "$tool" trim-caches "$@" ;;
    *) die "unknown snapshots command \"$1\". Try: gimbal snapshots, gimbal snapshots measure, gimbal snapshots exclude, gimbal snapshots free, gimbal snapshots trim-caches" ;;
  esac
}

case ${1:-help} in
  update)
    shift
    cmd_update "$@"
    ;;
  apply) cmd_apply ;;
  back)
    shift
    cmd_back "$@"
    ;;
  good)
    shift
    cmd_good "$@"
    ;;
  status) cmd_status ;;
  install | remove | search | list | try) exec gimbal-manager --apps "$@" ;;
  snapshots)
    shift
    cmd_snapshots "$@"
    ;;
  help | -h | --help) usage ;;
  *)
    printf 'gimbal: unknown command "%s"\n\n' "$1" >&2
    usage >&2
    exit 2
    ;;
esac
