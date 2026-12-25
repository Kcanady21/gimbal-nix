# behind.sh beside a publishing job, with a stand-in for the list
# (HANDOFF-27 C). Run by checks.x86_64-linux.os-weekly-behind.
#   bash test-behind.sh FOLDER   (this folder)
set -uo pipefail
here=$1
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
fail() { echo "FAIL: $1" >&2; exit 1; }
. "$here/behind.sh"
mkdir -p "$t/wt/checks/os-weekly" "$t/work"
stand_in() { printf '%s\n' "$1" > "$t/wt/checks/os-weekly/behind.sh"; rm -f "$t/work/behind.md"; notes=(); }

# A list that takes 3 s: the job goes on at once, the report has it.
stand_in 'sleep 3; echo list > "$2/behind.md"'
began=$SECONDS
behind_start "$t/wt" "$t/work" 2026-12-24
[ $((SECONDS - began)) -lt 2 ] || fail "the job waited for the list to start"
[ ! -e "$t/work/behind.md" ] || fail "the stand-in was too quick to show anything"
behind_wait
[ "$(cat "$t/work/behind.md")" = list ] || fail "the report came without the list"
[ ${#notes[@]} = 0 ] || fail "a list that's fine has a note: ${notes[*]}"

# One that never ends is stopped, and said.
stand_in 'echo $$ > "$2/pid"; sleep 1000'
behind_start "$t/wt" "$t/work" 2026-12-24
began=$SECONDS
BEHIND_WAIT=2 behind_wait
[ $((SECONDS - began)) -lt 10 ] || fail "the job waited too long"
[[ ${notes[*]} = *"wasn't ready in time"* ]] || fail "the report doesn't say the list is missing"
kill -0 "$(cat "$t/work/pid")" 2>/dev/null && fail "the list still runs"

# One that fails is said; a run that stops before it waits for nothing.
stand_in 'exit 1'
behind_start "$t/wt" "$t/work" 2026-12-24
behind_wait
[[ ${notes[*]} = *"couldn't be made"* ]] || fail "the report doesn't say the list failed"
notes=(); behind_wait
[ ${#notes[@]} = 0 ] || fail "waiting twice says something"

# run.sh: the list starts before the builds, only `finish` waits for it, and
# a nothing-new run writes its status before that.
line() { grep -nE "$1" "$here/run.sh" | head -n1 | cut -d: -f1; }
[ "$(grep -c '^ *behind_wait$' "$here/run.sh")" = 1 ] || fail "run.sh waits for the list somewhere else too"
[ "$(line '^ *behind_wait$')" = $(($(line '^finish\(\)') + 1)) ] || fail "finish doesn't wait for the list"
start=$(line '^behind_start ') quiet=$(line '^  status_state=nothing-new$') built=$(line '^step "Build Kyle')
ends=$(line '^if \[ "\$quiet" = yes \]')
[ "$start" -lt "$built" ] && [ "$quiet" -lt "$ends" ] || fail "run.sh's order changed"
grep -q 'behind\.py' <(grep -v '^ *#' "$here/run.sh") && fail "run.sh makes the list itself again"
echo "test-behind.sh: ok"
