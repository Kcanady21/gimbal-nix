# HANDOFF-21 T4: a rolling group's packages come from unstable, but their
# NixOS modules from 26.11 (nixpkgs). This check fails when unstable's copy
# of one of those modules is no longer the same file as 26.11's, for
# example a new option a new release needs. The weekly update then stops
# (checks/os-weekly/run.sh) rather than run a new package under an old
# module; Kyle decides whether to import unstable's module too, as he did
# for Docker on Dec 12, 2026 (flake.nix, dockerModule), whose module now
# comes with its package and isn't compared here.
#   nix build .#checks.x86_64-linux.rolling-<group>-modules
{ pkgs, group, base, rolling, files }:
pkgs.runCommand "rolling-${group}-modules" { nativeBuildInputs = [ pkgs.diffutils ]; } ''
  changed=()
  for f in ${pkgs.lib.escapeShellArgs files}; do
    a=${base}/nixos/modules/$f
    b=${rolling}/nixos/modules/$f
    if [ ! -e "$b" ]; then
      echo "unstable no longer has nixos/modules/$f"
      changed+=("$f (gone)")
    elif ! cmp -s "$a" "$b"; then
      echo "== nixos/modules/$f: 26.11 (left) and unstable (right) differ"
      diff -u "$a" "$b" | head -120 || true
      changed+=("$f")
    else
      echo "same: nixos/modules/$f"
    fi
  done
  if [ ''${#changed[@]} -gt 0 ]; then
    echo "FAIL: unstable's NixOS module changed for ${group}: ''${changed[*]}. Kyle decides whether Gimbal imports unstable's module too (HANDOFF-21 T4)."
    exit 1
  fi
  touch $out
''
