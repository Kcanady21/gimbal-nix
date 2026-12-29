#!/usr/bin/env bash
# The Gimbal OS publishing job. It has exactly two triggers (Kyle, Dec 13,
# 2026: "Check when user manually clicks update or once a week. Checking
# hourly is not necessary or wanted"): Gimbal Manager's Check for updates
# starts it at that moment on computers that have it installed (today, Kyle's
# desktop, through install.sh), or gimbal-os-weekly.timer starts it Fridays
# 03:00 (or at the next start of the session). Nothing else starts it; the
# timer stays as the floor when nobody clicks. It runs at low priority, a day
# before users' Saturday 06:00 update notification. When everything passes it
# publishes on its own (Kyle's choice):
#
#  1. a git worktree of origin/main on branch `os-weekly`: only what is
#     already published, never anyone's unpushed commits;
#  2. moves NixOS's package set (`nixpkgs`) to the newest nixos-26.11
#     channel release, with lib/nixpkgs-packages.nix's package list for it,
#     plus `nixpkgs-unstable` (firmware, and M41's "Most up to date"
#     apps, with the search list's rolling versions), `home-manager` and
#     `nixos-hardware`; then every package gimbal-nix downloads from its
#     vendor by version (update-attrs.nix: Zen) with nix-update.
#     `nixpkgs-r` has its own weekly check; Gimbal's own apps and Mango
#     move with their own releases;
#  2b. HANDOFF-21: Noctalia and its login screen, Tailscale, Docker and
#     (HANDOFF-28) Mesa follow unstable, each group through its own copy of it
#     (`nixpkgs-noctalia`, `nixpkgs-tailscale`, `nixpkgs-docker`,
#     `nixpkgs-mesa`). Each group moves to nixpkgs-unstable's new revision
#     only when its packages come from NixOS's cache (never built here) and
#     its checks pass (checks/rolling/, flake checks named rolling-<group>*).
#     A release that fails is held back: the group stays on the last revision
#     that passed, the report says why, and the rest of the update still
#     publishes. A change in unstable's copy of a group's NixOS module stops
#     the update (rolling-<group>-modules: Kyle decides about importing it);
#  3. builds Kyle's system and a fresh install's (gimbal-vm), evaluates the
#     installer and runs every check in the flake. It stops if a kernel would
#     have to be compiled (cache.nixos.org doesn't have it yet);
#  4. commits, with a "What's new" section saying what moved;
#  5. pushes main and stable, refreshes the package cache and verifies it;
#  6. writes gimbal-nix-prompts/os-weekly/<date>.md and sends a notification.
#     The report also lists the core desktop packages behind their
#     developer's newest release (watch.nix, behind.py) and what following
#     unstable adds to the download for Noctalia and the login screen. The
#     list is made beside the job (behind.sh), so a source that doesn't
#     answer never delays publishing (HANDOFF-27).
#  7. HANDOFF-24: writes a small machine-readable status file at every step
#     (~/.local/state/gimbal-os-weekly/status.json: state, what moved, what
#     was held back and why, the published rev), so Gimbal Manager's Library
#     row can show what the check is doing while it runs. A nothing-new run
#     writes its result before the report's last steps, so the row answers in
#     seconds while the job finishes (HANDOFF-24 r1 F1). A published run's
#     notification has "Open Library": clicking it opens Gimbal Manager there.
#
# Anything failing: nothing is pushed, and the notification says why. The
# same result twice notifies once; the Library row says it the second time.
# A held-back group is only tried again when NixOS has a newer candidate
# than the one that failed. One simple rule, offline (HANDOFF-24 r1 F2):
# nixos-unstable's channel only moves forward, so a different unstable
# revision from the one that failed is a newer candidate; the same revision
# stays held. Only a failed rolling-<group>* check records the failed
# revision ($state/held-<group>.json) (HANDOFF-24 r1 F3), so clicking twice
# doesn't rerun the same VM test (HANDOFF-24 T3).
#
#   run.sh [--no-push] [--break] [--fail-rolling GROUP] [--from REF]
#     --no-push  stop after the commit on `os-weekly` (tests)
#     --break    break the build on purpose (the run must stop there)
#     --fail-rolling GROUP  run that rolling group's checks, then fail them
#                on purpose (the group must stay where it was and the rest
#                go on; tests)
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
# M41: the rolling branch's channel, for the search list's `latest` versions.
unstable_channel=https://channels.nixos.org/nixos-unstable
key=${GIMBAL_CACHE_KEY:-$HOME/.local/share/gimbal-cache/gimbal-cache-2.sec}
pub=${key%.sec}.pub
cache_url=https://kcanady21.github.io/gimbal-cache
cache_repo=https://github.com/Kcanady21/gimbal-cache.git
push=1 break_it=0 from=origin/main fail_rolling=""
while [ $# -gt 0 ]; do
  case $1 in
    --no-push) push=0; shift ;;
    --break) break_it=1; shift ;;
    --fail-rolling) fail_rolling=$2; shift 2 ;;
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

# HANDOFF-24 T1: the job's status for Gimbal Manager's Library row, written
# at every step (~/.local/state/gimbal-os-weekly/status.json). States:
# checking, testing, nothing-new, published, committed (not pushed) or
# failed, with what moved, what's being tested, what was held back and why,
# and the published rev. Plain words only: Gimbal Manager shows them as they
# are, so they never say "nixpkgs", "unstable" or "revision".
status_file=$state/status.json
status_state=checking status_rev="" status_why=""
status_moved=() status_vendor=() status_testing=() status_held=()
json_list() { # plain words, one per argument -> a JSON array
  [ $# -gt 0 ] || { printf '[]'; return; }
  printf '%s\n' "$@" | jq -R . | jq -s -c .
}
json_held() { # stdin: "what<TAB>why" lines -> [{"what":…,"why":…}]
  jq -R -s -c 'split("\n") | map(select(length > 0) | split("\t")
    | {what: .[0], why: (.[1] // "")})'
}
status_write() {
  local tmp=$status_file.tmp held
  held=$(printf '%s\n' ${status_held[@]+"${status_held[@]}"} | json_held)
  jq -n --arg state "$status_state" --argjson at "$(date +%s)" --arg run "$run_id" \
    --argjson moved "$(json_list ${status_moved[@]+"${status_moved[@]}"})" \
    --argjson testing "$(json_list ${status_testing[@]+"${status_testing[@]}"})" \
    --argjson held "$held" \
    --arg rev "$status_rev" --arg why "$status_why" \
    '{state:$state, at:$at, run:$run, moved:$moved, testing:$testing, held:$held, rev:$rev, why:$why}' \
    > "$tmp" && mv -- "$tmp" "$status_file"
}
# The Library row shows the job from the moment it starts.
status_write

# HANDOFF-24 T1: a published run's notification has "Open Library"; clicking
# it opens Gimbal Manager there. The helper waits on the notification in its
# own transient unit, so this job isn't held open by waiting.
gm=$(command -v gimbal-manager || true)
notify_helper=$state/notify-published.sh
cat > "$notify_helper" <<'EOF'
#!/usr/bin/env bash
# The publishing job's notification's answer; "Open Library" opens Gimbal
# Manager on the Library tab. Gives up after a day (a daemon that never
# answers).
set -u
title=$1 body=$2
action=$(timeout 86400 notify-send --app-name="Gimbal OS publishing" \
  --urgency=normal --hint=desktop-entry:s:gimbal-manager \
  "--action=library=Open Library" --wait "$title" "$body")
if [ "$action" = library ]; then
  exec ${GIMBAL_MANAGER_BIN:-gimbal-manager} --library
fi
EOF
chmod +x "$notify_helper"
export GIMBAL_MANAGER_BIN="${gm:-gimbal-manager}"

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
# A check's reason: the last "FAIL: …" line its test printed (checks/rolling/),
# else Nix's.
check_reason() {
  local r
  r=$(grep -oE 'FAIL: .*' "$1" | tail -1 | sed 's/^FAIL: *//' | cut -c1-240)
  [ -n "$r" ] && printf '%s' "$r" || reason "$1"
}
# "nixos-26.11.2320.abc…" -> "26.11.2320" (the report and the status file's
# plain words).
pretty() { sed -E 's/^nixos-//; s/beta([0-9]+)\..*/ beta \1/; s/^([0-9]+\.[0-9]+)\.([0-9]+)\..*/\1.\2/'; }

blocking=()   # what stops the update
notes=()      # what the report should say besides
moved=()      # "what: old -> new", for the report and the commit
base="" stable="" commit="" pushed=no cache_commit=""

# behind_start and behind_wait: the "behind upstream" list, made beside this.
. "$here/behind.sh"

finish() {
  behind_wait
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
    if [ -s "$work/rolling-cost.md" ]; then
      cat "$work/rolling-cost.md"
      echo
    fi
    if [ -s "$work/behind.md" ]; then
      cat "$work/behind.md"
      echo
    fi
    echo "Log: \`$log\`"
  } > "$report"
  echo "report: $report"
  # HANDOFF-24 T1: what the Library row shows for this result.
  if [ ${#blocking[@]} -gt 0 ]; then
    status_state=failed status_why=${blocking[0]}
  elif [ "$pushed" = yes ]; then
    status_state=published status_rev=$commit
  elif [ -n "$commit" ]; then
    status_state=committed status_rev=$commit
  else
    status_state=nothing-new
  fi
  status_write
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
  # HANDOFF-24 T3: one notification per result. A second click with the same
  # result says it on the Library row (the status file), not again here. The
  # report's path isn't part of the fingerprint.
  local sig last
  sig=$(printf '%s\n' "$title" "${blocking[*]-}" "$commit" "$stable" | sha256sum | cut -d' ' -f1)
  last=$(cat "$state/last-notify" 2>/dev/null || true)
  if [ "$sig" = "$last" ]; then
    echo "the same result as last time; the Library row says it (no new notification)"
  elif [ "$pushed" = yes ] && command -v systemd-run >/dev/null 2>&1; then
    # A published run's notification has "Open Library": clicking it opens
    # Gimbal Manager there. A transient unit waits for the answer without
    # holding this job open.
    systemd-run --user --collect --quiet --unit="gimbal-os-weekly-notify-$run_id" \
      -- "$notify_helper" "$title" "$body" >/dev/null 2>&1 \
      || notify-send --app-name="Gimbal OS publishing" --urgency="$urgency" "$title" "$body" 2>/dev/null || true
    printf '%s\n' "$sig" > "$state/last-notify"
  else
    notify-send --app-name="Gimbal OS publishing" --urgency="$urgency" "$title" "$body" 2>/dev/null || true
    printf '%s\n' "$sig" > "$state/last-notify"
  fi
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

step "NixOS's newest nixos-unstable channel release"
uloc=$(curl -fsSI "$unstable_channel" | awk 'tolower($1)=="location:" {print $2}' | tr -d '\r')
urelease=${uloc##*/}
uchan_rev=$(curl -fsSL "$uloc/git-revision" 2>/dev/null)
[ -n "$urelease" ] && [ ${#uchan_rev} -eq 40 ] || stop "couldn't read the nixos-unstable channel"
echo "unstable channel: $urelease ($uchan_rev)"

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
# M41: nixpkgs-unstable is the channel's release too, so its package list
# exists for the search list's `latest` versions.
if [ "$(lock_rev "$wt" nixpkgs-unstable)" != "$uchan_rev" ]; then
  (cd "$wt" && nix flake lock --override-input nixpkgs-unstable "github:NixOS/nixpkgs/$uchan_rev") >> "$work/lock.log" 2>&1 \
    || stop "nixpkgs-unstable couldn't be locked to the channel's $uchan_rev"
fi
for i in "${inputs[@]}"; do
  a=${before[$i]} b=$(lock_rev "$wt" "$i")
  [ "$a" = "$b" ] || moved+=("$i: ${a:0:7} -> ${b:0:7}")
  # HANDOFF-24: the status file's plain names for the Library row (never
  # "nixpkgs").
  case $i in
    nixpkgs) [ "$a" != "$b" ] && status_moved+=("NixOS $(printf '%s' "$release" | pretty)") ;;
    nixpkgs-unstable) [ "$a" != "$b" ] && status_moved+=("device firmware") ;;
    home-manager) [ "$a" != "$b" ] && status_moved+=("desktop settings") ;;
    nixos-hardware) [ "$a" != "$b" ] && status_moved+=("hardware support") ;;
  esac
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

new_unstable=$(lock_rev "$wt" nixpkgs-unstable)
if [ "${before[nixpkgs-unstable]}" != "$new_unstable" ]; then
  # M41: the rolling versions search shows ("Most up to date").
  step "The rolling package list for $urelease"
  f=$wt/lib/nixpkgs-packages.nix
  old_name=$(grep -oE 'name = "nixos-[^"]+"' "$f" | sed -n 2p | cut -d'"' -f2)
  old_sha=$(grep -oE 'sha256 = "[0-9a-f]{64}"' "$f" | sed -n 2p | cut -d'"' -f2)
  curl -fsSL -o "$work/latest-packages.json.br" "$uloc/packages.json.br" 2>"$work/latest-packages.log"
  hex=$(nix hash file --type sha256 --base16 "$work/latest-packages.json.br" 2>>"$work/latest-packages.log")
  [ ${#hex} -eq 64 ] || stop "the rolling package list for $urelease couldn't be downloaded"
  sed -i -e "s|name = \"$old_name\"|name = \"$urelease\"|" \
         -e "s|rev = \"${before[nixpkgs-unstable]}\"|rev = \"$new_unstable\"|" \
         -e "s|sha256 = \"$old_sha\"|sha256 = \"$hex\"|" "$f"
  grep -q "$urelease" "$f" && grep -q "$new_unstable" "$f" && grep -q "$hex" "$f" \
    || stop "lib/nixpkgs-packages.nix's rolling list couldn't be rewritten"
fi

step "Packages gimbal-nix downloads from their vendors (nix-update)"
# HANDOFF-24: plain names for the status file's moved list and testing list.
declare -A vendor_name=([zen]="Zen")
nu=$(nix build --no-link --print-out-paths "github:NixOS/nixpkgs/$new_nixpkgs#nix-update" 2>"$work/nix-update-build.log" | tail -1)
[ -x "$nu/bin/nix-update" ] || stop "nix-update couldn't be built"
for a in $(nix eval --impure --json --expr "builtins.attrNames (import $wt/checks/os-weekly/update-attrs.nix { })" | jq -r '.[]'); do
  v0=$(nix eval --impure --raw --expr "(import $wt/checks/os-weekly/update-attrs.nix { }).$a.version")
  if (cd "$wt" && "$nu/bin/nix-update" -f ./checks/os-weekly/update-attrs.nix "$a") > "$work/nix-update-$a.log" 2>&1; then
    v1=$(nix eval --impure --raw --expr "(import $wt/checks/os-weekly/update-attrs.nix { }).$a.version")
    if [ "$v0" != "$v1" ]; then
      moved+=("$a: $v0 -> $v1")
      # shellcheck disable=SC2153
      status_moved+=("${vendor_name[$a]:-$a} $v1")
      # shellcheck disable=SC2153
      status_vendor+=("${vendor_name[$a]:-$a} $v1")
    fi
  else
    # One vendor's hiccup doesn't hold back NixOS's fixes: keep its version.
    git -C "$wt" checkout -q -- packages/
    notes+=("$a: nix-update failed ($(tail -1 "$work/nix-update-$a.log" | cut -c1-150)); kept $v0.")
  fi
done

# ---------------------------------------------------------------- rolling
# HANDOFF-21 (D19): each group moves to nixpkgs-unstable's new revision only
# when its packages come from NixOS's cache and its checks pass.
# Mesa first: Noctalia's check draws with it, so a Mesa that breaks the
# desktop is held back itself before Noctalia is tried.
rolling_groups=(mesa noctalia tailscale docker)
declare -A rolling_attrs=([mesa]="mesa" [noctalia]="noctalia noctalia-greeter" [tailscale]="tailscale" [docker]="docker")
declare -A rolling_name=([mesa]="Mesa" [noctalia]="Noctalia" [tailscale]="Tailscale" [docker]="Docker")
declare -A rolling_name_of=([mesa]="Mesa" [noctalia]="Noctalia" [noctalia-greeter]="the login screen" [tailscale]="Tailscale" [docker]="Docker")
# What moves with a group without being named: it has to be in the cache too.
declare -A rolling_with=([mesa]="pkgsi686Linux.mesa intel-media-driver intel-vaapi-driver")
unstable_rev=$(lock_rev "$wt" nixpkgs-unstable)
pkg_versions() {  # rev attrs... -> "Noctalia 5.7.0 and the login screen 1.7.2"
  local rev=$1 out="" a v; shift
  for a in "$@"; do
    v=$(nix eval --raw "github:NixOS/nixpkgs/$rev#$a.version" 2>/dev/null || echo "?")
    out+="${out:+ and }${rolling_name_of[$a]} $v"
  done
  printf '%s' "$out"
}
pkg_version_list() {  # rev attrs... -> one "name version" line per attribute
  local rev=$1 a v; shift
  for a in "$@"; do
    v=$(nix eval --raw "github:NixOS/nixpkgs/$rev#$a.version" 2>/dev/null || echo "?")
    printf '%s %s\n' "${rolling_name_of[$a]}" "$v"
  done
}
group_checks() {  # the flake's checks for a group: rolling-<group> and rolling-<group>-*
  (cd "$wt" && nix eval --json '.#checks.x86_64-linux' --apply builtins.attrNames 2>/dev/null) \
    | jq -r --arg g "$1" '.[] | select(. == "rolling-\($g)" or startswith("rolling-\($g)-"))'
}
# HANDOFF-24 T3: a held-back group is only tried again when NixOS has a
# newer candidate than the one that failed. The failed revision is kept
# ($state/held-<group>.json), so pressing Check for updates twice doesn't
# rerun the same failing VM test.
# HANDOFF-24 r1 F2: one simple rule, offline — nixos-unstable's channel only
# moves forward, so a different unstable revision from the one that failed
# is a newer candidate; the same revision stays held. No network call.
newer_candidate() { [ "$1" != "$2" ]; } # failed_rev candidate -> newer?
declare -A group_skip=()  # g -> "same": keep the hold; unset: try it
for g in "${rolling_groups[@]}"; do
  old=$(lock_rev "$wt" "nixpkgs-$g")
  [ "$old" = "$unstable_rev" ] && continue
  hf=$state/held-$g.json
  [ -f "$hf" ] || continue
  failed_rev=$(jq -r '.revision // ""' "$hf" 2>/dev/null)
  if newer_candidate "$failed_rev" "$unstable_rev"; then
    group_skip[$g]=retry
    echo "$g: NixOS has a newer candidate than the one that failed; trying it again"
  else
    group_skip[$g]=same
  fi
done
# HANDOFF-24 T1: something moved (or a rolling group is behind): the Library
# row says what's being tested while the builds and checks run.
status_testing=()
[ "${before[nixpkgs]}" != "$new_nixpkgs" ] && status_testing+=("NixOS $(printf '%s' "$release" | pretty)")
for v in ${status_vendor[@]+"${status_vendor[@]}"}; do status_testing+=("$v"); done
for g in "${rolling_groups[@]}"; do
  old=$(lock_rev "$wt" "nixpkgs-$g")
  [ "$old" = "$unstable_rev" ] && continue
  case ${group_skip[$g]-} in
    same) continue ;;
  esac
  while IFS= read -r line; do
    [ -n "$line" ] && status_testing+=("$line")
  done < <(pkg_version_list "$unstable_rev" ${rolling_attrs[$g]})
done
if [ ${#moved[@]} -gt 0 ] || [ ${#status_testing[@]} -gt 0 ]; then
  status_state=testing
  status_write
fi
for g in "${rolling_groups[@]}"; do
  in=nixpkgs-$g
  old=$(lock_rev "$wt" "$in")
  hf=$state/held-$g.json
  if [ "$old" = "$unstable_rev" ]; then
    echo "$g: already on unstable ${unstable_rev:0:7}"
    rm -f "$hf"
    continue
  fi
  step "${rolling_name[$g]}: unstable ${old:0:7} -> ${unstable_rev:0:7}"
  # shellcheck disable=SC2086
  was=$(pkg_versions "$old" ${rolling_attrs[$g]})
  # shellcheck disable=SC2086
  now=$(pkg_versions "$unstable_rev" ${rolling_attrs[$g]})
  echo "$was -> $now"
  cp "$wt/flake.lock" "$work/flake.lock.before-$g"
  # HANDOFF-24 r1 F3: what kind of failure held the group back. Only "check"
  # (a failed rolling-<group>* check) is a verdict on the version and records
  # the revision; a lock or fetch failure is a network or cache problem.
  held="" what="" held_kind=""
  # HANDOFF-24 T3: the candidate that failed before isn't tested again: the
  # group stays held and the row says why.
  case ${group_skip[$g]-} in
    same)
      held=$(jq -r '.why // "held back"' "$hf" 2>/dev/null)
      what=$(jq -r '.what // ""' "$hf" 2>/dev/null)
      [ -n "$what" ] || what=$now
      echo "${rolling_name[$g]}: NixOS has no newer candidate than the one that failed; staying held back"
      ;;
  esac
  if [ -z "$held" ]; then
    if ! (cd "$wt" && nix flake lock --override-input "$in" "github:NixOS/nixpkgs/$unstable_rev") > "$work/rolling-$g.log" 2>&1; then
      held="the lock couldn't be moved ($(reason "$work/rolling-$g.log"))"
      held_kind=network
    fi
  fi
  # NixOS's cache, never a local build (--max-jobs 0): a fetch that fails
  # counts as a failure.
  if [ -z "$held" ]; then
    refs=()
    for a in ${rolling_attrs[$g]} ${rolling_with[$g]-}; do refs+=("github:NixOS/nixpkgs/$unstable_rev#$a"); done
    nice -n 19 nix build --no-link --max-jobs 0 "${refs[@]}" > "$work/rolling-$g-fetch.log" 2>&1 \
      || { held="it couldn't be fetched from NixOS's cache ($(reason "$work/rolling-$g-fetch.log"))"; held_kind=network; }
  fi
  if [ -z "$held" ]; then
    for c in $(group_checks "$g"); do
      if (cd "$wt" && nice -n 19 nix build -L --no-link ".#checks.x86_64-linux.$c") > "$work/check-$c.log" 2>&1; then
        echo "check $c: passed"
        # HANDOFF-24: --fail-rolling fails a group's checks on purpose after
        # they've run, so a test shows the group is held back — and, with the
        # failed revision recorded below, that a second click doesn't rerun
        # the same (VM) test.
        if [ "$fail_rolling" = "$g" ] && [[ $c != *-modules ]]; then
          echo "FAIL: $c failed on purpose (--fail-rolling $g)" >> "$work/check-$c.log"
          held="$c: $(check_reason "$work/check-$c.log")"
          held_kind=check
          break
        fi
      elif [[ $c == *-modules ]]; then
        # T4: unstable's NixOS module changed; never run a new package
        # under an old module. Kyle decides.
        stop "unstable's NixOS module for ${rolling_name[$g]} changed ($c: $(check_reason "$work/check-$c.log")); Kyle decides whether Gimbal imports it"
      else
        held="$c: $(check_reason "$work/check-$c.log")"
        held_kind=check
        break
      fi
    done
  fi
  if [ -n "$held" ]; then
    cp "$work/flake.lock.before-$g" "$wt/flake.lock"
    is=is; [[ $now == *" and "* ]] && is=are
    notes+=("$now $is out but didn't pass Gimbal's checks, so ${rolling_name[$g]} stays on unstable ${old:0:7} ($was): $held")
    echo "held back: $held"
    # HANDOFF-24 r1 F3: only a failed check records the revision — a verdict
    # on the version. A lock or fetch failure is a network or cache problem,
    # not one: the group stays held for this run (above), no held file is
    # written, and the next click tries again.
    if [ "$held_kind" = check ]; then
      # HANDOFF-24 T3: keep the revision that failed (and what it was), so a
      # second click doesn't rerun the same test.
      jq -n --arg group "$g" --arg revision "$unstable_rev" --arg what "${what:-$now}" --arg why "$held" \
        '{group:$group, revision:$revision, what:$what, why:$why}' > "$hf"
    fi
    [ -n "$what" ] || what=$now
    status_held+=("$what	$held")
  else
    moved+=("$in: ${old:0:7} -> ${unstable_rev:0:7} ($was -> $now)")
    # shellcheck disable=SC2153
    status_moved+=("$now")
    rm -f "$hf"
  fi
done

if [ "$break_it" = 1 ]; then
  step "Breaking the build on purpose (--break)"
  echo 'throw "the weekly update was asked to break the build"' >> "$wt/packages/zen.nix"
  notes+=("This run broke the build on purpose (--break), to check it stops.")
fi

# The "behind upstream" list, for every report (Kyle, Dec 14: he keeps it in
# every weekly report). It's made beside what follows; `finish` waits for it.
step "Core desktop packages behind their developer's release (beside the rest)"
behind_start "$wt" "$work" "$day"

# HANDOFF-24 r1 F1: nothing new is a final result, and the Library row may
# show it before the job's last steps are done. Write it to the status file
# first, then finish the report. A click that finds nothing answers in
# seconds while the unit is still running.
quiet=no
if git -C "$wt" diff --quiet; then
  step "Nothing new"
  status_state=nothing-new
  status_write
  quiet=yes
fi

if [ "$quiet" = yes ] && git -C "$wt" diff --quiet; then
  finish; exit 0
fi

git -C "$wt" diff --stat

# ---------------------------------------------------------------- build
# Held apps (Kyle, Dec 29, 2026: "Hold Ollama back and publish the rest"): a
# "Most up to date" app that doesn't build would stop every other update.
# $state/app-holds.json keeps such an app at its last working version in the
# build of Kyle's system below:
#   { "<attr or recipe id>": { "rev", "narHash": the rolling revision it
#     stays on (as in apps-held.json, which apps.nix reads), "attr": its
#     package, "name", "version": what it stays at, "failedRev": the rolling
#     revision whose build failed, "failedVersion", "why" } }
# A hold lasts until a newer version builds: a rolling revision other than
# failedRev is tried on its own first. If it builds the hold goes; if not,
# the app stays held and the rest still publishes. Nothing in gimbal-nix
# changes: on an update, each computer's gimbald holds the app back itself
# (M41, apps-held.json).
machine=/etc/nixos
app_holds=$state/app-holds.json
app_holds_set() { # jq filter and its options: rewrites the file, or stops
  jq "$@" "$app_holds" > "$app_holds.tmp" && mv -- "$app_holds.tmp" "$app_holds" \
    || stop "the held apps ($app_holds) couldn't be written"
}
if [ -s "$app_holds" ]; then
  step "Held apps"
  jq -e 'type == "object" and all(.[]; .rev and .narHash and .attr)' "$app_holds" > /dev/null 2>&1 \
    || stop "the held apps ($app_holds) couldn't be read"
  for id in $(jq -r 'keys[]' "$app_holds"); do
    name=$(jq -r --arg i "$id" '.[$i].name // $i' "$app_holds")
    attr=$(jq -r --arg i "$id" '.[$i].attr' "$app_holds")
    kept=$(jq -r --arg i "$id" '.[$i].version // "?"' "$app_holds")
    if ! jq -e --arg i "$id" 'any((.nixpkgs // [])[], (.recipes // [])[]; (.attr // .id) == $i and .channel == "latest")' \
        "$machine/apps.json" > /dev/null; then
      echo "$name: not a most-up-to-date app here any more; the hold is dropped"
      app_holds_set --arg i "$id" 'del(.[$i])'
      continue
    fi
    if [ "$(jq -r --arg i "$id" '.[$i].failedRev // ""' "$app_holds")" != "$unstable_rev" ]; then
      v=$(nix eval --raw "github:NixOS/nixpkgs/$unstable_rev#$attr.version" 2>/dev/null || echo "?")
      echo "$name $v: a newer candidate than the one that failed; trying it on its own"
      if NIXPKGS_ALLOW_UNFREE=1 nice -n 19 nix build -L --impure --no-link \
          "github:NixOS/nixpkgs/$unstable_rev#$attr" > "$work/app-$id.log" 2>&1; then
        echo "$name $v builds; the hold is dropped"
        notes+=("$name $v builds again, so it isn't held back any more (it was held at $kept).")
        app_holds_set --arg i "$id" 'del(.[$i])'
        continue
      fi
      # Only a failed build is a verdict on the version (as for the groups
      # above); after a network problem the next run tries it again.
      grep -q "Cannot build '" "$work/app-$id.log" &&
      app_holds_set --arg i "$id" --arg r "$unstable_rev" --arg v "$v" --arg w "$(reason "$work/app-$id.log")" \
        '.[$i] += {failedRev: $r, failedVersion: $v, why: $w}'
    fi
    v=$(jq -r --arg i "$id" '.[$i].failedVersion // "?"' "$app_holds")
    why=$(jq -r --arg i "$id" '.[$i].why // "it didn'"'"'t build"' "$app_holds")
    echo "$name: held at $kept ($v didn't build)"
    notes+=("$name stays at $kept: $v didn't build ($why). It's tried again when NixOS has a newer one.")
    status_held+=("$name $v	$why")
  done
  if [ "$(jq length "$app_holds")" -gt 0 ]; then
    # Kyle's configuration with the holds beside apps.json, as gimbald writes them.
    machine=$work/machine
    cp -r --no-preserve=mode /etc/nixos "$machine" || stop "Kyle's configuration couldn't be copied"
    { cat /etc/nixos/apps-held.json 2>/dev/null || echo '{}'; } \
      | jq --slurpfile h "$app_holds" '. + $h[0]' > "$work/apps-held.json" \
      && mv -- "$work/apps-held.json" "$machine/apps-held.json" || stop "the held apps couldn't be applied"
  fi
fi
sys=(--no-link --no-write-lock-file --override-input gimbal "path:$wt"
     "path:$machine#nixosConfigurations.gimbal.config.system.build.toplevel")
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
(cd "$wt" && nice -n 19 nix build -L --no-link --print-out-paths '.#nixosConfigurations.gimbal-vm.config.system.build.toplevel') > "$work/vm-out" 2> "$work/build-vm.log" \
  || stop "a fresh install (gimbal-vm) didn't build: $(reason "$work/build-vm.log")"
step "Every check in the flake"
checks=$(cd "$wt" && nix eval --json '.#checks.x86_64-linux' --apply builtins.attrNames | jq -r '.[]')
for c in $checks; do
  if (cd "$wt" && nice -n 19 nix build -L --no-link ".#checks.x86_64-linux.$c") > "$work/check-$c.log" 2>&1; then
    echo "check $c: passed"
  else
    blocking+=("check $c failed: $(check_reason "$work/check-$c.log")")
  fi
done
[ ${#blocking[@]} -eq 0 ] || { finish; exit 1; }

# ---------------------------------------------------------------- cost
# HANDOFF-21 T3: what taking Noctalia and the login screen from unstable
# adds to a fresh install's download: the store paths of their closures
# that the same system with 26.11's Noctalia and login screen doesn't have,
# with their compressed and unpacked size on NixOS's cache. Unstable drifts
# from 26.11 over the release (a new glibc rebuilds everything), so this
# grows; last week's numbers are kept to show how fast.
step "What following unstable adds to the download"
rolling_cost() {
  local vm cf pk n json dl nar prev was=""
  vm=$(tail -1 "$work/vm-out")
  [ -e "$vm" ] || return 1
  cf=$(nice -n 19 nix build --no-link --print-out-paths --impure --expr "
    let f = builtins.getFlake \"path:$wt\";
        s = f.nixosConfigurations.gimbal-vm.extendModules { modules = [ ({ lib, pkgs, ... }: {
          programs.noctalia.package = lib.mkForce pkgs.noctalia;
          services.displayManager.noctalia-greeter.package = lib.mkForce pkgs.noctalia-greeter;
        }) ]; };
    in s.config.system.build.toplevel" 2>"$work/cost.log" | tail -1)
  [ -e "$cf" ] || return 1
  pk=$(nix eval --impure --json --expr "
    let f = builtins.getFlake \"path:$wt\";
        c = f.nixosConfigurations.gimbal-vm.config;
        old = f.inputs.nixpkgs.legacyPackages.x86_64-linux;
    in { paths = [ c.programs.noctalia.package.outPath c.services.displayManager.noctalia-greeter.package.outPath ];
         was = \"Noctalia \" + old.noctalia.version + \" and the login screen \" + old.noctalia-greeter.version; }" 2>>"$work/cost.log") || return 1
  comm -23 <(nix path-info -r "$vm" | sort) <(nix path-info -r "$cf" | sort) > "$work/cost-added-all"
  # shellcheck disable=SC2046
  comm -12 "$work/cost-added-all" <(nix path-info -r $(jq -r '.paths[]' <<<"$pk") | sort) > "$work/cost-added"
  n=$(wc -l < "$work/cost-added")
  # --json-format 1 where this Nix has it (plain --json is deprecated).
  local fmt=()
  nix path-info --help 2>/dev/null | grep -q -- '--json-format' && fmt=(--json-format 1)
  json=$( [ "$n" -gt 0 ] && nix path-info --json "${fmt[@]}" --store https://cache.nixos.org $(cat "$work/cost-added") 2>>"$work/cost.log" || echo '[]')
  dl=$(jq '[.[] | .downloadSize // 0] | add // 0' <<<"$json")
  nar=$(jq '[.[] | .narSize // 0] | add // 0' <<<"$json")
  mib() { awk -v b="$1" 'BEGIN { printf "%.0f MiB", b / 1048576 }'; }
  prev=$state/rolling-cost.json
  if [ -s "$prev" ]; then
    was=" Last week ($(jq -r .date "$prev")): $(jq -r .paths "$prev") store paths, $(mib "$(jq -r .download "$prev")") to download, $(mib "$(jq -r .unpacked "$prev")") unpacked."
  fi
  {
    echo "## What following unstable adds (Noctalia and the login screen)"
    echo
    echo "Against the same system with 26.11's $(jq -r .was <<<"$pk"): **$n store paths, $(mib "$dl") to download, $(mib "$nar") unpacked** (sizes from cache.nixos.org).$was"
  } > "$work/rolling-cost.md"
  jq -n --arg date "$day" --argjson paths "$n" --argjson download "$dl" --argjson unpacked "$nar" \
    '{date: $date, paths: $paths, download: $download, unpacked: $unpacked}' > "$prev"
}
rolling_cost || notes+=("What Noctalia and the login screen add to the download couldn't be measured; see cost.log.")

# ---------------------------------------------------------------- versions
step "What changed, in plain words"
versions() {
  nix eval --impure --json --expr "
    let f = builtins.getFlake \"path:$1\";
        c = f.nixosConfigurations.gimbal-vm.config;
        # Tailscale and Docker are recipes, off on gimbal-vm: read them from
        # a machine with both on (checks/rolling/machine.nix; a stable
        # without it has 26.11's).
        # (mkInstalledSystem takes a path; the flake's files are already in
        # the store, so a plain path to them is safe here.)
        file = rel: /. + builtins.unsafeDiscardStringContext (f.outPath + rel);
        rolling = file \"/checks/rolling/machine.nix\";
        r = (f.lib.mkInstalledSystem (if builtins.pathExists rolling then rolling else file \"/cache/reference.nix\")).config;
        pkgs = import f.inputs.nixpkgs { system = \"x86_64-linux\"; config.allowUnfree = true; };
        zen = pkgs.callPackage (f + \"/packages/zen.nix\") { };
    in {
      Linux = c.boot.kernelPackages.kernel.version;
      Mesa = c.hardware.graphics.package.version;
      PipeWire = c.services.pipewire.package.version;
      systemd = c.systemd.package.version;
      Zen = zen.version;
      Noctalia = c.programs.noctalia.package.version;
      \"Login screen\" = c.services.displayManager.noctalia-greeter.package.version;
      Tailscale = r.services.tailscale.package.version;
      Docker = r.virtualisation.docker.package.version;
    }" 2>>"$work/versions.log"
}
old_v=$(versions "$work/old") new_v=$(versions "$wt")
[ -n "$old_v" ] || { old_v="{}"; notes+=("The versions before couldn't be read; see versions.log."); }
[ -n "$new_v" ] || { new_v="{}"; notes+=("The new versions couldn't be read; see versions.log."); }
release_old=$(grep -oE 'name = "nixos-[^"]+"' "$work/old/lib/nixpkgs-packages.nix" | head -1 | cut -d'"' -f2)
rel_new=$(printf '%s' "$release" | pretty) rel_old=$(printf '%s' "$release_old" | pretty)
changes=$(jq -rn --argjson a "$old_v" --argjson b "$new_v" '
  [ ($b | keys_unsorted[]) as $k | select($a[$k] != null and $a[$k] != $b[$k])
    | "**\($k) \($b[$k])** (was \($a[$k]))" ] | join(", ")')
# Docker restarts when the update switches to a new Docker (HANDOFF-21 T7).
extra=""
if [ "$(jq -rn --argjson a "$old_v" --argjson b "$new_v" '$a.Docker != null and $b.Docker != null and $a.Docker != $b.Docker')" = true ]; then
  extra="Docker restarts during this update, which stops running containers: start them again afterwards (containers set to restart come back by themselves)."
  notes+=("Docker moves this week: its restart during the switch stops running containers (said in What's new).")
fi
python3 -I - "$wt/CHANGELOG.md" "$day" "$rel_new" "$rel_old" "$changes" "${stable:0:7}" "$extra" <<'EOF'
import sys, datetime, re
path, day, rel_new, rel_old, changes, base, extra = sys.argv[1:]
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
if extra:
    bullets.append(wrap(f"- {extra}"))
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
