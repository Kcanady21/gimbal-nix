#!@bash@
# gimbal-maya: Project Maya on Gimbal OS (HANDOFF-17). Run as the person,
# never as root. Maya (github.com/mw00/project-maya) is cloned into
# ~/.local/share/gimbal-maya/project-maya at the release Gimbal ships, and
# every Maya command runs inside Gimbal's Maya environment (ROCm, Python,
# CMake and a compiler where Maya expects them).
#
#   gimbal-maya setup --models DIR    choose where the models go, then
#                                     Maya's own setup in a terminal (it
#                                     asks the model, GPUs and context, and
#                                     shows the download before it starts)
#   gimbal-maya check --models DIR    whether DIR can hold the models (the
#                                     reason when it can't; Gimbal Manager)
#   gimbal-maya move --models DIR     move the models to another folder or
#                                     drive (Maya is stopped first)
#   gimbal-maya open                  start Maya and open its dashboard
#   gimbal-maya start | stop          start or stop Maya in the background
#   gimbal-maya status                what's set up, where, and whether it runs
#   gimbal-maya where                 the models folder, one line
#   gimbal-maya update                bring Maya to the release Gimbal ships
#   gimbal-maya maya ARGS...          run ./maya.sh ARGS (Maya's own options,
#                                     e.g. --calibrate, --check, --report)
#
# Settings: ~/.config/gimbal-maya/settings.json. Log: ~/.local/state/gimbal-maya/log.
set -euo pipefail
PATH="@path@:${PATH}"
umask 022

VERSION="@version@"
REPO="@repo@"
# GIMBAL_MAYA_ENV and GIMBAL_MAYA_MIN_FREE_GB are for checks/maya-recipe.nix.
ENV="${GIMBAL_MAYA_ENV:-@env@}"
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

say() { printf '%s\n' "$*" >&2; }
die() { say "gimbal-maya: $*"; exit 1; }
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

ensure_clone() {
  if [ -d "$clone/.git" ]; then
    return 0
  fi
  make_big_folder "$data"
  say "Getting Project Maya $VERSION…"
  rm -rf -- "$clone.partial"
  git -c advice.detachedHead=false clone --quiet --depth 1 --branch "$VERSION" "$REPO" "$clone.partial" \
    || die "Maya couldn't be downloaded from $REPO. Check the internet connection and try again."
  mv -- "$clone.partial" "$clone"
  note "cloned $VERSION"
}

clone_version() {
  git -C "$clone" describe --tags --exact-match 2>/dev/null || git -C "$clone" rev-parse --short HEAD 2>/dev/null || echo none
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

# Opens a command in a terminal window when this isn't one already.
in_terminal() {
  local title=$1; shift
  local t
  for t in ghostty xdg-terminal-exec kitty foot alacritty konsole gnome-terminal; do
    command -v "$t" >/dev/null 2>&1 || continue
    case "$t" in
      ghostty) exec ghostty --title="$title" -e "$@" ;;
      xdg-terminal-exec) exec xdg-terminal-exec "$@" ;;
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

cmd_setup() {
  local dir="" here=0
  while [ $# -gt 0 ]; do
    case "$1" in
      --models) dir=${2:-}; shift 2 ;;
      --models=*) dir=${1#--models=}; shift ;;
      --here) here=1; shift ;;
      *) die "setup: unknown option $1 (gimbal-maya setup --models DIR)" ;;
    esac
  done
  [ -n "$dir" ] || dir=$(setting models)
  [ -n "$dir" ] || dir="~/Maya-models"
  dir=$(absolute "$dir")
  local why
  why=$(check_models_folder "$dir")
  [ -z "$why" ] || die "$why"
  # Remembered before Maya's questions, so the choice holds even if the
  # setup is stopped half way.
  set_setting models "$dir"
  set_setting version "$VERSION"
  note "setup models=$dir"
  if [ "$here" = 0 ] && [ ! -t 0 ]; then
    in_terminal "Set up Maya" "$SELF" setup --models "$dir" --here
  fi
  local status=0
  {
    ensure_clone
    make_big_folder "$dir"
    if in_home "$dir" && on_btrfs "$dir" && ! is_subvolume "$dir"; then
      say "Note: $dir is in your home folder's hourly snapshots, so a model you delete keeps its space for a week."
      say "To leave it out of them: sudo gimbal snapshots exclude $(printf '%q' "$dir")"
    fi
    say ""
    say "Maya's models go in $dir ($(free_gb "$dir") GB free there)."
    say "Maya's setup asks which model to use and shows its size before anything is downloaded."
    say ""
    maya --setup --no-start --models-dir "$dir"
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

running() {
  systemctl --user is-active --quiet "$unit" 2>/dev/null
}

cmd_start() {
  [ -n "$(configs)" ] || die "no model is set up yet: run gimbal-maya setup."
  systemctl --user start "$unit"
  say "Maya is starting; its dashboard is at http://127.0.0.1:$(port)/ (the first start takes a few minutes)."
}

cmd_stop() {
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

cmd_status() {
  local dir v
  dir=$(setting models)
  v=none
  [ -d "$clone/.git" ] && v=$(clone_version)
  echo "Maya: $v (Gimbal ships $VERSION)"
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
  if running; then echo "Running: yes, http://127.0.0.1:$(port)/"; else echo "Running: no"; fi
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

cmd_update() {
  ensure_clone
  local v
  v=$(clone_version)
  if [ "$v" = "$VERSION" ]; then
    say "Maya is already $VERSION."
    return 0
  fi
  local was_running=0
  if running; then was_running=1; systemctl --user stop "$unit"; fi
  say "Updating Maya from $v to $VERSION…"
  git -C "$clone" fetch --quiet --depth 1 origin "refs/tags/$VERSION:refs/tags/$VERSION"
  git -C "$clone" -c advice.detachedHead=false checkout --quiet "$VERSION"
  set_setting version "$VERSION"
  note "updated $v -> $VERSION"
  say "Maya is $VERSION. Its engine is rebuilt the next time it starts, if it needs to be."
  if [ "$was_running" = 1 ]; then systemctl --user start "$unit"; fi
}

case "${1:-}" in
  setup) shift; cmd_setup "$@" ;;
  check) shift; cmd_check "$@" ;;
  move) shift; cmd_move "$@" ;;
  open) shift; cmd_open ;;
  start) shift; cmd_start ;;
  stop) shift; cmd_stop ;;
  status) shift; cmd_status ;;
  where) shift; cmd_where ;;
  update) shift; cmd_update ;;
  serve) shift; cmd_serve ;;
  maya) shift; maya "$@" ;;
  ""|-h|--help|help) sed -n '2,23p' "$0" | sed 's/^# \{0,1\}//' ;;
  *) die "unknown command $1 (gimbal-maya --help)" ;;
esac
