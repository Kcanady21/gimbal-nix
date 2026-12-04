# SPDX-License-Identifier: GPL-3.0-or-later
# `gimbal`: short commands for updating an installed Gimbal OS (Kyle, Dec 3).
#
# A stopgap until gimbald (GIMBAL-OS-ARCHITECTURE.md section 4): for now it
# runs the two NixOS commands itself, through sudo, so each change still asks
# for the password. Built with writeShellApplication (gimbal-command.nix),
# which adds `set -euo pipefail` and checks this file with ShellCheck.

config_dir=${GIMBAL_CONFIG_DIR:-/etc/nixos}
flake_ref="$config_dir#gimbal"

usage() {
  cat <<'EOF'
Usage: gimbal <command>

Commands:
  update   Download the latest Gimbal OS and switch to it
  apply    Switch to your own changes in /etc/nixos/configuration.nix
  status   Show which Gimbal OS this computer runs, and whether a newer one exists
  snapshots
           Show your home folder's snapshots: their space, what's left out of
           them, and anything unusual the daily check found
  snapshots exclude [FOLDER]
           Leave FOLDER out of snapshots from now on (caches, games, AI models:
           anything that can be downloaded again). Without FOLDER: suggestions
  snapshots free FOLDER
           Delete the snapshots that keep FOLDER's deleted files, after you
           confirm
  help     Show this help

update, apply, snapshots exclude FOLDER and snapshots free ask for your password.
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
  local before after
  before=$(locked)
  printf 'Checking for a newer Gimbal OS...\n'
  as_root nix --extra-experimental-features 'nix-command flakes' \
    flake update gimbal --flake "$config_dir"
  after=$(locked)
  if [[ $before == "$after" ]]; then
    printf 'Gimbal OS is already up to date (%s).\n' "$after"
    printf 'To switch to your own changes in %s/configuration.nix, run: gimbal apply\n' "$config_dir"
    return 0
  fi
  printf 'Updating from %s to %s...\n' "${before%% *}" "${after%% *}"
  as_root nixos-rebuild switch --flake "$flake_ref"
  printf 'Done. Gimbal OS %s is running.\n' "${after%% *}"
}

cmd_apply() {
  need_config
  as_root nixos-rebuild switch --flake "$flake_ref"
  printf 'Done. Your changes are active.\n'
}

# Handoff 12: the snapshot commands live in gimbal-snapshots. Changing
# subvolumes and deleting snapshots needs root; showing doesn't.
cmd_snapshots() {
  local tool
  tool=$(command -v gimbal-snapshots)
  case ${1:-show} in
    show) "$tool" show ;;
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
    *) die "unknown snapshots command \"$1\". Try: gimbal snapshots, gimbal snapshots exclude, gimbal snapshots free" ;;
  esac
}

case ${1:-help} in
  update) cmd_update ;;
  apply) cmd_apply ;;
  status) cmd_status ;;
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
