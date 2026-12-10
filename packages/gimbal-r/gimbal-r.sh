#!@bash@
# gimbal-r: the person's R profile (HANDOFF-16). No password, no rebuild:
# a per-user Nix profile at ~/.local/state/gimbal-r/profile, built from R's
# own nixpkgs snapshot.
#
#   gimbal-r setup [--projects DIR]   set R up for you: the profile, your
#                                     projects folder, RStudio's start folder
#   gimbal-r add ITEM...              add to the profile; an ITEM is
#                                       NAME      a system library (nixpkgs name)
#                                       deb:NAME  a Debian/Ubuntu package name
#                                       r:NAME    a ready-built R package
#                                                 (nixpkgs rPackages name)
#   gimbal-r remove ITEM...           take them out again
#   gimbal-r plan ITEM...             what adding them would download or
#                                     build, without changing anything
#   gimbal-r r-paths NAME...          R's snapshot: version and store path of
#                                     each rPackages NAME (for Gimbal's R)
#   gimbal-r update [--if-stale]      rebuild with this Gimbal OS's snapshot
#   gimbal-r status                   what's in it, and from which snapshot
#   gimbal-r list                     everything in it, one ITEM per line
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
debs_file="${state}/debs"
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

valid_name() {
  case "$1" in ""|*[!A-Za-z0-9._+-]*) return 1 ;; esac
}

list_of() { [ -f "$1" ] && grep -v '^[[:space:]]*$' "$1" | sort -u || true; }

nix_string_list() {
  local n
  printf '['
  while IFS= read -r n; do
    valid_name "$n" || continue
    printf ' "%s"' "$n"
  done
  printf ' ]'
}

# The profile's expression for three lists of names (files or "-"
# for none), printed for `nix build --expr`.
profile_expr() {
  local libs debs rpkgs
  libs=$( { list_of "$1"; } | nix_string_list)
  debs=$( { list_of "$2"; } | nix_string_list)
  rpkgs=$( { list_of "$3"; } | nix_string_list)
  printf 'import %s { libraries = %s; debs = %s; rpackages = %s; }' "$ENV_NIX" "$libs" "$debs" "$rpkgs"
}

# Builds the profile from the three lists. On failure the profile and the
# lists stay as they were.
build() {
  local expr
  mkdir -p "$state"
  expr=$(profile_expr "$libraries_file" "$debs_file" "$rpackages_file")
  say "Setting up R's libraries (this can take a few minutes the first time)…"
  if ! nix_cmd build --impure --no-link --profile "$profile" --expr "$expr"; then
    say "gimbal-r: the R profile couldn't be built; nothing changed."
    note "build failed: $expr"
    return 1
  fi
  printf '%s\n' "$SNAPSHOT" > "$built_file"
  note "built snapshot=$SNAPSHOT R=$R_VERSION $(printf '%s' "$expr" | sed 's/^import [^ ]* //')"
  # Keep the last few generations to go back to; older ones can be
  # collected. Never fails the build.
  nix_cmd profile wipe-history --profile "$profile" --older-than 30d >/dev/null 2>&1 || :
}

# Sorts ITEMs into the three lists' files: file_for ITEM -> path, name.
file_for() {
  case "$1" in
    deb:*) printf '%s\n%s\n' "$debs_file" "${1#deb:}" ;;
    r:*) printf '%s\n%s\n' "$rpackages_file" "${1#r:}" ;;
    *) printf '%s\n%s\n' "$libraries_file" "$1" ;;
  esac
}

check_items() {
  local item name
  for item in "$@"; do
    name=$(file_for "$item" | sed -n 2p)
    valid_name "$name" || { say "gimbal-r: not a package name: $item"; exit 2; }
  done
}

# Writes the lists with ITEMs added or removed into DIR (copies of the
# current ones).
lists_with() {
  local dir=$1 op=$2; shift 2
  local f item file name
  for f in "$libraries_file" "$debs_file" "$rpackages_file"; do
    list_of "$f" > "$dir/$(basename "$f")"
  done
  for item in "$@"; do
    file=$(file_for "$item" | sed -n 1p)
    name=$(file_for "$item" | sed -n 2p)
    file="$dir/$(basename "$file")"
    if [ "$op" = add ]; then
      printf '%s\n' "$name" >> "$file"
    else
      grep -vxF -- "$name" "$file" > "$file.tmp" || :
      mv "$file.tmp" "$file"
    fi
  done
}

change() {
  local op=$1; shift
  [ $# -gt 0 ] || { say "gimbal-r $op: name what to $op"; exit 2; }
  check_items "$@"
  mkdir -p "$state"
  local new backup f
  new=$(mktemp -d "${state}/.new.XXXXXX")
  backup=$(mktemp -d "${state}/.old.XXXXXX")
  lists_with "$new" "$op" "$@"
  for f in libraries debs r-packages; do
    [ -f "${state}/$f" ] && cp "${state}/$f" "$backup/$f"
    sort -u "$new/$f" | grep -v '^$' > "${state}/$f" || :
  done
  if build; then
    note "$op $*"
    rm -rf "$new" "$backup"
  else
    for f in libraries debs r-packages; do
      if [ -f "$backup/$f" ]; then cp "$backup/$f" "${state}/$f"; else rm -f "${state}/$f"; fi
    done
    rm -rf "$new" "$backup"
    return 1
  fi
}

# What adding ITEMs would fetch and build, without changing anything:
#   fetch <download MiB> <unpacked MiB>
#   build <derivation name>        (one line each)
#   error <message>
plan() {
  check_items "$@"
  local dir out expr
  dir=$(mktemp -d)
  lists_with "$dir" add "$@"
  expr=$(profile_expr "$dir/libraries" "$dir/debs" "$dir/r-packages")
  rm -rf "$dir"
  if ! out=$(nix_cmd build --impure --no-link --dry-run --expr "$expr" 2>&1); then
    printf 'error %s\n' "$(printf '%s\n' "$out" | grep -m1 'error:' | sed 's/^ *error: *//')"
    return 1
  fi
  printf '%s\n' "$out" | awk '
    /will be fetched/ {
      dl = $0; sub(/.*\(/, "", dl); split(dl, a, " ");
      un = $0; sub(/.*download, /, "", un); split(un, b, " ");
      printf "fetch %s %s\n", (a[2] == "KiB" ? a[1] / 1024 : (a[2] == "GiB" ? a[1] * 1024 : a[1])),
                             (b[2] == "KiB" ? b[1] / 1024 : (b[2] == "GiB" ? b[1] * 1024 : b[1]))
      mode = "fetch"; next }
    /will be built/ { mode = "build"; next }
    /^  \/nix\/store\// { if (mode == "build") { n = $1; sub(/^\/nix\/store\/[^-]*-/, "", n); sub(/\.drv$/, "", n); print "build " n } }'
}

# rPackages NAME -> version, store path, ok|broken|missing (tab-separated).
r_paths() {
  local names expr
  [ $# -gt 0 ] || exit 0
  for n in "$@"; do valid_name "$n" || { say "gimbal-r: not a package name: $n"; exit 2; }; done
  names=$(printf '%s\n' "$@" | nix_string_list)
  expr="let
    pkgs = (import $ENV_NIX).pkgs;
    one = n:
      if !(pkgs.rPackages ? \${n}) then \"\${n}\t\t\tmissing\"
      else let p = pkgs.rPackages.\${n}; r = builtins.tryEval p.outPath; in
        if r.success then \"\${n}\t\${p.version or \"\"}\t\${r.value}\tok\"
        else \"\${n}\t\${p.version or \"\"}\t\tbroken\";
  in builtins.concatStringsSep \"\n\" (map one $names) + \"\n\""
  nix_cmd eval --impure --raw --expr "$expr"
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
  echo "Debian names: $(list_of "$debs_file" | tr '\n' ' ')"
  echo "R packages: $(list_of "$rpackages_file" | tr '\n' ' ')"
}

cmd=${1:-status}
[ $# -gt 0 ] && shift
case "$cmd" in
  setup) setup "$@" ;;
  add) change add "$@" ;;
  remove) change remove "$@" ;;
  # The first version's spellings.
  add-r) change add $(printf 'r:%s ' "$@") ;;
  remove-r) change remove $(printf 'r:%s ' "$@") ;;
  plan) plan "$@" ;;
  r-paths) r_paths "$@" ;;
  update)
    if [ "${1:-}" = --if-stale ] && [ -L "$profile" ] && [ "$(cat "$built_file" 2>/dev/null)" = "$SNAPSHOT" ]; then
      exit 0
    fi
    build ;;
  status) status ;;
  list)
    list_of "$libraries_file"
    list_of "$debs_file" | sed 's/^/deb:/'
    list_of "$rpackages_file" | sed 's/^/r:/' ;;
  -h|--help|help) sed -n '2,22p' "$0" | sed 's/^# \{0,1\}//' ;;
  *) say "gimbal-r: unknown command $cmd (try gimbal-r help)"; exit 2 ;;
esac
