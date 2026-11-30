#!/usr/bin/env bash
# Move an existing Gimbal OS install from its ISO's copy of the repository
# (`path:./gimbal`) to the `stable` branch on GitHub.
#
# Run as root on the installed system:
#
#   sudo ./migrate-to-github.sh
#
# The script backs up /etc/nixos, records the running kernel in
# kernel-skip.json so a later update can keep it, locks the new Gimbal OS
# input, refuses to continue if the update would compile a kernel, switches,
# and only then removes /etc/nixos/gimbal.
#
# Test-only: GIMBAL_FLAKE_URL replaces the GitHub URL, exactly as in
# install.sh. A normal migration never needs it.
set -euo pipefail
export LC_ALL=C

usage() {
  cat <<'HELP'
Usage: migrate-to-github.sh

Converts this system's /etc/nixos from the installer's local Gimbal copy to
GitHub `stable`. Run it once, as root. It refuses to run if the system does
not use `path:./gimbal`.
HELP
}

die() { printf 'migrate-to-github: %s\n' "$*" >&2; exit 1; }

case "${1:-}" in
  -h|--help) usage; exit 0 ;;
  "") ;;
  *) die "Unknown argument $1. Use --help." ;;
esac

((EUID == 0)) || die "Run this as root (sudo)."

config_dir=/etc/nixos
gimbal_dir=$config_dir/gimbal
target=${GIMBAL_FLAKE_URL:-github:Kcanady21/gimbal-nix/stable}

[[ -f $config_dir/flake.nix ]] || die "$config_dir/flake.nix does not exist."
[[ -f $config_dir/flake.lock ]] || die "$config_dir/flake.lock does not exist."

# Step 1: only a system that still points at the ISO's local copy. This also
# makes a second run refuse instead of migrating twice.
if ! grep -Eq 'inputs\.gimbal\.url[[:space:]]*=[[:space:]]*"path:\./gimbal"' "$config_dir/flake.nix"; then
  die "$config_dir/flake.nix does not use path:./gimbal. Nothing to migrate (or it was already migrated)."
fi

# Step 2: a full backup before anything changes. The gimbal copy stays in the
# backup after the migration and can be deleted by hand later.
backup=
migrated=false
restored=false
dry_log=

restore() {
  $restored && return 0
  restored=true
  printf 'Restoring %s from %s...\n' "$config_dir" "$backup" >&2
  rm -rf -- "$config_dir"
  cp -a "$backup" "$config_dir"
}

# One trap covers every failure after the backup: `set -e` exits and every
# die calls exit, so both reach the EXIT trap. `migrated` is only set after a
# successful switch, so a successful run does not restore.
cleanup() {
  local status=$?
  [[ -z $dry_log ]] || rm -f -- "$dry_log"
  if [[ -n $backup && $migrated == false ]]; then
    restore
  fi
  exit "$status"
}
trap cleanup EXIT

backup=$config_dir.pre-github-$(date +%Y%m%d-%H%M%S)
cp -a "$config_dir" "$backup"
printf 'Backed up %s to %s\n' "$config_dir" "$backup"

before_kernel=$(uname -r)
old_version=
if [[ -d $gimbal_dir/.git ]]; then
  old_version=$(git -C "$gimbal_dir" rev-parse --short HEAD 2>/dev/null || true)
fi
if [[ -z $old_version ]]; then
  old_version=$(nix --extra-experimental-features "nix-command flakes" \
    hash path --sri "$gimbal_dir" 2>/dev/null || printf 'unknown')
fi

# Step 4a: record the running kernel and the nixpkgs it boots from before the
# lock moves, as the kernel rules require. A later skip can then keep this
# kernel while everything else updates. An existing `skip` is preserved.
old_nixpkgs=$(jq -c '.nodes.nixpkgs.locked // empty' "$config_dir/flake.lock")
old_rev=$(jq -r '.rev // empty' <<<"$old_nixpkgs")
old_nar=$(jq -r '.narHash // empty' <<<"$old_nixpkgs")
[[ -n $old_rev && -n $old_nar ]] ||
  die "Could not read the locked nixpkgs from $config_dir/flake.lock."
skip_file=$config_dir/kernel-skip.json
if [[ -f $skip_file ]]; then
  jq --arg version "$before_kernel" --arg rev "$old_rev" --arg nar "$old_nar" \
    '.keep = { version: $version, rev: $rev, narHash: $nar }' \
    "$skip_file" > "$skip_file.new"
else
  jq -n --arg version "$before_kernel" --arg rev "$old_rev" --arg nar "$old_nar" \
    '{ keep: { version: $version, rev: $rev, narHash: $nar } }' > "$skip_file.new"
fi
mv "$skip_file.new" "$skip_file"

# Step 3: point the input at GitHub `stable` (or the test override).
escaped_target=$(printf '%s' "$target" | sed 's/[&|\\]/\\&/g')
sed -i -E "s|(inputs\.gimbal\.url[[:space:]]*=[[:space:]]*)\"[^\"]*\"|\1\"$escaped_target\"|" \
  "$config_dir/flake.nix"
grep -Fq "$target" "$config_dir/flake.nix" ||
  die "Could not rewrite inputs.gimbal.url in $config_dir/flake.nix."
printf 'Gimbal OS input: %s\n' "$target"

# Step 3b: lock the new input. This may update Gimbal OS's own inputs (nixpkgs
# included) to match the new stable's flake.lock.
if ! nix --extra-experimental-features "nix-command flakes" \
    flake lock --update-input gimbal "$config_dir"; then
  die "Could not lock the new Gimbal OS input. Check the network and try again."
fi

# Step 4b: a dry build. Stop and restore if it would compile a kernel instead
# of fetching one.
dry_log=$(mktemp)
if ! nixos-rebuild dry-build --flake "$config_dir#gimbal" >"$dry_log" 2>&1; then
  cat "$dry_log" >&2
  die "The dry build failed. See the output above."
fi
kernel_builds=$(awk '
  /these .* derivations will be built:/ { in_built = 1; next }
  in_built && /^these / { in_built = 0 }
  in_built { print }
' "$dry_log" | grep -E 'linux-[0-9][^/ ]*\.drv' || true)
if [[ -n $kernel_builds ]]; then
  printf 'This update would compile a kernel:\n%s\n' "$kernel_builds" >&2
  die "Stopped: the update would build a kernel instead of fetching one."
fi

# Step 5: switch. A failure restores the backup through the EXIT trap.
if ! nixos-rebuild switch --flake "$config_dir#gimbal"; then
  die "nixos-rebuild switch failed. Restored the previous $config_dir."
fi
migrated=true

# Step 6: only after a successful switch, drop the old copy. The backup stays.
rm -rf -- "$gimbal_dir"

# Step 7: report.
new_version=$(jq -r '.nodes.gimbal.locked.rev // empty' "$config_dir/flake.lock")
new_date=$(jq -r '.nodes.gimbal.locked.lastModified // 0' "$config_dir/flake.lock")
if [[ -n $new_version ]]; then
  printf 'Gimbal OS: %s -> %s (%s)\n' \
    "$old_version" "${new_version:0:7}" \
    "$(date -u -d "@$new_date" +%F 2>/dev/null || printf 'unknown date')"
else
  printf 'Gimbal OS: %s -> %s\n' "$old_version" "$(jq -r '.nodes.gimbal.locked // empty' "$config_dir/flake.lock")"
fi
printf 'Kernel: %s (the running kernel changes at the next reboot, if the new generation has a different one).\n' "$before_kernel"
printf 'Backup: %s\n' "$backup"
printf 'Migration complete. Delete the backup when you are satisfied.\n'
