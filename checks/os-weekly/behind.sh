# The report's "behind their developer's release" list, made beside the
# publishing job (run.sh), never in its way (HANDOFF-27: it took 43 of a
# run's 55 minutes, before the builds).
#
#   bash behind.sh WORKTREE WORK DAY   makes WORK/behind.md
#   . behind.sh                        for run.sh: behind_start, behind_wait
#
# run.sh starts it before the builds and only looks for it once everything
# is done: published, stopped, or nothing new (whose status is written
# first). Every report still carries the list (Kyle, Dec 14). One that isn't
# ready BEHIND_WAIT seconds after everything else is stopped, and the report
# says so.
behind_make() {
  local wt=$1 work=$2 day=$3 docker_out
  docker_out=$(cd "$wt" && nice -n 19 nix build --no-link --print-out-paths '.#checks.x86_64-linux.rolling-docker' 2>"$work/behind-docker.log" | tail -1)
  nix eval --impure --json --expr "import $wt/checks/os-weekly/watch-versions.nix \"path:$wt\"" > "$work/watch.json" 2>"$work/behind.log" \
    && python3 -I "$wt/checks/os-weekly/behind.py" "$work/watch.json" \
         ${docker_out:+--docker "$docker_out/docker/versions.txt"} --pins "$wt/packages/firecrawl/pin.json" \
         --today "$day" > "$work/behind.md.new" 2>>"$work/behind.log" \
    && mv -- "$work/behind.md.new" "$work/behind.md"
}

behind_pid=""
behind_start() { # WORKTREE WORK DAY
  # Without run.sh's lock (9), so a leftover can't block the next run.
  bash "$1/checks/os-weekly/behind.sh" "$@" 9>&- &
  behind_pid=$!
}

# Waits for the list; adds to `notes` when there's none. Nothing to do when
# it was never started (a stop before it).
behind_wait() {
  [ -n "$behind_pid" ] || return 0
  local left=${BEHIND_WAIT:-600} pid=$behind_pid
  behind_pid=""
  while kill -0 "$pid" 2>/dev/null; do
    if [ "$left" -le 0 ]; then
      # What it's running, then itself.
      pkill -TERM -P "$pid" 2>/dev/null
      kill "$pid" 2>/dev/null
      wait "$pid" 2>/dev/null
      notes+=("The \"behind upstream\" list wasn't ready in time, so this report has none; see behind.log.")
      return 0
    fi
    sleep 1
    left=$((left - 1))
  done
  wait "$pid" || notes+=("The \"behind upstream\" list couldn't be made; see behind.log.")
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  set -uo pipefail
  behind_make "$@"
fi
