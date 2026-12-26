#!@bash@
# gimbal-maya: Project Maya on Gimbal OS (HANDOFF-17). Run as the person,
# never as root. Maya (github.com/mw00/project-maya) is cloned into
# ~/.local/share/gimbal-maya/project-maya at its latest release, and every
# Maya command runs inside Gimbal's Maya environment (ROCm, Python, CMake and
# a compiler where Maya expects them). Gimbal never holds Maya at a version
# of its own: Maya follows its developer's published releases (HANDOFF-20).
#
#   gimbal-maya setup --models DIR [--model NAME] [--qwen4moe-quant Q] [--yes]
#                                     choose where the models go, then
#                                     Maya's own setup in a terminal (it
#                                     asks the model, GPUs and context, and
#                                     shows the download before it starts).
#                                     --model and --qwen4moe-quant go to
#                                     Maya as they are. --yes (HANDOFF-25):
#                                     Maya's suggested answers, the download
#                                     without asking, no terminal; progress
#                                     as lines on stdout; exit 0 set up,
#                                     1 stopped, 3 no model, 5 a setup is
#                                     already running (plain setup too)
#   gimbal-maya check --models DIR    whether DIR can hold the models (the
#                                     reason when it can't; Gimbal Manager)
#   gimbal-maya move --models DIR     move the models to another folder or
#                                     drive (Maya is stopped first)
#   gimbal-maya open                  start Maya and open its dashboard
#   gimbal-maya start [NAME]          start Maya in the background (NAME:
#                                     with that model, chosen the way Maya's
#                                     own switch chooses it)
#   gimbal-maya stop [--when-idle [--wait S]]
#                                     stop Maya (--when-idle: only once it
#                                     isn't answering, waiting up to S
#                                     seconds, 120 by default, else exit 4)
#   gimbal-maya status [--json]       what's set up, where, whether it runs,
#                                     and the installed and latest release
#   gimbal-maya where                 the models folder, one line
#   gimbal-maya latest                Maya's latest published release, one line
#   gimbal-maya update [--if-idle]    bring Maya to its latest release (a
#                                     running Maya updates itself after the
#                                     answer it's writing; --if-idle: only
#                                     while it isn't answering, else exit 4)
#   gimbal-maya maya ARGS...          run ./maya.sh ARGS (Maya's own options,
#                                     e.g. --calibrate, --check, --report)
#   gimbal-maya models                the installed models as JSON, from
#                                     Maya's own code (Gimbal Manager's
#                                     Local AI; no network, Maya not started)
#   gimbal-maya delete-plan NAME      what deleting NAME would delete and
#                                     keep: Maya's own delete_plan(), JSON
#   gimbal-maya delete NAME           delete NAME's config and files with
#                                     Maya's own delete() (a running Maya is
#                                     stopped first, only once it's idle),
#                                     then its log and refusal-direction
#                                     file if no other model uses it
#   gimbal-maya leftovers             downloads no model here runs from,
#                                     JSON (Maya's own leftovers())
#   gimbal-maya delete-leftover PATH  delete one of them (Maya's own check)
#
# Settings: ~/.config/gimbal-maya/settings.json. Log: ~/.local/state/gimbal-maya/log.
set -euo pipefail
PATH="@path@:${PATH}"
umask 022

# GIMBAL_MAYA_ENV, GIMBAL_MAYA_MIN_FREE_GB, GIMBAL_MAYA_REPO,
# GIMBAL_MAYA_RELEASES_URL, GIMBAL_MAYA_URL, GIMBAL_MAYA_RUNNING,
# GIMBAL_MAYA_UPDATE_WAIT and GIMBAL_MAYA_DELETE_WAIT are for
# checks/maya-recipe.nix (no network or systemd there).
REPO="${GIMBAL_MAYA_REPO:-@repo@}"
# Where the latest release is asked: GitHub's releases/latest for the
# clone's origin (as Maya's own updater asks), unless this is set.
RELEASES_URL="${GIMBAL_MAYA_RELEASES_URL:-}"
# Maya's own server, when it runs (default: 127.0.0.1 and the config's port).
MAYA_URL="${GIMBAL_MAYA_URL:-}"
# How long `update` waits for a running Maya to come back on the new release.
UPDATE_WAIT="${GIMBAL_MAYA_UPDATE_WAIT:-1200}"
ENV="${GIMBAL_MAYA_ENV:-@env@}"
# The bridge to Maya's own serve/models.py (models, delete-plan, delete).
MODELS_PY="@models_py@"
# How long `delete` waits for a running Maya to finish its answers.
DELETE_WAIT="${GIMBAL_MAYA_DELETE_WAIT:-120}"
SELF="@out@/bin/gimbal-maya"
BACKEND="hip"
# Below this much free space a models folder is refused (Maya's smallest
# models are about 70 GB; Maya's setup checks the exact size itself).
MIN_FREE_GB="${GIMBAL_MAYA_MIN_FREE_GB:-100}"

data="${XDG_DATA_HOME:-$HOME/.local/share}/gimbal-maya"
clone="${data}/project-maya"
config_dir="${XDG_CONFIG_HOME:-$HOME/.config}/gimbal-maya"
settings="${config_dir}/settings.json"
state="${XDG_STATE_HOME:-$HOME/.local/state}/gimbal-maya"
log="${state}/log"
unit="gimbal-maya.service"

# Where say writes: stderr, or stdout for `setup --yes` (its lines are
# what Gimbal Manager shows; a stop's reason goes to both).
say_fd=2
say() { printf '%s\n' "$*" >&"$say_fd"; }
die() {
  [ "$say_fd" = 2 ] || printf 'gimbal-maya: %s\n' "$*" >&2
  say "gimbal-maya: $*"
  exit 1
}
note() {
  mkdir -p "$state"
  printf '%s\t%s\n' "$(date -Iseconds)" "$*" >> "$log"
}

[ "$(id -u)" != 0 ] || die "run this as yourself, not as root."

setting() {
  [ -f "$settings" ] && jq -r --arg k "$1" '.[$k] // empty' "$settings" 2>/dev/null || :
}

set_setting() {
  mkdir -p "$config_dir"
  local tmp
  tmp=$(mktemp "${config_dir}/.settings.XXXXXX")
  if [ -f "$settings" ]; then
    jq --arg k "$1" --arg v "$2" '.[$k] = $v' "$settings" > "$tmp"
  else
    jq -n --arg k "$1" --arg v "$2" '{($k): $v}' > "$tmp"
  fi
  mv "$tmp" "$settings"
}

# A folder as an absolute path: ~ and ~/… are the home folder, a relative
# name is in the home folder.
absolute() {
  local p=$1
  case "$p" in
    "~") p=$HOME ;;
    "~/"*) p="$HOME/${p#\~/}" ;;
    /*) ;;
    *) p="$HOME/$p" ;;
  esac
  realpath -m -- "$p"
}

# The nearest folder of PATH (or PATH itself) that exists.
existing_parent() {
  local p=$1
  while [ ! -e "$p" ]; do p=$(dirname "$p"); done
  printf '%s\n' "$p"
}

in_home() {
  case "$1/" in "$HOME"/*) return 0 ;; *) return 1 ;; esac
}

on_btrfs() {
  [ "$(stat -f -c %T "$(existing_parent "$1")")" = btrfs ]
}

is_subvolume() {
  # A Btrfs subvolume's root has inode 256.
  [ -d "$1" ] && [ "$(stat -c %i "$1")" = 256 ] && on_btrfs "$1"
}

# Whether two folders are on the same drive (the same filesystem). Btrfs
# subvolumes have st_dev numbers of their own, so this compares df's source.
same_drive() {
  [ "$(df -P -- "$(existing_parent "$1")" | awk 'NR==2 { print $1 }')" = \
    "$(df -P -- "$(existing_parent "$2")" | awk 'NR==2 { print $1 }')" ]
}

free_gb() {
  df -P -B1G -- "$(existing_parent "$1")" | awk 'NR==2 { print $4 }'
}

# Makes DIR for big, re-downloadable files. In the home folder on Btrfs it
# becomes its own subvolume, so the hourly home snapshots skip it (and
# deleting a model frees its space at once). An existing folder is used as
# it is.
make_big_folder() {
  local dir=$1
  if [ -d "$dir" ]; then
    return 0
  fi
  mkdir -p -- "$(dirname "$dir")"
  if in_home "$dir" && on_btrfs "$dir"; then
    if btrfs subvolume create -- "$dir" >/dev/null 2>&1; then
      note "made subvolume $dir"
      return 0
    fi
  fi
  mkdir -p -- "$dir"
}

# The reasons DIR can't hold Maya's models, or nothing.
check_models_folder() {
  local dir=$1 parent fs
  parent=$(existing_parent "$dir")
  [ -d "$parent" ] || { echo "$parent isn't a folder."; return; }
  [ -w "$parent" ] || { echo "You can't write to $parent."; return; }
  fs=$(stat -f -c %T "$parent")
  case "$fs" in
    nfs*|cifs|smb*|smb2|fuse.sshfs|9p) echo "$parent is on a network drive, which is too slow for Maya's models."; return ;;
  esac
  if findmnt -n -o OPTIONS --target "$parent" | tr ',' '\n' | grep -qx ro; then
    echo "$parent is on a drive that's read-only."
    return
  fi
  if [ "$(free_gb "$parent")" -lt "$MIN_FREE_GB" ] && [ ! -d "$dir" ]; then
    echo "That drive has $(free_gb "$parent") GB free. Maya's models need at least $MIN_FREE_GB GB."
    return
  fi
}

# A release tag Maya can update to: vX.Y.Z (or X.Y.Z), as Maya's updater
# accepts. Prints "X Y Z" for comparing, or fails.
vparts() {
  local t=${1#v}
  [[ "$t" =~ ^([0-9]+)\.([0-9]+)\.([0-9]+)$ ]] || return 1
  printf '%d %d %d\n' "${BASH_REMATCH[1]}" "${BASH_REMATCH[2]}" "${BASH_REMATCH[3]}"
}

# Whether release A is newer than release B (both version tags).
vnewer() {
  local a b
  a=$(vparts "$1") || return 1
  b=$(vparts "$2") || return 1
  [ "$(printf '%s\n%s\n' "$a" "$b" | sort -k1,1n -k2,2n -k3,3n | tail -n 1)" = "$a" ] && [ "$a" != "$b" ]
}

# owner/name of the GitHub repository Maya comes from: the clone's origin
# once there's a clone (a fork checks its own releases), else REPO; Maya's
# own repository when neither is on GitHub (Maya's origin_repo()).
github_repo() {
  local url=$REPO m
  if [ -d "$clone/.git" ]; then
    url=$(git -C "$clone" remote get-url origin 2>/dev/null || echo "$REPO")
  fi
  if [[ "$url" =~ github\.com[:/]([A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+)/?$ ]]; then
    m=${BASH_REMATCH[1]}
    echo "${m%.git}"
  else
    echo "mw00/project-maya"
  fi
}

# Asks for Maya's latest published release (never main, never a
# pre-release: GitHub's releases/latest skips those). Sets latest_tag and
# latest_summary, or latest_error in plain words and fails.
latest_tag="" latest_summary="" latest_error=""
find_latest() {
  latest_tag="" latest_summary="" latest_error=""
  local url=${RELEASES_URL:-https://api.github.com/repos/$(github_repo)/releases/latest}
  local body err code rc=0
  body=$(mktemp) err=$(mktemp)
  code=$(curl -sS --max-time 10 -A gimbal-maya -H 'Accept: application/vnd.github+json' \
    -o "$body" -w '%{http_code}' -- "$url" 2>"$err") || rc=$?
  if [ "$rc" != 0 ]; then
    latest_error="GitHub couldn't be reached ($(tail -n 1 "$err" | sed 's/^curl: ([0-9]*) //'))"
  else
    case "$code" in
      000|200) ;;
      403|429) latest_error="GitHub refused the question for now (HTTP $code, usually its hourly limit); it's asked again later" ;;
      404) latest_error="$(github_repo) has no published release (HTTP 404)" ;;
      *) latest_error="GitHub answered HTTP $code" ;;
    esac
  fi
  if [ -z "$latest_error" ]; then
    latest_tag=$(jq -r '.tag_name // empty | strings' "$body" 2>/dev/null || :)
    if [ -z "$latest_tag" ]; then
      latest_error="the answer about the latest release has no tag"
    elif ! vparts "$latest_tag" >/dev/null; then
      latest_error="the latest release's tag isn't a version (${latest_tag:0:40})"
      latest_tag=""
    else
      # The release notes' first sentence, as Maya's summary() makes it.
      latest_summary=$(jq -r '(.body // "") | strings | split("\n") | map(gsub("^\\s+|\\s+$"; ""))
        | map(select(length > 0 and (startswith("#") | not))) | (first // "")
        | gsub("[*_`]"; "") | .[0:300]' "$body" 2>/dev/null || :)
    fi
  fi
  rm -f -- "$body" "$err"
  [ -z "$latest_error" ]
}

ensure_clone() {
  if [ -d "$clone/.git" ]; then
    return 0
  fi
  find_latest || die "Maya's latest release couldn't be found: $latest_error. Check the internet connection and try again."
  make_big_folder "$data"
  say "Getting Project Maya $latest_tag…"
  rm -rf -- "$clone.partial"
  git -c advice.detachedHead=false clone --quiet --depth 1 --branch "$latest_tag" "$REPO" "$clone.partial" \
    || die "Maya couldn't be downloaded from $REPO. Check the internet connection and try again."
  mv -- "$clone.partial" "$clone"
  set_setting version "$latest_tag"
  note "cloned $latest_tag"
}

# The installed release: the tag at HEAD, else Maya's VERSION file (a
# checkout between tags), else the commit.
clone_version() {
  local v
  v=$(git -C "$clone" describe --tags --exact-match 2>/dev/null) && { echo "$v"; return; }
  v=$(tr -d '[:space:]' < "$clone/VERSION" 2>/dev/null || :)
  if [ -n "$v" ] && vparts "$v" >/dev/null; then echo "v${v#v}"; return; fi
  git -C "$clone" rev-parse --short HEAD 2>/dev/null || echo none
}

# Whether the checkout already holds release TAG (its commit is in HEAD's
# history): Maya's own holds(). False when the tag isn't fetched yet.
holds() {
  git -C "$clone" merge-base --is-ancestor "refs/tags/$1" HEAD 2>/dev/null
}

cmd_latest() {
  find_latest || die "Maya's latest release couldn't be found: $latest_error."
  echo "$latest_tag"
}

# Runs ./maya.sh with ARGS inside Gimbal's Maya environment.
maya() {
  [ -d "$clone/.git" ] || die "Maya isn't set up yet: run gimbal-maya setup."
  local q arg
  q=""
  for arg in "$@"; do q="$q $(printf '%q' "$arg")"; done
  "$ENV" -c "cd $(printf '%q' "$clone") && exec ./maya.sh --backend $BACKEND$q"
}

# The installed models' configs, newest first (as Maya picks them).
configs() {
  [ -d "$clone" ] || return 0
  find "$clone" -maxdepth 1 -name 'maya-*.json' ! -name '*.shared-settings.json' -printf '%T@ %p\n' 2>/dev/null \
    | sort -rn | cut -d' ' -f2-
}

port() {
  local c p
  c=$(configs | head -n 1)
  p=""
  [ -n "$c" ] && p=$(jq -r '.port // empty' "$c" 2>/dev/null || :)
  if [ -z "$p" ] && [ -n "$c" ]; then
    local run="${c%.json}"; run="$clone/run-${run##*/}.sh"
    [ -f "$run" ] && p=$(grep -o -- '--port[ =][0-9]*' "$run" | head -n 1 | grep -o '[0-9]*$' || :)
  fi
  echo "${p:-8080}"
}

# Opens a command in a terminal window when this isn't one already: the
# default terminal (Gimbal OS's desktop/terminal.nix), or else one it knows.
in_terminal() {
  local title=$1; shift
  local t
  for t in xdg-terminal-exec ghostty kitty foot alacritty konsole gnome-terminal; do
    command -v "$t" >/dev/null 2>&1 || continue
    case "$t" in
      xdg-terminal-exec) exec xdg-terminal-exec --title="$title" -e "$@" ;;
      ghostty) exec ghostty --title="$title" -e "$@" ;;
      kitty) exec kitty --title "$title" "$@" ;;
      foot) exec foot --title="$title" "$@" ;;
      alacritty) exec alacritty --title "$title" -e "$@" ;;
      konsole) exec konsole -e "$@" ;;
      gnome-terminal) exec gnome-terminal --title="$title" -- "$@" ;;
    esac
  done
  die "no terminal app found. Open a terminal and run: $*"
}

wait_enter() {
  if [ -t 0 ]; then
    say ""
    say "Press Enter to close this window."
    read -r _ || :
  fi
}

cmd_check() {
  local dir=""
  while [ $# -gt 0 ]; do
    case "$1" in
      --models) dir=${2:-}; shift 2 ;;
      --models=*) dir=${1#--models=}; shift ;;
      *) die "check: unknown option $1 (gimbal-maya check --models DIR)" ;;
    esac
  done
  [ -n "$dir" ] || die "check: say which folder: gimbal-maya check --models DIR"
  local why
  why=$(check_models_folder "$(absolute "$dir")")
  [ -z "$why" ] || die "$why"
}

# A value for setup's --model or --qwen4moe-quant: given, not an option, and
# only the characters Maya's names use. Maya itself checks the name (and
# lists the ones it knows); Gimbal keeps no list of its own.
setup_value() {
  local opt=$1 v=$2 re=$3
  case "$v" in
    ""|-*) die "setup: $opt needs a name (gimbal-maya setup --models DIR $opt NAME)" ;;
  esac
  [[ "$v" =~ $re ]] || die "setup: $opt $(printf '%q' "$v") isn't a name Maya uses."
  printf '%s\n' "$v"
}

# Maya's output as whole lines: each \r (a line that rewrites itself, such
# as a download's progress) starts a new one, trailing spaces and empty
# lines dropped, every line passed on at once. Maya's last "[X]" line (why
# it stopped) is kept in FILE.
as_lines() {
  gawk -v RS='[\r\n]+' -v last="$1" '
    { sub(/[ \t]+$/, "") }
    length($0) { print; fflush(); if ($0 ~ /^[ \t]*\[X\]/) x = $0 }
    END { if (x != "") print x > last }'
}

cmd_setup() {
  local dir="" here=0 model="" quant="" yes=0
  while [ $# -gt 0 ]; do
    case "$1" in
      --models) dir=${2:-}; shift 2 ;;
      --models=*) dir=${1#--models=}; shift ;;
      --model) model=$(setup_value --model "${2-}" '^[A-Za-z0-9._/-]+$'); shift; shift ;;
      --model=*) model=$(setup_value --model "${1#--model=}" '^[A-Za-z0-9._/-]+$'); shift ;;
      --qwen4moe-quant) quant=$(setup_value --qwen4moe-quant "${2-}" '^[A-Za-z0-9._-]+$'); shift; shift ;;
      --qwen4moe-quant=*) quant=$(setup_value --qwen4moe-quant "${1#--qwen4moe-quant=}" '^[A-Za-z0-9._-]+$'); shift ;;
      --yes) yes=1; shift ;;
      --here) here=1; shift ;;
      *) die "setup: unknown option $1 (gimbal-maya setup --models DIR [--model NAME] [--qwen4moe-quant Q] [--yes])" ;;
    esac
  done
  # --yes: nobody answers, so no terminal; every line goes to stdout.
  [ "$yes" = 0 ] || say_fd=1
  [ -n "$dir" ] || dir=$(setting models)
  [ -n "$dir" ] || dir="~/Maya-models"
  dir=$(absolute "$dir")
  local why
  why=$(check_models_folder "$dir")
  [ -z "$why" ] || die "$why"
  # One setup at a time: two would download into one folder at once.
  mkdir -p "$state"
  exec 9>"$state/setup.lock"
  if ! flock -n 9; then
    say "Maya's setup is already running."
    exit 5
  fi
  # Remembered before Maya's questions, so the choice holds even if the
  # setup is stopped half way.
  set_setting models "$dir"
  note "setup models=$dir${model:+ model=$model}${quant:+ quant=$quant}$( [ "$yes" = 0 ] || echo ' yes')"
  if [ "$yes" = 0 ] && [ "$here" = 0 ] && [ ! -t 0 ]; then
    # The setup in the terminal takes the lock again.
    exec 9>&-
    local again=("$SELF" setup --models "$dir")
    if [ -n "$model" ]; then again+=(--model "$model"); fi
    if [ -n "$quant" ]; then again+=(--qwen4moe-quant "$quant"); fi
    in_terminal "Set up Maya" "${again[@]}" --here
  fi
  local margs=(--setup --no-start --models-dir "$dir")
  if [ -n "$model" ]; then margs+=(--model "$model"); fi
  if [ -n "$quant" ]; then margs+=(--qwen4moe-quant "$quant"); fi
  if [ "$yes" = 1 ]; then margs+=(--yes --download-model --plain); fi
  if [ "$yes" = 1 ]; then
    setup_yes "$dir" "$model" "${margs[@]}"
    return
  fi
  local status=0
  {
    ensure_clone
    set_setting version "$(clone_version)"
    make_big_folder "$dir"
    if in_home "$dir" && on_btrfs "$dir" && ! is_subvolume "$dir"; then
      say "Note: $dir is in your home folder's hourly snapshots, so a model you delete keeps its space for a week."
      say "To leave it out of them: sudo gimbal snapshots exclude $(printf '%q' "$dir")"
    fi
    say ""
    say "Maya's models go in $dir ($(free_gb "$dir") GB free there)."
    say "Maya's setup asks which model to use and shows its size before anything is downloaded."
    say ""
    maya "${margs[@]}"
  } || status=$?
  if [ "$status" = 0 ] && [ -n "$(configs)" ]; then
    note "setup finished"
    say ""
    say "Maya is set up. Open it from your apps (Maya), or run: gimbal-maya open"
  elif [ "$status" = 0 ]; then
    note "setup finished without a model"
    say ""
    say "No model is in place yet, so Maya can't start. When you're ready to download one: gimbal-maya setup"
  else
    note "setup stopped ($status)"
    say ""
    say "Maya's setup stopped. To try again: gimbal-maya setup"
  fi
  wait_enter
  return "$status"
}

# setup --yes (HANDOFF-25): Maya's setup with its suggested answers and no
# input, its lines on stdout as they come, and the result as the last line.
# Exit 0: a model's config was written by this setup; 3: Maya finished
# without one; 1: it stopped (Maya's own reason when it gave one).
setup_yes() {
  local dir=$1 model=$2
  shift 2
  # (Fixed names: the lock keeps them to one setup, and a stop half way
  # leaves nothing that piles up.)
  local status=0 stamp="$state/.setup-start" last="$state/.setup-last" reason
  touch -- "$stamp"
  : > "$last"
  {
    ensure_clone
    set_setting version "$(clone_version)"
    make_big_folder "$dir"
    say "Setting up ${model:-the model Maya suggests} with Maya's suggested answers. The models go in $dir ($(free_gb "$dir") GB free there)."
    export PYTHONUNBUFFERED=1
    maya "$@" < /dev/null 2>&1 | as_lines "$last"
    status=${PIPESTATUS[0]}
  } || :
  reason=$(sed 's/^[ \t]*\[X\][ \t]*//' "$last" 2>/dev/null || :)
  local made
  made=$(find "$clone" -maxdepth 1 -name 'maya-*.json' ! -name '*.shared-settings.json' -newer "$stamp" 2>/dev/null | head -n 1)
  if [ "$status" = 0 ] && [ -n "$made" ]; then
    note "setup finished ($(basename "$made" .json))"
    say "Maya is set up."
    return 0
  elif [ "$status" = 0 ]; then
    note "setup finished without a model"
    say "Maya's setup finished, but no model is in place."
    return 3
  fi
  note "setup stopped ($status)"
  say "Maya's setup stopped: ${reason:-exit $status}."
  return 1
}

running() {
  # GIMBAL_MAYA_RUNNING=yes|no stands in for systemd in checks/maya-recipe.nix.
  case "${GIMBAL_MAYA_RUNNING:-}" in
    yes) return 0 ;;
    no) return 1 ;;
  esac
  systemctl --user is-active --quiet "$unit" 2>/dev/null
}

# Maya's own server: 127.0.0.1 and the newest config's port.
maya_url() {
  echo "${MAYA_URL:-http://127.0.0.1:$(port)}"
}

# The config's API key (the first, when it lists several), or nothing.
api_key() {
  local c k=""
  c=$(configs | head -n 1)
  [ -n "$c" ] || return 0
  # Maya's key_list(): a list holds whole keys; a string is split at commas.
  k=$(jq -r '.api_key // empty
             | if type == "array" then map(tostring | select(length > 0)) | (first // "")
               else tostring | split(",") | map(gsub("^\\s+|\\s+$"; "")) | map(select(length > 0)) | (first // "") end' \
        "$c" 2>/dev/null || :)
  if [ -z "$k" ]; then
    local run="${c%.json}"; run="$clone/run-${run##*/}.sh"
    [ -f "$run" ] && k=$(grep -o -- "--api-key[ =][^ \"']*" "$run" | head -n 1 | sed 's/^--api-key[ =]//' | cut -d, -f1 || :)
  fi
  printf '%s' "$k"
}

# One request to Maya's server: METHOD PATH OUTFILE [SECONDS] [BODY]. Prints
# the HTTP status (000 when nothing answered). POST sends BODY as JSON ({}
# without one), the way Maya's own page does (no Origin header); the API key
# goes in a header read from a pipe, never on the command line.
maya_req() {
  local method=$1 path=$2 out=$3 secs=${4:-10} body=${5:-} key
  [ -n "$body" ] || body='{}'
  local args=(-sS --max-time "$secs" -o "$out" -w '%{http_code}' -A gimbal-maya)
  [ "$method" = POST ] && args+=(-X POST -H 'Content-Type: application/json' --data-binary "$body")
  key=$(api_key)
  if [ -n "$key" ]; then
    curl "${args[@]}" -H @<(printf 'Authorization: Bearer %s\n' "$key") -- "$(maya_url)$path" 2>/dev/null || :
  else
    curl "${args[@]}" -- "$(maya_url)$path" 2>/dev/null || :
  fi
}

# Whether Maya's server answers (its own GET /status), whoever started it.
maya_answers() {
  local out code
  out=$(mktemp)
  code=$(maya_req GET /status "$out" 3)
  local rc=1
  if [ "$code" = 200 ] && jq -e 'has("busy")' "$out" >/dev/null 2>&1; then rc=0; fi
  rm -f -- "$out"
  return "$rc"
}

maya_up() {
  running || maya_answers
}

# start [NAME]: NAME becomes the model Maya starts with, through Maya's own
# code (the bridge's select: what Maya's switch does), then the user
# service starts. Gimbal's Local AI director (gimbal-manager AI4) uses it.
cmd_start() {
  local name=${1:-} run result
  [ -n "$(configs)" ] || die "no model is set up yet: run gimbal-maya setup."
  if [ -n "$name" ]; then
    name=${name%.json}
    [ -f "$clone/serve/models.py" ] || die "Maya isn't set up yet: run gimbal-maya setup."
    if maya_up; then
      run=$(running_config)
      if [ -n "$run" ] && same_model "$run" "$name"; then
        say "Maya is running $name already."
        return 0
      fi
      die "Maya is running another model. Switch it in Maya's dashboard, or stop it first (gimbal-maya stop --when-idle)."
    fi
    result=$(models_py select "$name" 2>&1) || die "$(printf '%s\n' "$result" | tail -n 1 | sed 's/^gimbal-maya: //')"
    note "chose $name to start"
  fi
  systemctl --user start "$unit"
  say "Maya is starting; its dashboard is at http://127.0.0.1:$(port)/ (the first start takes a few minutes)."
}

# stop [--when-idle [--wait S]]: with --when-idle, only once Maya isn't
# answering (wait_idle, as delete does), waiting up to S seconds; still
# answering then: exit 4 with the reason, and Maya keeps running. Stopping
# it mid-answer froze the desktop on Nov 19.
cmd_stop() {
  local when_idle=0
  while [ $# -gt 0 ]; do
    case "$1" in
      --when-idle) when_idle=1 ;;
      --wait)
        shift
        case "${1:-}" in
          ''|*[!0-9]*) die "stop --wait takes whole seconds." ;;
        esac
        DELETE_WAIT=$1
        ;;
      *) die "stop: unknown option $1 (gimbal-maya --help)" ;;
    esac
    shift
  done
  if [ "$when_idle" = 1 ] && maya_up && ! wait_idle; then
    say "gimbal-maya: Maya is still answering after ${DELETE_WAIT} s, so it wasn't stopped."
    exit 4
  fi
  if running; then
    systemctl --user stop "$unit"
    say "Maya is stopped."
  else
    say "Maya isn't running."
  fi
}

cmd_open() {
  local p url i
  p=$(port)
  url="http://127.0.0.1:$p/"
  running || cmd_start
  for i in $(seq 1 600); do
    if curl -fsS -o /dev/null --max-time 2 "$url" 2>/dev/null; then
      exec xdg-open "$url"
    fi
    running || die "Maya stopped while starting. Its log: journalctl --user -u $unit"
    sleep 1
  done
  die "Maya's dashboard didn't answer in 10 minutes. Its log: journalctl --user -u $unit"
}

# What the user service runs: Maya's own start, in the foreground.
cmd_serve() {
  [ -n "$(configs)" ] || die "no model is set up yet: run gimbal-maya setup."
  maya --plain
}

# The installed release against the latest: sets st_installed, st_newer.
compare_latest() {
  st_installed=""
  st_newer=false
  [ -d "$clone/.git" ] || return 0
  st_installed=$(clone_version)
  [ -n "$latest_tag" ] || return 0
  if holds "$latest_tag"; then
    st_newer=false
  elif vparts "$st_installed" >/dev/null; then
    vnewer "$latest_tag" "$st_installed" && st_newer=true || st_newer=false
  else
    st_newer=true
  fi
}

cmd_status() {
  local json=0
  case "${1:-}" in
    --json) json=1 ;;
    "") ;;
    *) die "status: unknown option $1 (gimbal-maya status [--json])" ;;
  esac
  find_latest || :
  compare_latest
  local up=false
  maya_up && up=true
  if [ "$json" = 1 ]; then
    jq -n --arg installed "$st_installed" --arg latest "$latest_tag" --argjson newer "$st_newer" \
      --argjson running "$up" --arg error "$latest_error" --arg summary "$latest_summary" '{
        features: ["setup-yes"],
        installed: (if $installed == "" then null else $installed end),
        latest: (if $latest == "" then null else $latest end),
        newer: $newer, running: $running,
        error: (if $error == "" then null else $error end),
        summary: (if $summary == "" or $newer == false then null else $summary end)}'
    return 0
  fi
  local dir
  dir=$(setting models)
  if [ -z "$st_installed" ]; then
    if [ -n "$latest_tag" ]; then echo "Maya: not set up yet (latest $latest_tag)"; else echo "Maya: not set up yet"; fi
  elif [ -n "$latest_error" ]; then
    echo "Maya: $st_installed (couldn't check for a newer one: $latest_error)"
  elif [ "$st_newer" = true ]; then
    echo "Maya: $st_installed (latest $latest_tag)"
  elif [ "$st_installed" = "$latest_tag" ] || ! vnewer "$st_installed" "$latest_tag"; then
    echo "Maya: $st_installed (the latest)"
  else
    echo "Maya: $st_installed (newer than the latest release, $latest_tag)"
  fi
  if [ -n "$dir" ]; then
    echo "Models: $dir ($( [ -d "$dir" ] && free_gb "$dir" || echo '?') GB free)"
  else
    echo "Models: not chosen yet"
  fi
  local c n=0
  while IFS= read -r c; do
    [ -n "$c" ] || continue
    n=$((n + 1))
    echo "Set up: $(basename "$c" .json)"
  done < <(configs)
  [ "$n" -gt 0 ] || echo "Set up: no model yet"
  if [ "$up" = true ]; then echo "Running: yes, $(maya_url)/"; else echo "Running: no"; fi
  local lim
  lim=$(systemctl --user show -p LimitMEMLOCK --value "$unit" 2>/dev/null || :)
  case "$lim" in
    # The recipe's 100 GiB (or more).
    infinity|"") ;;
    *[!0-9]*) ;;
    *) [ "$lim" -ge 107374182400 ] || echo "Warning: Maya can keep only $((lim / 1048576)) MB of a model locked in memory so far. Restart the computer once after Maya's recipe is installed." ;;
  esac
}

cmd_where() {
  local dir
  dir=$(setting models)
  [ -n "$dir" ] || exit 1
  echo "$dir"
}

# Rewrites every path under OLD to the same path under NEW in Maya's
# configs (models_dir, the model files, the packs inside them).
rewrite_configs() {
  local old=$1 new=$2 c tmp
  while IFS= read -r c; do
    [ -n "$c" ] || continue
    tmp=$(mktemp "$c.XXXXXX")
    jq --arg old "$old" --arg new "$new" '
      walk(if type == "string" and (. == $old or startswith($old + "/"))
           then $new + .[($old | length):] else . end)' "$c" > "$tmp"
    cp -p -- "$c" "$c.before-move"
    mv -- "$tmp" "$c"
  done < <(find "$clone" -maxdepth 1 -name 'maya-*.json' 2>/dev/null)
  while IFS= read -r c; do
    [ -n "$c" ] || continue
    cp -p -- "$c" "$c.before-move"
    OLD="$old" NEW="$new" awk '{
        out = ""; s = $0; o = ENVIRON["OLD"]; n = ENVIRON["NEW"]
        while ((i = index(s, o)) > 0) {
          after = substr(s, i + length(o), 1)
          if (after == "/" || after == "\"" || after == "'\''" || after == " " || after == "") {
            out = out substr(s, 1, i - 1) n
          } else {
            out = out substr(s, 1, i - 1 + length(o))
          }
          s = substr(s, i + length(o))
        }
        print out s
      }' "$c.before-move" > "$c"
  done < <(find "$clone" -maxdepth 1 -name 'run-maya-*.sh' 2>/dev/null)
}

cmd_move() {
  local new="" keep=0
  while [ $# -gt 0 ]; do
    case "$1" in
      --models) new=${2:-}; shift 2 ;;
      --models=*) new=${1#--models=}; shift ;;
      --keep-old) keep=1; shift ;;
      *) die "move: unknown option $1 (gimbal-maya move --models DIR)" ;;
    esac
  done
  [ -n "$new" ] || die "move: say where: gimbal-maya move --models DIR"
  local old
  old=$(setting models)
  [ -n "$old" ] || die "no models folder is set yet: run gimbal-maya setup."
  new=$(absolute "$new")
  [ "$new" != "$old" ] || { say "The models are already in $new."; return 0; }
  case "$new/" in "$old"/*) die "the new folder can't be inside the old one." ;; esac
  case "$old/" in "$new"/*) die "the new folder can't hold the old one." ;; esac
  if [ -d "$new" ] && [ -n "$(ls -A -- "$new" 2>/dev/null)" ]; then
    die "$new isn't empty. Choose an empty or new folder."
  fi
  local why need have
  why=$(check_models_folder "$new")
  [ -z "$why" ] || die "$why"
  if [ -d "$old" ]; then
    need=$(du -s -B1G -- "$old" | cut -f1)
    have=$(free_gb "$new")
    if ! same_drive "$old" "$new" && [ "$need" -ge "$have" ]; then
      die "the models take $need GB and that drive has $have GB free."
    fi
  fi
  local was_running=0
  if running; then
    was_running=1
    say "Stopping Maya first…"
    systemctl --user stop "$unit"
  fi
  make_big_folder "$new"
  note "move $old -> $new"
  if [ -d "$old" ]; then
    if same_drive "$old" "$new"; then
      # mv renames, or on another Btrfs subvolume of the same drive copies
      # by reference (no second copy of the data) and removes the original.
      say "Moving the models (same drive)…"
      find "$old" -mindepth 1 -maxdepth 1 -exec mv -t "$new" -- {} +
    else
      say "Copying the models to the new drive (this takes a while)…"
      cp -a --reflink=auto -- "$old"/. "$new"/
      say "Checking the copy (it reads both copies once)…"
      if ! diff -rq --no-dereference -- "$old" "$new" >/dev/null; then
        note "move: copy differs; old kept"
        die "the copy in $new doesn't match the original. Nothing was removed from $old; Maya still uses it."
      fi
      if [ "$keep" = 0 ]; then
        say "Removing the old copy…"
        find "$old" -mindepth 1 -maxdepth 1 -exec rm -rf -- {} +
      fi
    fi
  fi
  rewrite_configs "$old" "$new"
  set_setting models "$new"
  # The old folder itself, when it's empty now and was Gimbal's to make.
  rmdir -- "$old" 2>/dev/null || :
  note "moved to $new"
  say "Maya's models are now in $new."
  if [ "$was_running" = 1 ]; then
    systemctl --user start "$unit"
    say "Maya is starting again."
  fi
}

# The update, for the log: by hand, or automatic (the weekly window).
how="by hand"

# Exit codes: 0 updated or already the latest, 1 failed, 4 skipped because
# Maya is answering (--if-idle only).
cmd_update() {
  local if_idle=0
  case "${1:-}" in
    --if-idle) if_idle=1; how="automatic" ;;
    "") ;;
    *) die "update: unknown option $1 (gimbal-maya update [--if-idle])" ;;
  esac
  [ -d "$clone/.git" ] || die "Maya isn't set up yet: run gimbal-maya setup."
  if ! find_latest; then
    note "update not done ($how): latest release unknown: $latest_error"
    die "Maya's latest release couldn't be found: $latest_error."
  fi
  local tag=$latest_tag v err
  v=$(clone_version)
  # Maya's own first step; it adds tags and objects, never touches the files.
  err=$(git -C "$clone" fetch --quiet --tags origin 2>&1) || {
    note "update not done ($how): git fetch failed: $(printf '%s\n' "$err" | tail -n 1)"
    die "Maya's releases couldn't be fetched: $(printf '%s\n' "$err" | tail -n 1)"
  }
  if holds "$tag"; then
    say "Maya is up to date ($v)."
    return 0
  fi
  if vparts "$v" >/dev/null && ! vnewer "$tag" "$v"; then
    # Never backwards: the latest release is older than what's here.
    say "Maya is up to date ($v; the latest release is $tag)."
    return 0
  fi
  if maya_up; then
    update_running "$tag" "$v" "$if_idle"
  else
    update_stopped "$tag" "$v"
  fi
}

# Maya stopped: Maya's own two steps, here. Only a fast-forward; a folder
# that can't take one is left as it was.
update_stopped() {
  local tag=$1 v=$2 err
  if [ -n "$(git -C "$clone" status --porcelain --untracked-files=no 2>/dev/null)" ]; then
    note "update $v -> $tag not done ($how): files changed by hand"
    die "files in Maya's folder were changed by hand (git -C $clone status lists them), so Maya wasn't updated. Nothing was changed."
  fi
  say "Updating Maya from $v to $tag…"
  err=$(git -C "$clone" merge --quiet --ff-only "refs/tags/$tag" 2>&1) || {
    note "update $v -> $tag not done ($how): $(printf '%s\n' "$err" | tail -n 1)"
    die "Maya couldn't move straight to $tag ($(printf '%s\n' "$err" | tail -n 1)). Nothing was changed."
  }
  set_setting version "$tag"
  note "updated $v -> $tag ($how)"
  say "Maya is $tag. Its engine is rebuilt the next time it starts, which can take a few minutes."
}

# Maya running: Maya updates itself (POST /api/update), after the answer
# it's writing, then starts again on the new release. Gimbal never stops a
# running Maya to update it.
update_running() {
  local tag=$1 v=$2 if_idle=$3 out code msg offer
  out=$(mktemp)
  if [ "$if_idle" = 1 ]; then
    code=$(maya_req GET /status "$out" 5)
    if [ "$code" != 200 ] || ! jq -e '.busy == false and ((.queued // 0) == 0)' "$out" >/dev/null 2>&1; then
      rm -f -- "$out"
      note "update $v -> $tag skipped ($how): Maya is answering"
      say "Maya is answering; not updated now."
      exit 4
    fi
  fi
  # Maya's own check, asked now (it keeps its answer for six hours).
  code=$(maya_req GET '/api/update?force=1' "$out" 20)
  if [ "$code" != 200 ]; then
    rm -f -- "$out"
    if [ "$if_idle" = 1 ]; then
      note "update $v -> $tag skipped ($how): Maya didn't answer (HTTP $code)"
      say "Maya isn't ready to be asked (it may still be starting); not updated now."
      exit 4
    fi
    note "update $v -> $tag not done ($how): Maya didn't answer (HTTP $code)"
    die "Maya is running but didn't answer (it may still be starting). Try again when its dashboard opens."
  fi
  if ! jq -e '.state.state == "updating"' "$out" >/dev/null 2>&1; then
    if ! jq -e '.newer == true' "$out" >/dev/null 2>&1; then
      msg=$(jq -r '.error // empty' "$out" 2>/dev/null || :)
      rm -f -- "$out"
      if [ -n "$msg" ]; then
        note "update $v -> $tag not done ($how): Maya: $msg"
        die "Maya couldn't check for its latest release: $msg"
      fi
      say "Maya says it's up to date ($v)."
      return 0
    fi
    # Maya 1.2.35 and newer update only to the release they just offered:
    # the request hands that offer back whole (its one-time token too), as
    # Maya's own page does. Without it Maya says "the update version changed
    # since confirmation", every time. Older ones offer nothing and take {}.
    offer=$(jq -c '.offer // {}' "$out")
    if jq -e 'has("offer") and .offer == null' "$out" >/dev/null 2>&1; then
      # Nothing offered though there's a newer release: Maya says why.
      msg=$(jq -r '.blocker // .by_hand // "no reason given"' "$out")
      jq -n --arg m "Maya can't update itself here: $msg" '{error: {message: $m}}' > "$out"
      code=400
    else
      code=$(maya_req POST /api/update "$out" 20 "$offer")
    fi
    case "$code" in
      202) ;;
      400)
        msg=$(jq -r '.error.message // "no reason given"' "$out" 2>/dev/null || echo "no reason given")
        case "$msg" in
          "this is the latest version")
            rm -f -- "$out"; say "Maya says it's up to date ($v)."; return 0 ;;
          "an update is already running") ;;
          *)
            rm -f -- "$out"
            note "update $v -> $tag not done ($how): Maya: $msg"
            say "gimbal-maya: Maya didn't update: $msg."
            case "$msg" in
              "Maya can't update itself here"*)
                say "To update it by hand: when Maya isn't answering anything, stop it (gimbal-maya stop), then run gimbal-maya update." ;;
            esac
            exit 1 ;;
        esac ;;
      *)
        msg=$(jq -r '.error.message // empty' "$out" 2>/dev/null || :)
        rm -f -- "$out"
        note "update $v -> $tag not done ($how): Maya answered HTTP $code ${msg}"
        die "Maya didn't take the update (HTTP $code${msg:+: $msg})." ;;
    esac
  fi
  rm -f -- "$out"
  say "Maya updates after the answer it's writing, then starts again with $tag (it rebuilds its engine, which can take a few minutes)."
  wait_for_release "$tag" "$v"
}

# Waits for Maya to answer again on TAG (Maya's GET /api/update says which
# release runs: its "current"), up to UPDATE_WAIT seconds.
wait_for_release() {
  local tag=$1 v=$2 out code cur ustate start now next was_unit=0
  running && was_unit=1
  out=$(mktemp)
  start=$(date +%s)
  next=$((start + 60))
  while :; do
    code=$(maya_req GET /api/update "$out" 10)
    if [ "$code" = 200 ]; then
      cur=$(jq -r '.current // empty' "$out" 2>/dev/null || :)
      ustate=$(jq -r '.state.state // empty' "$out" 2>/dev/null || :)
      if [ -n "$cur" ] && [ "${cur#v}" = "${tag#v}" ]; then
        rm -f -- "$out"
        set_setting version "$tag"
        note "updated $v -> $tag ($how)"
        say "Maya is $tag and answering again."
        return 0
      fi
      if [ "$ustate" = failed ]; then
        local why
        why=$(jq -r '.state.error // "no reason given"' "$out" 2>/dev/null || echo "no reason given")
        rm -f -- "$out"
        note "update $v -> $tag not done ($how): Maya: $why"
        die "Maya's update didn't happen: $why. Maya keeps running $v."
      fi
    elif [ "$was_unit" = 1 ] && ! running; then
      rm -f -- "$out"
      note "update $v -> $tag: Maya stopped while starting again ($how)"
      die "Maya stopped while starting again on $tag. Its log: journalctl --user -u $unit"
    fi
    now=$(date +%s)
    if [ $((now - start)) -ge "$UPDATE_WAIT" ]; then
      rm -f -- "$out"
      note "update $v -> $tag: no answer on $tag after $((UPDATE_WAIT / 60)) min ($how)"
      die "Maya hasn't answered on $tag after $((UPDATE_WAIT / 60)) minutes. It may still be loading: gimbal-maya status, or its log: journalctl --user -u $unit"
    fi
    if [ "$now" -ge "$next" ]; then
      say "Still waiting ($(( (now - start) / 60 )) min): Maya is rebuilding its engine and loading the model…"
      next=$((next + 60))
    fi
    sleep 5
  done
}

# Maya's own model code through the bridge, in Gimbal's Maya environment,
# from the clone (whatever release is installed). Never Maya's logic here.
models_py() {
  local q arg
  q=""
  for arg in "$@"; do q="$q $(printf '%q' "$arg")"; done
  "$ENV" -c "cd $(printf '%q' "$clone") && exec python3 -I $(printf '%q' "$MODELS_PY")$q"
}

# The config of the model Maya is running now (its API name), or nothing.
running_config() {
  local out code
  out=$(mktemp)
  code=$(maya_req GET /api/ps "$out" 5)
  if [ "$code" = 200 ]; then
    jq -r '(.models // [])[0].name // empty | sub(":latest$"; "")' "$out" 2>/dev/null || :
  fi
  rm -f -- "$out"
}

# Whether two of Maya's names are the same model ("maya-" is optional).
same_model() {
  [ "${1#maya-}" = "${2#maya-}" ]
}

cmd_models() {
  if [ ! -f "$clone/serve/models.py" ]; then
    jq -n '{version: null, running: false, models: []}'
    return 0
  fi
  local up=false run=""
  if maya_up; then
    up=true
    run=$(running_config)
  fi
  models_py models "$(clone_version)" "$up" "$run"
}

cmd_delete_plan() {
  [ -n "${1:-}" ] || die "delete-plan: which model? (gimbal-maya delete-plan NAME)"
  [ -f "$clone/serve/models.py" ] || die "Maya isn't set up yet: run gimbal-maya setup."
  models_py delete-plan "${1%.json}"
}

# Maya answering stops only once it's idle (no answer in progress, nothing
# queued): stopping mid-answer froze the desktop on Nov 19. Waits up to
# DELETE_WAIT seconds, else refuses.
wait_idle() {
  local out code start now
  out=$(mktemp)
  start=$(date +%s)
  while :; do
    code=$(maya_req GET /status "$out" 5)
    if [ "$code" = 200 ] && jq -e '.busy == false and ((.queued // 0) == 0)' "$out" >/dev/null 2>&1; then
      rm -f -- "$out"
      return 0
    fi
    now=$(date +%s)
    if [ $((now - start)) -ge "$DELETE_WAIT" ]; then
      rm -f -- "$out"
      return 1
    fi
    sleep 2
  done
}

cmd_delete() {
  local name=${1:-}
  [ -n "$name" ] || die "delete: which model? (gimbal-maya delete NAME)"
  name=${name%.json}
  [ -f "$clone/serve/models.py" ] || die "Maya isn't set up yet: run gimbal-maya setup."
  if maya_up; then
    local run
    run=$(running_config)
    if [ -z "$run" ] || same_model "$run" "$name"; then
      # It's the model Maya is running (or Maya can't say which yet).
      wait_idle || die "Maya is answering a request right now, so it wasn't stopped and nothing was deleted. Try again when it's done."
      running && systemctl --user stop "$unit"
      note "stopped to delete $name"
    fi
  fi
  local result
  result=$(models_py delete "$name" 2>&1) || die "$name wasn't deleted: $(printf '%s\n' "$result" | tail -n 1 | sed 's/^gimbal-maya: //')"
  result=$(printf '%s\n' "$result" | tail -n 1)
  note "deleted $name ($(jq -r '.freed // 0' <<< "$result") bytes freed)"
  printf '%s\n' "$result"
}

cmd_leftovers() {
  [ -f "$clone/serve/models.py" ] || die "Maya isn't set up yet: run gimbal-maya setup."
  models_py leftovers
}

cmd_delete_leftover() {
  [ -n "${1:-}" ] || die "delete-leftover: which file or folder? (gimbal-maya delete-leftover PATH)"
  [ -f "$clone/serve/models.py" ] || die "Maya isn't set up yet: run gimbal-maya setup."
  local result
  result=$(models_py delete-leftover "$1" 2>&1) || die "$1 wasn't deleted: $(printf '%s\n' "$result" | tail -n 1 | sed 's/^gimbal-maya: //')"
  result=$(printf '%s\n' "$result" | tail -n 1)
  note "deleted the unused $1 ($(jq -r '.freed // 0' <<< "$result") bytes freed)"
  printf '%s\n' "$result"
}

case "${1:-}" in
  setup) shift; cmd_setup "$@" ;;
  check) shift; cmd_check "$@" ;;
  move) shift; cmd_move "$@" ;;
  open) shift; cmd_open ;;
  start) shift; cmd_start "$@" ;;
  stop) shift; cmd_stop "$@" ;;
  status) shift; cmd_status "$@" ;;
  where) shift; cmd_where ;;
  update) shift; cmd_update "$@" ;;
  latest) shift; cmd_latest ;;
  serve) shift; cmd_serve ;;
  maya) shift; maya "$@" ;;
  models) shift; cmd_models ;;
  delete-plan) shift; cmd_delete_plan "$@" ;;
  delete) shift; cmd_delete "$@" ;;
  leftovers) shift; cmd_leftovers ;;
  delete-leftover) shift; cmd_delete_leftover "$@" ;;
  ""|-h|--help|help) sed -n '2,60p' "$0" | sed -n '/^#/p' | sed 's/^# \{0,1\}//' ;;
  *) die "unknown command $1 (gimbal-maya --help)" ;;
esac
