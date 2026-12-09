#!/usr/bin/env bash
# checks/apps.sh [ATTR...]: every app Gimbal OS can install as a NixOS
# package (the hand lists in lib/, plus any ATTR given, such as the
# welcome's: gimbal-manager's scripts/check-starter-apps.sh), evaluated as an
# installed system would build it. Then one whole system with all of them and
# every recipe. Nothing is built. Exits 1 if anything fails, naming it.
#
# Run before a release that changes the lists, the recipes or the nixpkgs
# pin. Needs only nix (no root). See checks/apps-eval.nix.
set -euo pipefail
here=$(cd -- "$(dirname -- "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
nixq() { nix --extra-experimental-features "nix-command flakes" "$@"; }

extra=""
for a in "$@"; do extra="$extra \"$a\""; done
# String paths: the folder's name may hold spaces and parentheses.
root="(/. + \"$here\")"
expr="import ($root + \"/checks/apps-eval.nix\") { gimbalNix = $root; extraAttrs = [ $extra ]; }"

echo "== Each app on its own"
nixq eval --impure --json --expr "($expr).results" > "$tmp/results.json"
total=$(jq length "$tmp/results.json")
bad=$(jq -r '.[] | select(.ok | not) | .attr' "$tmp/results.json")
echo "$total apps, $(echo -n "$bad" | grep -c . || true) failing"
status=0
for attr in $bad; do
  status=1
  if jq -e --arg a "$attr" '.[] | select(.attr == $a) | .missing' "$tmp/results.json" > /dev/null; then
    echo "  $attr: no such attribute in this nixpkgs"
    continue
  fi
  allowed=$(jq -c --arg a "$attr" '.[] | select(.attr == $a) | .allowed' "$tmp/results.json")
  why=$(nixq eval --impure --raw --expr "
    let r = ($expr); lock = builtins.fromJSON (builtins.readFile ($root + \"/flake.lock\"));
        src = builtins.fetchTree lock.nodes.\${lock.nodes.root.inputs.nixpkgs}.locked;
        lib = import (src + \"/lib\");
        pkgs = import src { system = \"x86_64-linux\"; config.allowUnfreePredicate = p: builtins.elem (lib.getName p) (builtins.fromJSON ''$allowed''); };
    in (lib.attrByPath (lib.splitString \".\" \"$attr\") null pkgs).drvPath" 2>&1 \
    | grep -E "^\s*error:" | grep -v "^\s*error:$" | tail -1 | sed 's/^ *error: //' | cut -c1-220 || true)
  echo "  $attr (allowing $allowed): $why"
done

echo "== One system with every working app and every recipe"
mkdir -p "$tmp/machine"
cat > "$tmp/machine/configuration.nix" <<'EOF'
{ ... }: {
  imports = [ ./hardware-configuration.nix ];
  networking.hostName = "gimbal-check";
  gimbal.user = "kyle";
  # As the installer writes them (an installed system's configuration.nix).
  gimbal.keyboard.layout = "us";
  gimbal.timeZone = "America/New_York";
  i18n.defaultLocale = "en_US.UTF-8";
  gimbal.snapshots.enable = true;
  gimbal.encryption.enable = false;
  gimbal.swap.mode = "zram";
  gimbal.swap.sizeGiB = 8;
}
EOF
cat > "$tmp/machine/hardware-configuration.nix" <<'EOF'
# The installer's layout (btrfs subvolumes), by label.
{ ... }: {
  fileSystems."/" = { device = "/dev/disk/by-label/gimbal"; fsType = "btrfs"; options = [ "subvol=@" ]; };
  fileSystems."/home" = { device = "/dev/disk/by-label/gimbal"; fsType = "btrfs"; options = [ "subvol=@home" ]; };
  fileSystems."/nix" = { device = "/dev/disk/by-label/gimbal"; fsType = "btrfs"; options = [ "subvol=@nix" ]; };
  fileSystems."/var/log" = { device = "/dev/disk/by-label/gimbal"; fsType = "btrfs"; options = [ "subvol=@log" ]; };
  fileSystems."/boot" = { device = "/dev/disk/by-label/GIMBALEFI"; fsType = "vfat"; };
  nixpkgs.hostPlatform = "x86_64-linux";
}
EOF
nixq eval --impure --json --expr "
  let r = ($expr); results = builtins.fromJSON (builtins.readFile $tmp/results.json);
  in { version = 1; debs = [ ]; translated = [ ];
       nixpkgs = map (x: r.entry x.attr) (builtins.filter (x: x.ok) results);
       recipes = map (id: { inherit id; name = id; users = [ \"kyle\" ]; insteadOf = \"\"; }) r.recipes; }" \
  > "$tmp/machine/apps.json"
echo "$(jq '.nixpkgs | length' "$tmp/machine/apps.json") apps, $(jq '.recipes | length' "$tmp/machine/apps.json") recipes"
if out=$(nixq eval --impure --raw --expr "
    let flake = builtins.getFlake (builtins.unsafeDiscardStringContext (toString (builtins.path { path = $root; name = \"gimbal-nix\"; })));
    in (flake.lib.mkInstalledSystem (/. + \"$tmp/machine/configuration.nix\")).config.system.build.toplevel.drvPath" 2>&1); then
  echo "  evaluates: $out"
else
  status=1
  echo "  fails: $(echo "$out" | grep -E "^\s*error:" | grep -v "^\s*error:$" | tail -1 | sed 's/^ *error: //' | cut -c1-260 || true)"
fi
exit $status
