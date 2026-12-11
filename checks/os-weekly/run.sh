#!/usr/bin/env bash
# The weekly Gimbal OS update. Kyle, Dec 10, 2026: "Everything is checked
# and updated at least once a week". Runs on Kyle's desktop from a systemd
# user timer (Fridays 03:00, or at the next start of his session), at low
# priority, a day before users' Saturday 06:00 update notification. When
# everything passes it publishes on its own (Kyle's choice):
#
#  1. a git worktree of origin/main on branch `os-weekly`: only what is
#     already published, never anyone's unpushed commits;
#  2. moves NixOS's package set (`nixpkgs`) to the newest nixos-26.11
#     channel release, with lib/nixpkgs-packages.nix's package list for it,
#     plus `nixpkgs-unstable` (Mesa, firmware), `home-manager` and
#     `nixos-hardware`; then every package gimbal-nix downloads from its
#     vendor by version (update-attrs.nix: Zen) with nix-update.
#     `nixpkgs-r` has its own weekly check; Gimbal's own apps and Mango
#     move with their own releases;
#  3. builds Kyle's system and a fresh install's (gimbal-vm), evaluates the
#     installer and runs every check in the flake. It stops if a kernel would
#     have to be compiled (cache.nixos.org doesn't have it yet);
#  4. commits, with a "What's new" section saying what moved;
#  5. pushes main and stable, refreshes the package cache and verifies it;
#  6. writes gimbal-nix-prompts/os-weekly/<date>.md and sends a notification.
#
# Anything failing: nothing is pushed, and the notification says why.
#
#   run.sh [--no-push] [--break] [--from REF]
#     --no-push  stop after the commit on `os-weekly` (tests)
#     --break    break the build on purpose (the run must stop there)
#     --from REF start from REF instead of origin/main; it must contain
#                origin/stable (for a change to this job that should ship
#                together with the update it makes)
set -uo pipefail
export LC_ALL=C.UTF-8
umask 022

here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
repo=$(cd -- "$here/../.." && pwd)
prompts=${GIMBAL_PROMPTS:-$(cd -- "$repo/../gimbal-nix-prompts" && pwd)}
state=${XDG_STATE_HOME:-$HOME/.local/state}/gimbal-os-weekly
wt=$state/worktree
day=$(date +%F)
# One folder and one report per run (a second run the same day keeps the first).
run_id=$(date +%F-%H%M)
work=/tmp/gimbal-os-weekly/$run_id
report=$prompts/os-weekly/$run_id.md
branch=os-weekly
channel=https://channels.nixos.org/nixos-26.11
key=${GIMBAL_CACHE_KEY:-$HOME/.local/share/gimbal-cache/gimbal-cache-2.sec}
pub=${key%.sec}.pub
cache_url=https://kcanady21.github.io/gimbal-cache
cache_repo=https://github.com/Kcanady21/gimbal-cache.git
push=1 break_it=0 from=origin/main
while [ $# -gt 0 ]; do
  case $1 in
    --no-push) push=0; shift ;;
    --break) break_it=1; shift ;;
    --from) from=$2; shift 2 ;;
    *) echo "run.sh: unknown option $1" >&2; exit 2 ;;
  esac
done

export GIT_AUTHOR_NAME="Kyle Canady" GIT_AUTHOR_EMAIL="210591770+Kcanady21@users.noreply.github.com"
export GIT_COMMITTER_NAME="$GIT_AUTHOR_NAME" GIT_COMMITTER_EMAIL="$GIT_AUTHOR_EMAIL"
export NIX_CONFIG="experimental-features = nix-command flakes"

mkdir -p "$state" "$prompts/os-weekly"
exec 9> "$state/lock"
flock -n 9 || { echo "run.sh: another weekly update is running" >&2; exit 1; }

mkdir -p /tmp/gimbal-os-weekly
for old in $(ls -1d /tmp/gimbal-os-weekly/*/ 2>/dev/null | sort | head -n -2); do
  [ "$old" = "$work/" ] && continue
  chmod -R u+w "$old" 2>/dev/null; rm -rf -- "$old"
done
chmod -R u+w "$work" 2>/dev/null; rm -rf -- "$work"
mkdir -p "$work"
log=$work/run.log
exec > >(tee -a "$log") 2>&1

step() { printf '\n== %s  %s\n' "$(date +%T)" "$*"; }
# Nix's reason: its last "error: …" line with words in it.
reason() { grep -E '^\s*error: \S' "$1" | tail -1 | sed 's/^ *error: *//' | cut -c1-200; }

blocking=()   # what stops the update
notes=()      # what the report should say besides
moved=()      # "what: old -> new", for the report and the commit
base="" stable="" commit="" pushed=no cache_commit=""

finish() {
  step "Report"
  {
    echo "# Weekly Gimbal OS update, $day"
    echo
    if [ ${#blocking[@]} -gt 0 ]; then
      echo "**Nothing was published.**"
      echo
      for b in "${blocking[@]}"; do echo "- $b"; done
    elif [ "$pushed" = yes ]; then
      echo "**Published:** gimbal-nix main = stable = \`$commit\` (was \`${stable:0:7}\`); package cache \`${cache_commit:-not refreshed}\`."
    elif [ -n "$commit" ]; then
      echo "**Committed, not pushed (--no-push):** \`$commit\` on \`$branch\`."
    else
      echo "**Nothing to publish this week.** No new releases upstream since stable \`${stable:0:7}\`. (This is about what Gimbal OS publishes, not about whether this computer is up to date.)"
    fi
    echo
    if [ ${#moved[@]} -gt 0 ]; then
      echo "## What moved"
      echo
      for m in "${moved[@]}"; do echo "- $m"; done
      echo
    fi
    if [ ${#notes[@]} -gt 0 ]; then
      echo "## Notes"
      echo
      for n in "${notes[@]}"; do echo "- $n"; done
      echo
    fi
    echo "Log: \`$log\`"
  } > "$report"
  echo "report: $report"
  # Titles say "publishing" so they can't be read as this computer's own
  # update status (Kyle, Dec 11, 2026: "nothing new" looked like "your
  # computer is up to date" while it was a release behind). A stop needs
  # Kyle, so it stays until it's dismissed.
  local title body urgency=normal
  if [ ${#blocking[@]} -gt 0 ]; then
    urgency=critical
    title="Gimbal OS publishing: stopped"
    body="Nothing was published. ${blocking[0]}. Report: os-weekly/$run_id.md"
  elif [ "$pushed" = yes ]; then
    title="Gimbal OS publishing: published"
    body="stable is $commit. ${#moved[@]} things moved. Report: os-weekly/$run_id.md"
  elif [ -n "$commit" ]; then
    title="Gimbal OS publishing: committed (not pushed)"
    body="$commit on $branch. Report: os-weekly/$run_id.md"
  else
    title="Gimbal OS publishing: nothing to publish"
    body="No new releases upstream since stable ${stable:0:7}. Report: os-weekly/$run_id.md"
  fi
  notify-send --app-name="Gimbal OS publishing" --urgency="$urgency" "$title" "$body" 2>/dev/null || true
  echo "$title: $body"
}
stop() { blocking+=("$1"); finish; exit 1; }

lock_rev() { jq -r --arg n "$2" '.nodes[$n].locked.rev' "$1/flake.lock"; }

# ---------------------------------------------------------------- worktree
step "A worktree of origin/main on $branch"
git -C "$repo" fetch -q origin || stop "git fetch failed"
stable=$(git -C "$repo" rev-parse origin/stable)
[ "$stable" = "$(git -C "$repo" rev-parse origin/main)" ] \
  || stop "origin main and stable differ, so a release is half done; try again after it"
base=$(git -C "$repo" rev-parse "$from") || stop "no such ref: $from"
git -C "$repo" merge-base --is-ancestor "$stable" "$base" \
  || stop "$from doesn't contain stable ($stable)"
git -C "$repo" worktree remove --force "$wt" 2>/dev/null
git -C "$repo" worktree prune
git -C "$repo" worktree add -q -f -B "$branch" "$wt" "$base" || stop "the worktree couldn't be made"
echo "base: $base"
# Stable as users have it, for comparing versions (a path without spaces).
mkdir -p "$work/old" && git -C "$repo" archive "$stable" | tar -x -C "$work/old"

# ---------------------------------------------------------------- inputs
step "NixOS's newest nixos-26.11 channel release"
loc=$(curl -fsSI "$channel" | awk 'tolower($1)=="location:" {print $2}' | tr -d '\r')
release=${loc##*/}
chan_rev=$(curl -fsSL "$loc/git-revision" 2>/dev/null)
[ -n "$release" ] && [ ${#chan_rev} -eq 40 ] || stop "couldn't read the nixos-26.11 channel"
echo "channel: $release ($chan_rev)"

step "Move nixpkgs, nixpkgs-unstable, home-manager, nixos-hardware"
inputs=(nixpkgs nixpkgs-unstable home-manager nixos-hardware)
declare -A before
for i in "${inputs[@]}"; do before[$i]=$(lock_rev "$wt" "$i"); done
(cd "$wt" && nix flake update "${inputs[@]}") > "$work/lock.log" 2>&1 \
  || stop "the inputs couldn't be updated: $(reason "$work/lock.log")"
new_nixpkgs=$(lock_rev "$wt" nixpkgs)
if [ "$new_nixpkgs" != "$chan_rev" ]; then
  # The branch and the channel move together; if they don't agree right
  # now, take the channel's release (it is what cache.nixos.org built).
  (cd "$wt" && nix flake lock --override-input nixpkgs "github:NixOS/nixpkgs/$chan_rev") >> "$work/lock.log" 2>&1 \
    || stop "nixpkgs couldn't be locked to the channel's $chan_rev"
  new_nixpkgs=$(lock_rev "$wt" nixpkgs)
  notes+=("nixos-26.11's branch head wasn't the channel release; locked to the channel's ${chan_rev:0:12}.")
fi
for i in "${inputs[@]}"; do
  a=${before[$i]} b=$(lock_rev "$wt" "$i")
  [ "$a" = "$b" ] || moved+=("$i: ${a:0:7} -> ${b:0:7}")
done

if [ "${before[nixpkgs]}" != "$new_nixpkgs" ]; then
  step "The NixOS package list for $release"
  f=$wt/lib/nixpkgs-packages.nix
  old_name=$(grep -oE 'name = "nixos-[^"]+"' "$f" | head -1 | cut -d'"' -f2)
  old_sha=$(grep -oE 'sha256 = "[0-9a-f]{64}"' "$f" | head -1 | cut -d'"' -f2)
  # The raw .br bytes, as nixpkgs' fetchurl gets them: the server says
  # "Content-Encoding: br", and Nix's own downloader would decode it.
  curl -fsSL -o "$work/packages.json.br" "$loc/packages.json.br" 2>"$work/packages.log"
  hex=$(nix hash file --type sha256 --base16 "$work/packages.json.br" 2>>"$work/packages.log")
  [ ${#hex} -eq 64 ] || stop "the package list for $release couldn't be downloaded"
  sed -i -e "s|name = \"$old_name\"|name = \"$release\"|" \
         -e "s|rev = \"${before[nixpkgs]}\"|rev = \"$new_nixpkgs\"|" \
         -e "s|sha256 = \"$old_sha\"|sha256 = \"$hex\"|" "$f"
  grep -q "$release" "$f" && grep -q "$new_nixpkgs" "$f" && grep -q "$hex" "$f" \
    || stop "lib/nixpkgs-packages.nix couldn't be rewritten"
fi

step "Packages gimbal-nix downloads from their vendors (nix-update)"
nu=$(nix build --no-link --print-out-paths "github:NixOS/nixpkgs/$new_nixpkgs#nix-update" 2>"$work/nix-update-build.log" | tail -1)
[ -x "$nu/bin/nix-update" ] || stop "nix-update couldn't be built"
for a in $(nix eval --impure --json --expr "builtins.attrNames (import $wt/checks/os-weekly/update-attrs.nix { })" | jq -r '.[]'); do
  v0=$(nix eval --impure --raw --expr "(import $wt/checks/os-weekly/update-attrs.nix { }).$a.version")
  if (cd "$wt" && "$nu/bin/nix-update" -f ./checks/os-weekly/update-attrs.nix "$a") > "$work/nix-update-$a.log" 2>&1; then
    v1=$(nix eval --impure --raw --expr "(import $wt/checks/os-weekly/update-attrs.nix { }).$a.version")
    [ "$v0" = "$v1" ] || moved+=("$a: $v0 -> $v1")
  else
    # One vendor's hiccup doesn't hold back NixOS's fixes: keep its version.
    git -C "$wt" checkout -q -- packages/
    notes+=("$a: nix-update failed ($(tail -1 "$work/nix-update-$a.log" | cut -c1-150)); kept $v0.")
  fi
done

if [ "$break_it" = 1 ]; then
  step "Breaking the build on purpose (--break)"
  echo 'throw "the weekly update was asked to break the build"' >> "$wt/packages/zen.nix"
  notes+=("This run broke the build on purpose (--break), to check it stops.")
fi

if git -C "$wt" diff --quiet; then
  step "Nothing new"
  finish; exit 0
fi
git -C "$wt" diff --stat

# ---------------------------------------------------------------- build
sys=(--no-link --no-write-lock-file --override-input gimbal "path:$wt"
     'path:/etc/nixos#nixosConfigurations.gimbal.config.system.build.toplevel')
step "The kernel guard: nothing may compile a kernel"
nix build --dry-run "${sys[@]}" > "$work/dry-desktop.log" 2>&1 \
  || stop "Kyle's system didn't evaluate: $(reason "$work/dry-desktop.log")"
(cd "$wt" && nix build --dry-run --no-link '.#nixosConfigurations.gimbal-vm.config.system.build.toplevel') > "$work/dry-vm.log" 2>&1 \
  || stop "a fresh install (gimbal-vm) didn't evaluate: $(reason "$work/dry-vm.log")"
# The kernel itself is "<hash>-linux-<version>.drv"; its modules, headers
# and the boot image (initrd-linux-…) are cheap to build.
k=$(grep -hoE -- '/[a-z0-9]{32}-linux-[0-9][0-9.]*(-rc[0-9]+)?\.drv' "$work/dry-desktop.log" "$work/dry-vm.log" | sed 's|.*/[a-z0-9]\{32\}-||' | sort -u | tr '\n' ' ')
[ -z "$k" ] || stop "this update would compile a kernel ($k): cache.nixos.org doesn't have it yet"
size=$(grep -hoE 'will be fetched \([^)]*\)' "$work/dry-desktop.log" | head -1)
[ -n "$size" ] && notes+=("On Kyle's desktop the update fetches: ${size#will be fetched }.")

step "Build Kyle's system"
nice -n 19 nix build -L "${sys[@]}" > "$work/build-desktop.log" 2>&1 \
  || stop "Kyle's system didn't build: $(reason "$work/build-desktop.log")"
step "Build a fresh install (gimbal-vm)"
(cd "$wt" && nice -n 19 nix build -L --no-link '.#nixosConfigurations.gimbal-vm.config.system.build.toplevel') > "$work/build-vm.log" 2>&1 \
  || stop "a fresh install (gimbal-vm) didn't build: $(reason "$work/build-vm.log")"
step "Every check in the flake"
checks=$(cd "$wt" && nix eval --json '.#checks.x86_64-linux' --apply builtins.attrNames | jq -r '.[]')
for c in $checks; do
  if (cd "$wt" && nice -n 19 nix build -L --no-link ".#checks.x86_64-linux.$c") > "$work/check-$c.log" 2>&1; then
    echo "check $c: passed"
  else
    blocking+=("check $c failed: $(reason "$work/check-$c.log")")
  fi
done
[ ${#blocking[@]} -eq 0 ] || { finish; exit 1; }

# ---------------------------------------------------------------- versions
step "What changed, in plain words"
versions() {
  nix eval --impure --json --expr "
    let f = builtins.getFlake \"path:$1\";
        c = f.nixosConfigurations.gimbal-vm.config;
        pkgs = import f.inputs.nixpkgs { system = \"x86_64-linux\"; config.allowUnfree = true; };
        zen = pkgs.callPackage (f + \"/packages/zen.nix\") { };
    in {
      Linux = c.boot.kernelPackages.kernel.version;
      Mesa = c.hardware.graphics.package.version;
      PipeWire = c.services.pipewire.package.version;
      systemd = c.systemd.package.version;
      Zen = zen.version;
    }" 2>>"$work/versions.log"
}
old_v=$(versions "$work/old") new_v=$(versions "$wt")
[ -n "$old_v" ] || { old_v="{}"; notes+=("The versions before couldn't be read; see versions.log."); }
[ -n "$new_v" ] || { new_v="{}"; notes+=("The new versions couldn't be read; see versions.log."); }
release_old=$(grep -oE 'name = "nixos-[^"]+"' "$work/old/lib/nixpkgs-packages.nix" | cut -d'"' -f2)
pretty() { sed -E 's/^nixos-//; s/beta([0-9]+)\..*/ beta \1/; s/^([0-9]+\.[0-9]+)\.([0-9]+)\..*/\1.\2/'; }
rel_new=$(printf '%s' "$release" | pretty) rel_old=$(printf '%s' "$release_old" | pretty)
changes=$(jq -rn --argjson a "$old_v" --argjson b "$new_v" '
  [ ($b | keys_unsorted[]) as $k | select($a[$k] != null and $a[$k] != $b[$k])
    | "**\($k) \($b[$k])** (was \($a[$k]))" ] | join(", ")')
python3 -I - "$wt/CHANGELOG.md" "$day" "$rel_new" "$rel_old" "$changes" "${stable:0:7}" <<'EOF'
import sys, datetime, re
path, day, rel_new, rel_old, changes, base = sys.argv[1:]
d = datetime.date.fromisoformat(day)
title = f"## {d:%b} {d.day}, {d.year} · Weekly updates"
text = open(path).read()
head, sep, rest = text.partition("\n## ")
rest = "## " + rest
# The section below gets the commit that shipped it, if it has none yet.
first, _, after = rest.partition("\n")
body_start = after.lstrip("\n")
if not body_start.startswith("Gimbal OS "):
    rest = f"{first}\n\nGimbal OS {base}.\n\n{body_start}"
bullets = []
import textwrap
wrap = lambda line: "\n  ".join(textwrap.wrap(line, 74))
if rel_new != rel_old:
    bullets.append(wrap(f"- **NixOS {rel_new}** (was {rel_old}): the latest bug and security fixes for the whole system."))
else:
    bullets.append("- **Bug and security fixes** for the whole system from NixOS.")
if changes:
    bullets.append(wrap(f"- New versions: {changes}."))
section = title + "\n\n" + "\n".join(bullets) + "\n\n"
open(path, "w").write(head + "\n" + section + rest)
EOF
[ "$rel_new" != "$rel_old" ] && moved+=("NixOS $rel_old -> $rel_new")
echo "versions before: $old_v"
echo "versions after:  $new_v"

# ---------------------------------------------------------------- commit
step "Commit"
summary="NixOS $rel_new"
[ -n "$changes" ] && summary="$summary, $(printf '%s' "$changes" | sed -E 's/\*\*//g; s/ \(was [^)]*\)//g')"
git -C "$wt" add -A
git -C "$wt" commit -q -F - <<EOF || stop "the commit didn't work"
Weekly update: $(printf '%s' "$summary" | cut -c1-58)

checks/os-weekly/run.sh, $day. Built Kyle's system and gimbal-vm, every
flake check passed, no kernel to compile.

$(printf '%s\n' "${moved[@]}")
EOF
commit=$(git -C "$wt" rev-parse --short HEAD)
echo "committed $commit"
(cd "$wt" && nix eval --raw '.#nixosConfigurations.gimbal-installer.config.system.build.toplevel.drvPath') > "$work/installer.log" 2>&1 \
  || stop "the installer didn't evaluate: $(reason "$work/installer.log")"

if [ "$push" = 0 ]; then
  finish; exit 0
fi

# ---------------------------------------------------------------- publish
step "Push main and stable"
git -C "$repo" fetch -q origin
[ "$(git -C "$repo" rev-parse origin/stable)" = "$stable" ] \
  || stop "stable moved while this ran ($commit not pushed); next week's run picks it up"
git -C "$wt" push -q origin "HEAD:refs/heads/main" "HEAD:refs/heads/stable" > "$work/push.log" 2>&1 \
  || stop "the push failed: $(tail -1 "$work/push.log")"
pushed=yes
echo "pushed $commit to main and stable"

step "Refresh the package cache"
E=$work/export OUT=$work/cache P=$work/cache-publish
mkdir -p "$E" && git -C "$wt" archive HEAD | tar -x -C "$E"
if ! nice -n 19 bash "$E/cache/build-cache.sh" "$key" "$OUT" > "$work/cache.log" 2>&1; then
  notes+=("The package cache wasn't refreshed (build-cache.sh: $(tail -1 "$work/cache.log" | cut -c1-150)); updates compile Gimbal's apps until it is.")
  finish; exit 1
fi
if grep -rqF "$(cut -d: -f2 "$key")" "$OUT"; then
  notes+=("The package cache was NOT published: the signing secret appeared in its output.")
  finish; exit 1
fi
find "$OUT" -type d -empty -delete
rm -rf "$P" && git init -q -b main "$P" && cp -a "$OUT"/. "$P"/
git -C "$P" add -A && git -C "$P" commit -q -m "Gimbal package cache for gimbal-nix $commit"
if git -C "$P" push -q -f "$cache_repo" main > "$work/cache-push.log" 2>&1; then
  cache_commit=$(git -C "$P" rev-parse --short HEAD)
  echo "cache published: $cache_commit; waiting for Pages"
  ok=no
  for _ in $(seq 1 20); do
    sleep 30
    if nix store verify --no-contents --option narinfo-cache-negative-ttl 0 --store "$cache_url" \
        --trusted-public-keys "$(cat "$pub")" $(cat "$OUT/paths.txt") > "$work/cache-verify.log" 2>&1; then
      ok=yes; break
    fi
  done
  [ "$ok" = yes ] && echo "cache verified" \
    || notes+=("The package cache was pushed ($cache_commit) but didn't verify within 10 minutes; see cache-verify.log.")
else
  notes+=("The package cache push failed: $(tail -1 "$work/cache-push.log")")
fi
rm -rf "$P" "$E"

finish
