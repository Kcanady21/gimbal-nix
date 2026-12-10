#!@bash@
# gimbal-r: the person's R profile (HANDOFF-16). No password, no rebuild:
# a per-user Nix profile at ~/.local/state/gimbal-r/profile, built from R's
# own nixpkgs snapshot.
#
#   gimbal-r setup [--projects DIR]   set R up for you: the profile, your
#                                     projects folder, RStudio's start folder
#   gimbal-r add NAME...              add system libraries (nixpkgs names)
#   gimbal-r remove NAME...           take them out again
#   gimbal-r add-r NAME...            add ready-built R packages (rPackages)
#   gimbal-r remove-r NAME...
#   gimbal-r update [--if-stale]      rebuild with this Gimbal OS's snapshot
#   gimbal-r status                   what's in it, and from which snapshot
#   gimbal-r list                     the libraries, one per line
#
# Every change is logged in ~/.local/state/gimbal-r/log.
set -euo pipefail
PATH="@path@:${PATH}"
umask 022

ENV_NIX="@env@"
SNAPSHOT="@rev@"
R_VERSION="@rversion@"
state="${HOME}/.local/state/gimbal-r"
profile="${state}/profile"
libraries_file="${state}/libraries"
rpackages_file="${state}/r-packages"
built_file="${state}/snapshot"
settings="${HOME}/.config/gimbal-r/settings.json"
log="${state}/log"

nix_cmd() {
  local nix
  nix=$(command -v nix || echo /run/current-system/sw/bin/nix)
  "$nix" --extra-experimental-features nix-command "$@"
}

say() { printf '%s\n' "$*" >&2; }
note() {
  mkdir -p "$state"
  printf '%s\t%s\n' "$(date -Iseconds)" "$*" >> "$log"
}

list_of() { [ -f "$1" ] && grep -v '^[[:space:]]*$' "$1" | sort -u || true; }

nix_string_list() {
  local n
  printf '['
  while IFS= read -r n; do
    case "$n" in
      ""|*[!A-Za-z0-9._+-]*) continue ;;
    esac
    printf ' "%s"' "$n"
  done
  printf ' ]'
}

# Builds the profile from the two lists. On failure the profile and the
# lists stay as they were.
build() {
  local libs rpkgs
  mkdir -p "$state"
  libs=$(list_of "$libraries_file" | nix_string_list)
  rpkgs=$(list_of "$rpackages_file" | nix_string_list)
  say "Setting up R's libraries (this can take a few minutes the first time)…"
  if ! nix_cmd build --impure --no-link --profile "$profile" \
      --expr "import $ENV_NIX { libraries = $libs; rpackages = $rpkgs; }"; then
    say "gimbal-r: the R profile couldn't be built; nothing changed."
    note "build failed: libraries=$libs rpackages=$rpkgs"
    return 1
  fi
  printf '%s\n' "$SNAPSHOT" > "$built_file"
  note "built snapshot=$SNAPSHOT R=$R_VERSION libraries=$libs rpackages=$rpkgs"
  # Keep the last few generations to go back to; older ones can be
  # collected. Never fails the build.
  nix_cmd profile wipe-history --profile "$profile" --older-than 30d >/dev/null 2>&1 || :
}

change_list() {
  local file=$1 op=$2; shift 2
  local tmp backup n
  for n in "$@"; do
    case "$n" in
      ""|*[!A-Za-z0-9._+-]*) say "gimbal-r: not a package name: $n"; exit 2 ;;
    esac
  done
  mkdir -p "$state"
  touch "$file"
  backup=$(mktemp "${file}.XXXXXX")
  cp "$file" "$backup"
  tmp=$(mktemp "${file}.XXXXXX")
  if [ "$op" = add ]; then
    { cat "$file"; printf '%s\n' "$@"; } | grep -v '^[[:space:]]*$' | sort -u > "$tmp"
  else
    local drop
    drop=$(printf '%s\n' "$@")
    grep -vxF -- "$drop" "$file" > "$tmp" || :
  fi
  mv "$tmp" "$file"
  if build; then
    rm -f "$backup"
    note "$op $(basename "$file"): $*"
  else
    mv "$backup" "$file"
    return 1
  fi
}

# Merge one setting into RStudio's prefs, keeping every other one.
rstudio_pref() {
  local key=$1 value=$2 prefs dir tmp
  dir="${XDG_CONFIG_HOME:-${HOME}/.config}/rstudio"
  prefs="${dir}/rstudio-prefs.json"
  mkdir -p "$dir"
  tmp=$(mktemp "${prefs}.XXXXXX")
  if [ -s "$prefs" ]; then
    if ! jq --arg k "$key" --arg v "$value" '.[$k] = $v' "$prefs" > "$tmp"; then
      rm -f "$tmp"
      say "gimbal-r: RStudio's settings file isn't valid JSON; left it alone: $prefs"
      return 0
    fi
  else
    jq -n --arg k "$key" --arg v "$value" '{($k): $v}' > "$tmp"
  fi
  mv "$tmp" "$prefs"
}

setup() {
  local projects=""
  while [ $# -gt 0 ]; do
    case "$1" in
      --projects) projects=${2:?--projects needs a folder}; shift 2 ;;
      --projects=*) projects=${1#--projects=}; shift ;;
      *) say "gimbal-r setup: unknown option $1"; exit 2 ;;
    esac
  done
  if [ -z "$projects" ] && [ -f "$settings" ]; then
    projects=$(jq -r '.projects // empty' "$settings")
  fi
  [ -n "$projects" ] || projects="${HOME}/R-projects"
  case "$projects" in
    "~") projects=$HOME ;;
    "~/"*) projects="${HOME}/${projects#\~/}" ;;
    /*) ;;
    *) projects="${PWD}/${projects}" ;;
  esac
  mkdir -p "$projects"
  mkdir -p "$(dirname "$settings")"
  local tmp
  tmp=$(mktemp "${settings}.XXXXXX")
  if [ -s "$settings" ] && jq -e . "$settings" >/dev/null 2>&1; then
    jq --arg p "$projects" '.projects = $p' "$settings" > "$tmp"
  else
    jq -n --arg p "$projects" '{projects: $p}' > "$tmp"
  fi
  mv "$tmp" "$settings"
  # RStudio shows "~/R-projects" for a folder in the home folder.
  local shown=$projects
  case "$projects" in "${HOME}"/*) shown="~/${projects#"${HOME}"/}" ;; esac
  rstudio_pref initial_working_directory "$shown"
  note "setup projects=$projects"
  build
  say "R is set up. Your projects folder: $projects"
}

status() {
  local built="none yet"
  [ -f "$built_file" ] && built=$(cat "$built_file")
  echo "R ${R_VERSION}, snapshot ${SNAPSHOT}"
  echo "Profile: ${profile} (built from: ${built})"
  if [ -f "$settings" ]; then echo "Projects: $(jq -r '.projects // "not set"' "$settings")"; fi
  echo "Libraries: $(list_of "$libraries_file" | tr '\n' ' ')"
  echo "R packages: $(list_of "$rpackages_file" | tr '\n' ' ')"
}

cmd=${1:-status}
[ $# -gt 0 ] && shift
case "$cmd" in
  setup) setup "$@" ;;
  add) [ $# -gt 0 ] || { say "gimbal-r add: name a library"; exit 2; }; change_list "$libraries_file" add "$@" ;;
  remove) [ $# -gt 0 ] || exit 2; change_list "$libraries_file" remove "$@" ;;
  add-r) [ $# -gt 0 ] || exit 2; change_list "$rpackages_file" add "$@" ;;
  remove-r) [ $# -gt 0 ] || exit 2; change_list "$rpackages_file" remove "$@" ;;
  update)
    if [ "${1:-}" = --if-stale ] && [ -L "$profile" ] && [ "$(cat "$built_file" 2>/dev/null)" = "$SNAPSHOT" ]; then
      exit 0
    fi
    build ;;
  status) status ;;
  list) list_of "$libraries_file" ;;
  -h|--help|help) sed -n '2,16p' "$0" | sed 's/^# \{0,1\}//' ;;
  *) say "gimbal-r: unknown command $cmd (try gimbal-r help)"; exit 2 ;;
esac
