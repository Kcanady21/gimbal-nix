#!/usr/bin/env bash
# The weekly R check (HANDOFF-16, Phase 3). Runs on Kyle's desktop from a
# systemd user timer (Sundays 03:00, or after the next boot), at low
# priority. It proposes; it never publishes:
#
#  1. in a git worktree of this repository on branch `r-env-weekly` (reset
#     to `main`), moves the `nixpkgs-r` input to the newest nixpkgs-unstable;
#  2. builds Gimbal's R from it and runs checks.r-recipe and checks.gimbalr;
#  3. refreshes pak's system-requirements database and lists every Ubuntu
#     name CRAN asks for that Gimbal's tables can't translate (with nixpkgs
#     names to try), plus those people's bridges recorded on this computer;
#  4. in a scratch HOME, installs HANDOFF-16's test set and a sample of the
#     week's CRAN updates through the bridge, unattended, and checks every
#     compiled package records only the profile's path; a sample package
#     that fails is tried again on the current snapshot, so only a
#     regression counts;
#  5. commits flake.lock to `r-env-weekly` only if nothing failed, writes
#     a report to gimbal-nix-prompts/r-env-weekly/<date>.md and sends a
#     desktop notification. Nothing is pushed; Kyle merges the branch.
#
#   run.sh [--to REV] [--quick] [--break]
#     --to REV   move to this nixpkgs revision instead of the newest (tests)
#     --quick    a short test set (data.table, xml2, sf) and a sample of 2
#     --break    break the build on purpose (the check must stop there)
set -uo pipefail
export LC_ALL=C.UTF-8
umask 022

here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
repo=$(cd -- "$here/../.." && pwd)
prompts=${GIMBAL_PROMPTS:-$(cd -- "$repo/../gimbal-nix-prompts" && pwd)}
state=${XDG_STATE_HOME:-$HOME/.local/state}/gimbal-r-weekly
wt=$state/worktree
day=$(date +%F)
work=/tmp/gimbal-r-weekly/$day
report=$prompts/r-env-weekly/$day.md
branch=r-env-weekly
to="" quick=0 break_it=0
while [ $# -gt 0 ]; do
  case $1 in
    --to) to=$2; shift 2 ;;
    --quick) quick=1; shift ;;
    --break) break_it=1; shift ;;
    *) echo "run.sh: unknown option $1" >&2; exit 2 ;;
  esac
done

mkdir -p "$state" "$prompts/r-env-weekly"
exec 9> "$state/lock"
flock -n 9 || { echo "run.sh: another weekly check is running" >&2; exit 1; }

# Earlier runs' scratch folders (some files in them are read-only, as Nix
# and renv leave them): keep the last two.
mkdir -p /tmp/gimbal-r-weekly
for old in $(ls -1d /tmp/gimbal-r-weekly/*/ 2>/dev/null | sort | head -n -2); do
  [ "$old" = "$work/" ] && continue
  chmod -R u+w "$old" 2>/dev/null; rm -rf -- "$old"
done
chmod -R u+w "$work" 2>/dev/null; rm -rf -- "$work"
mkdir -p "$work"
log=$work/run.log
exec > >(tee -a "$log") 2>&1

nixq() { nix --extra-experimental-features "nix-command flakes" "$@"; }
step() { printf '\n== %s  %s\n' "$(date +%T)" "$*"; }
# Nix's reason: its last "error: …" line with words in it (the trace before
# it says where, not why).
reason() { grep -E '^\s*error: \S' "$1" | tail -1 | sed 's/^ *error: *//' | cut -c1-200; }

blocking=()      # what stops the input from moving
notes=()         # what the report should say besides
moved=no commit="" old_rev="" new_rev=""
testset_tsv=$work/testset.tsv sample_tsv=$work/sample.tsv
untranslated=$work/untranslated.txt users_untranslated=$work/users-untranslated.txt
: > "$testset_tsv"; : > "$sample_tsv"; : > "$untranslated"; : > "$users_untranslated"

lock_rev() { jq -r '.nodes["nixpkgs-r"].locked.rev' "$1/flake.lock"; }
lock_date() { jq -r '.nodes["nixpkgs-r"].locked.lastModified | todate' "$1/flake.lock"; }

finish() {
  step "Report"
  bash "$here/report.sh" "$report" "$work" "$day" "$old_rev" "$new_rev" "$moved" "$commit" \
    "$(printf '%s\n' "${blocking[@]}")" "$(printf '%s\n' "${notes[@]}")" "$wt"
  echo "report: $report"
  local title body
  if [ ${#blocking[@]} -gt 0 ]; then
    title="R weekly check: something failed"
    body="Nothing moved. ${blocking[0]}. Report: r-env-weekly/$day.md"
  elif [ "$moved" = yes ]; then
    title="R weekly check: a new R snapshot is ready"
    body="Branch $branch has nixpkgs-r ${new_rev:0:7} ($commit). Report: r-env-weekly/$day.md"
  else
    title="R weekly check: nothing new"
    body="No newer nixpkgs than ${old_rev:0:7}; the tests passed. Report: r-env-weekly/$day.md"
  fi
  notify-send --app-name="Gimbal OS" "$title" "$body" 2>/dev/null || true
  echo "$title: $body"
}

# ---------------------------------------------------------------- worktree
step "A worktree of main on $branch"
git -C "$repo" worktree remove --force "$wt" 2>/dev/null
git -C "$repo" worktree prune
if ! git -C "$repo" worktree add -f -B "$branch" "$wt" main; then
  blocking+=("the worktree couldn't be made")
  finish; exit 1
fi
old_rev=$(lock_rev "$wt")
echo "main has nixpkgs-r $old_rev ($(lock_date "$wt"))"

step "Gimbal's R on the current snapshot (for comparisons)"
G_old=$(cd "$wt" && nixq build --no-link --print-out-paths '.#gimbal-r' 2>>"$work/build-old.log" | tail -1)
echo "current: ${G_old:-none}"

# ---------------------------------------------------------------- bump
step "Move nixpkgs-r"
if [ -n "$to" ]; then
  (cd "$wt" && nixq flake lock --override-input nixpkgs-r "github:NixOS/nixpkgs/$to") || blocking+=("nixpkgs-r couldn't be moved to $to")
else
  (cd "$wt" && nixq flake update nixpkgs-r) || blocking+=("nixpkgs-r couldn't be updated")
fi
new_rev=$(lock_rev "$wt")
echo "nixpkgs-r: $old_rev -> $new_rev ($(lock_date "$wt"))"
git -C "$wt" diff --stat -- flake.lock
changed=$(git -C "$wt" diff --name-only | tr '\n' ' ')
[ -z "$changed" ] || [ "$changed" = "flake.lock " ] || blocking+=("the update changed more than flake.lock: $changed")

if [ "$break_it" = 1 ]; then
  step "Breaking the build on purpose (--break)"
  printf '\n  # --break: the weekly check must stop here.\n  throw "the weekly check was asked to break the build"\n' >> "$wt/packages/gimbal-r/default.nix"
  notes+=("This run broke the build on purpose (--break), to check it stops.")
fi

# ---------------------------------------------------------------- build
step "Build Gimbal's R and its checks"
G=""
if [ ${#blocking[@]} -eq 0 ]; then
  G=$(cd "$wt" && nixq build --no-link --print-out-paths '.#gimbal-r' 2>"$work/build.log" | tail -1)
  if [ -z "$G" ]; then
    blocking+=("Gimbal's R didn't build on the new snapshot: $(reason "$work/build.log")")
  else
    echo "built: $G"
    if ! (cd "$wt" && nixq build --no-link -L '.#checks.x86_64-linux.r-recipe' '.#checks.x86_64-linux.gimbalr') > "$work/checks.log" 2>&1; then
      blocking+=("checks.r-recipe or checks.gimbalr failed: $(reason "$work/checks.log")")
    else
      echo "checks pass"
    fi
  fi
fi
if [ -z "$G" ]; then
  finish; exit 1
fi

# ---------------------------------------------------------------- sysreqs
step "System requirements: what CRAN asks for, what Gimbal translates"
H=$work/home-sysreqs; mkdir -p "$H"
if ! HOME=$H XDG_CACHE_HOME=$H/.cache "$G/bin/Rscript" "$here/sysreqs.R" "$untranslated" > "$work/sysreqs.log" 2>&1; then
  notes+=("pak's system-requirements database couldn't be read; see sysreqs.log.")
fi
tail -3 "$work/sysreqs.log"
f="$HOME/.local/state/gimbal-r/untranslated"
[ -f "$f" ] && cut -f2,3 "$f" | sort -u > "$users_untranslated"

# ---------------------------------------------------------------- tests
step "The test set and this week's CRAN updates, in a scratch HOME"
H=$work/home; mkdir -p "$H"
env HOME="$H" XDG_CONFIG_HOME="$H/.config" XDG_CACHE_HOME="$H/.cache" XDG_STATE_HOME="$H/.local/state" \
  nice -n 10 "$G/bin/Rscript" "$here/testset.R" "$testset_tsv" "$sample_tsv" "$quick" > "$work/testset.log" 2>&1
tail -5 "$work/testset.log"
while IFS=$'\t' read -r p result secs why; do
  [ "$result" = installed ] || blocking+=("$p didn't install ($why)")
done < "$testset_tsv"

step "Compiled packages record only the profile's path"
patchelf=$(nixq build --no-link --print-out-paths "github:NixOS/nixpkgs/$new_rev#patchelf" 2>/dev/null | tail -1)/bin/patchelf
bad=0 n=0
while IFS= read -r so; do
  n=$((n + 1))
  rp=$("$patchelf" --print-rpath "$so" 2>/dev/null)
  rest=$(printf '%s' "$rp" | tr ':' '\n' | grep -v -x -e "$H/.local/state/gimbal-r/profile/lib" -e '$ORIGIN/../lib' -e '$ORIGIN' -e '' || true)
  if [ -n "$rest" ]; then bad=$((bad + 1)); echo "  $so: $rp"; fi
done < <(find "$H/R" -path '*/libs/*.so' 2>/dev/null)
echo "$n shared objects, $bad with other paths"
echo "$n $bad" > "$work/rpath.txt"
[ "$bad" -eq 0 ] || blocking+=("$bad compiled packages record paths other than the profile's")
[ "$n" -gt 0 ] || blocking+=("nothing was compiled, so the rpath check checked nothing")

step "A sample package that failed: again on the current snapshot"
if [ -n "$G_old" ]; then
  Hold=$work/home-old; mkdir -p "$Hold"
  while IFS=$'\t' read -r p result secs why; do
    [ "$result" = installed ] && continue
    if env HOME="$Hold" XDG_CONFIG_HOME="$Hold/.config" XDG_CACHE_HOME="$Hold/.cache" \
        "$G_old/bin/Rscript" -e "install.packages('$p'); if (!requireNamespace('$p', quietly = TRUE)) quit(status = 1)" \
        > "$work/old-$p.log" 2>&1; then
      blocking+=("$p installs on the current snapshot but not on the new one")
      printf '%s\tregression\n' "$p" >> "$work/sample-old.tsv"
    else
      printf '%s\tfails on the current snapshot too\n' "$p" >> "$work/sample-old.tsv"
    fi
  done < "$sample_tsv"
fi

# ---------------------------------------------------------------- propose
step "Propose"
if [ ${#blocking[@]} -gt 0 ]; then
  echo "something failed: the input doesn't move"
elif [ "$old_rev" = "$new_rev" ]; then
  echo "no newer snapshot: nothing to commit"
else
  git -C "$wt" add flake.lock
  if GIT_AUTHOR_NAME="Kyle Canady" GIT_AUTHOR_EMAIL="210591770+Kcanady21@users.noreply.github.com" \
     GIT_COMMITTER_NAME="Kyle Canady" GIT_COMMITTER_EMAIL="210591770+Kcanady21@users.noreply.github.com" \
     git -C "$wt" commit -q -m "R snapshot: nixpkgs-r ${old_rev:0:7} -> ${new_rev:0:7} (weekly check $day)

Proposed by checks/r-env-weekly/run.sh; nothing failed. Report:
gimbal-nix-prompts/r-env-weekly/$day.md"; then
    commit=$(git -C "$wt" rev-parse --short HEAD)
    moved=yes
    echo "committed $commit on $branch"
  else
    blocking+=("the commit didn't work")
  fi
fi
finish
[ ${#blocking[@]} -eq 0 ]
