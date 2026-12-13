#!/usr/bin/env bash
# checks/apps.sh [ATTR...]: every app Gimbal OS can install as a NixOS
# package (the hand lists in lib/, plus any ATTR given, such as the
# welcome's: gimbal-manager's scripts/check-starter-apps.sh), evaluated as an
# installed system would build it. Then one whole system with all of them and
# every recipe. Nothing is built. Exits 1 if anything fails, naming it.
#
# M41: each app again from NixOS's rolling builds ("Most up to date"), and
# the whole system twice: every app and recipe stable, then every app and
# every recipe with a package most up to date.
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

status=0
each() {  # each NAME FIELD: one evaluation of every app, then the failures
  local label=$1 field=$2 src=$3
  echo "== Each app on its own, $label"
  nixq eval --impure --json --expr "($expr).$field" > "$tmp/$field.json"
  total=$(jq length "$tmp/$field.json")
  bad=$(jq -r '.[] | select(.ok | not) | .attr' "$tmp/$field.json")
  echo "$total apps, $(echo -n "$bad" | grep -c . || true) failing"
  for attr in $bad; do
    status=1
    if jq -e --arg a "$attr" '.[] | select(.attr == $a) | .missing' "$tmp/$field.json" > /dev/null; then
      echo "  $attr: no such attribute in this nixpkgs"
      continue
    fi
    allowed=$(jq -c --arg a "$attr" '.[] | select(.attr == $a) | .allowed' "$tmp/$field.json")
    why=$(nixq eval --impure --raw --expr "
      let r = ($expr); lock = builtins.fromJSON (builtins.readFile ($root + \"/flake.lock\"));
          src = builtins.fetchTree lock.nodes.\${lock.nodes.root.inputs.$src}.locked;
          lib = import (src + \"/lib\");
          pkgs = import src { system = \"x86_64-linux\"; config.allowUnfreePredicate = p: builtins.elem (lib.getName p) (builtins.fromJSON ''$allowed''); };
      in (lib.attrByPath (lib.splitString \".\" \"$attr\") null pkgs).drvPath" 2>&1 \
      | grep -E "^\s*error:" | grep -v "^\s*error:$" | tail -1 | sed 's/^ *error: //' | cut -c1-220 || true)
    echo "  $attr (allowing $allowed): $why"
  done
}
each "from Gimbal OS's nixpkgs (Stable)" results nixpkgs
each "from NixOS's rolling builds (Most up to date)" resultsLatest nixpkgs-unstable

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
system() {  # system CHANNEL: one system with every app that works in both, and every recipe
  local channel=$1
  nixq eval --impure --json --expr "
    let r = ($expr);
        a = builtins.fromJSON (builtins.readFile $tmp/results.json);
        b = builtins.fromJSON (builtins.readFile $tmp/resultsLatest.json);
        okIn = l: x: builtins.any (y: y.attr == x.attr && y.ok) l;
    in { version = 1; debs = [ ]; translated = [ ];
         nixpkgs = map (x: r.entry \"$channel\" x.attr) (builtins.filter (x: x.ok && okIn b x) a);
         recipes = map (id: { inherit id; name = id; users = [ \"kyle\" ]; insteadOf = \"\"; channel = \"$channel\"; }) r.recipes; }" \
    > "$tmp/machine/apps.json"
  echo "$(jq '.nixpkgs | length' "$tmp/machine/apps.json") apps, $(jq '.recipes | length' "$tmp/machine/apps.json") recipes, all $channel"
  if out=$(nixq eval --impure --raw --expr "
      let flake = builtins.getFlake (builtins.unsafeDiscardStringContext (toString (builtins.path { path = $root; name = \"gimbal-nix\"; })));
      in (flake.lib.mkInstalledSystem (/. + \"$tmp/machine/configuration.nix\")).config.system.build.toplevel.drvPath" 2>&1); then
    echo "  evaluates: $out"
  else
    status=1
    echo "  fails: $(echo "$out" | grep -E "^\s*error:" | grep -v "^\s*error:$" | tail -1 | sed 's/^ *error: //' | cut -c1-260 || true)"
  fi
}
system stable
system latest
exit $status
