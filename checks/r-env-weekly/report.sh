#!/usr/bin/env bash
# Writes the weekly R check's report (run.sh calls it):
#   report.sh REPORT WORK DAY OLD_REV NEW_REV MOVED COMMIT BLOCKING NOTES WORKTREE
set -uo pipefail
report=$1 work=$2 day=$3 old=$4 new=$5 moved=$6 commit=$7 blocking=$8 notes=$9 wt=${10}
nixq() { nix --extra-experimental-features "nix-command flakes" "$@"; }

# Versions of what R's world is made of, in one snapshot.
versions() {
  [ -n "$1" ] || return 0
  nixq eval --json --impure --expr "
    let p = (builtins.getFlake \"github:NixOS/nixpkgs/$1\").legacyPackages.x86_64-linux;
        v = x: (builtins.tryEval x.version).value or \"?\";
    in builtins.mapAttrs (n: x: v x) {
      R = p.R; gcc = p.gcc; gdal = p.gdal; proj = p.proj; geos = p.geos;
      libxml2 = p.libxml2; icu = p.icu; curl = p.curl; openssl = p.openssl;
      udunits = p.udunits; pak = p.rPackages.pak; renv = p.rPackages.renv;
    }" 2>/dev/null
}

lastmod() {
  [ -n "$1" ] || return 0
  nixq flake metadata "github:NixOS/nixpkgs/$1" --json 2>/dev/null | jq -r '.locked.lastModified | todate'
}

{
  echo "# Weekly R check, $day"
  echo
  if [ -n "$blocking" ]; then
    echo "**Something failed, so nixpkgs-r doesn't move.**"
  elif [ "$moved" = yes ]; then
    echo "**A new R snapshot is proposed:** branch \`r-env-weekly\`, commit \`$commit\` (not pushed). Merge it into main to take it."
  else
    echo "**Nothing new:** nixpkgs-unstable is still at the snapshot main has. The tests passed on it."
  fi
  echo
  echo "Written by \`gimbal-nix/checks/r-env-weekly/run.sh\` on $(hostname) at $(date '+%H:%M'). Logs: \`$work\` (kept for two runs)."
  echo
  echo "## The snapshot"
  echo
  echo "| | Revision | Date |"
  echo "| --- | --- | --- |"
  echo "| main | \`${old:0:12}\` | $(lastmod "$old") |"
  echo "| the new snapshot | \`${new:0:12}\` | $(lastmod "$new") |"
  echo
  if [ -n "$old" ] && [ -n "$new" ] && [ "$old" != "$new" ]; then
    a=$(versions "$old") b=$(versions "$new")
    if [ -n "$a" ] && [ -n "$b" ]; then
      echo "What moved:"
      echo
      echo "| | Before | After |"
      echo "| --- | --- | --- |"
      jq -r --argjson a "$a" --argjson b "$b" -n '$a | keys[] as $k | "| \($k) | \($a[$k]) | \($b[$k])\(if $a[$k] != $b[$k] then " ←" else "" end) |"'
      echo
    fi
  fi
  if [ -n "$blocking" ]; then
    echo "## What failed"
    echo
    printf '%s\n' "$blocking" | sed '/^$/d; s/^/- /'
    echo
  fi
  if [ -n "$notes" ]; then
    printf '%s\n' "$notes" | sed '/^$/d; s/^/> /'
    echo
  fi
  if [ -s "$work/testset.tsv" ]; then
    echo "## The test set (unattended, through the install bridge, fresh scratch HOME)"
    echo
    echo "| Package | Result | Time | Version or reason |"
    echo "| --- | --- | --- | --- |"
    awk -F'\t' '{ printf "| %s | %s | %s s | %s |\n", $1, $2, $3, substr($4, 1, 160) }' "$work/testset.tsv"
    echo
  fi
  if [ -s "$work/sample.tsv" ]; then
    echo "## This week's CRAN updates (a sample of packages that compile)"
    echo
    echo "| Package | Result | Time | Version or reason |"
    echo "| --- | --- | --- | --- |"
    awk -F'\t' '{ printf "| %s | %s | %s s | %s |\n", $1, $2, $3, substr($4, 1, 160) }' "$work/sample.tsv"
    echo
    if [ -s "$work/sample-old.tsv" ]; then
      echo "Failures tried again on main's snapshot:"
      echo
      awk -F'\t' '{ printf "- %s: %s\n", $1, $2 }' "$work/sample-old.tsv"
      echo
    fi
  fi
  if [ -s "$work/rpath.txt" ]; then
    read -r n bad < "$work/rpath.txt"
    echo "Compiled packages: $n shared objects, $bad recording a path other than the profile's."
    echo
  fi
  echo "## Names to translate"
  echo
  if [ -f "$work/sysreqs.log" ]; then
    echo "pak's database: $(grep -m1 'Ubuntu names' "$work/sysreqs.log" || echo 'not read')."
    echo
  fi
  if [ -s "$work/untranslated.txt" ]; then
    echo "Not in lib/deb-depends.nix or lib/deb-programs.nix (with nixpkgs names that exist on the new snapshot, to check by hand):"
    echo
    echo "| Ubuntu name | Asked for by | nixpkgs names to try |"
    echo "| --- | --- | --- |"
    while IFS=$'\t' read -r name rule; do
      base=${name%-dev}; base=${base#lib}; base=${base%%[0-9]*}
      tries=""
      for c in "$base" "lib$base" "${name%-dev}"; do
        [ -n "$c" ] || continue
        if nixq eval --raw "github:NixOS/nixpkgs/${new:-$old}#$c.name" >/dev/null 2>&1; then
          tries="$tries \`$c\`"
        fi
      done
      echo "| $name | $rule | ${tries:- none found} |"
    done < "$work/untranslated.txt"
    echo
  elif [ -f "$work/sysreqs.log" ]; then
    echo "Every name translates."
    echo
  else
    echo "Not checked this run (it stopped before this step)."
    echo
  fi
  if [ -s "$work/untranslated.txt.rules" ]; then
    echo "pak rules with no Ubuntu package (an install script instead) that the bridge has nothing for (\`rule_debs\` in r/gimbalr/R/sysreqs.R): $(tr '\n' ' ' < "$work/untranslated.txt.rules")"
    echo
  fi
  if [ -s "$work/users-untranslated.txt" ]; then
    echo "Names people's install bridges asked for on this computer (~/.local/state/gimbal-r/untranslated):"
    echo
    awk -F'\t' '{ printf "- %s (for %s)\n", $1, $2 }' "$work/users-untranslated.txt"
    echo
  fi
  echo "## To take it"
  echo
  if [ "$moved" = yes ]; then
    echo "\`git merge r-env-weekly\` on main (it changes only flake.lock), then release as usual. After the release, refresh the Gimbal package cache: Gimbal's R and its pak are in it."
  else
    echo "Nothing to take this week."
  fi
} > "$report"
