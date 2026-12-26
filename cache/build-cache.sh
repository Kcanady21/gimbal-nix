#!/usr/bin/env bash
# Build the open-source packages Gimbal OS compiles from source (the flake's
# `gimbal-apps`: Gimbal Files, Text, Terminal, Gimage, Session, Mango, the Xwayland
# build Gimbal's font setup gives, and Gimbal's R with its pak and install
# bridge; the same store paths installed systems use) and write them, with every dependency of theirs
# that cache.nixos.org doesn't have, into a signed Nix binary cache folder.
# Nothing else goes in: no per-machine files, and none of the third-party
# apps gimbal-nix repackages from their vendors' own builds: ChatGPT and
# Claude Desktop are proprietary, and ArtCraft's launcher (Apache-2.0/MIT) is
# open source but already prebuilt by its developers, so caching it gains
# nothing.
#
#   cache/build-cache.sh SECRET_KEY_FILE OUT_DIR
#
# Run it on a NixOS machine (the test VM) from a clean checkout of the commit
# that `stable` points at. OUT_DIR is then published as the whole contents of
# Kcanady21/gimbal-cache (GitHub Pages), replacing what was there.
set -euo pipefail
export LC_ALL=C
key=${1:?secret key file}
out=${2:?output folder}
repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
nix=(nix --extra-experimental-features "nix-command flakes")
[[ -r $key ]] || { echo "build-cache: cannot read $key" >&2; exit 1; }
[[ ! -e $out || -z $(ls -A "$out") ]] || { echo "build-cache: $out is not empty" >&2; exit 1; }

work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
"${nix[@]}" build "path:$repo#gimbal-apps" --out-link "$work/apps"
roots=()
for link in "$work"/apps/*; do roots+=("$(readlink -f "$link")"); done
printf 'apps: %s\n' "${roots[*]##*/}"

"${nix[@]}" path-info -r "${roots[@]}" | sort -u > "$work/closure"
# A path is missing from cache.nixos.org when its .narinfo isn't there.
xargs -P 16 -I{} sh -c '
  h=$(basename "{}" | cut -c1-32)
  code=$(curl -s -o /dev/null -w "%{http_code}" "https://cache.nixos.org/$h.narinfo")
  [ "$code" = 200 ] || echo "{} $code"
' < "$work/closure" > "$work/missing-codes"
if awk '$2 != 404' "$work/missing-codes" | grep -q .; then
  echo "build-cache: cache.nixos.org gave unexpected answers:" >&2
  awk '$2 != 404' "$work/missing-codes" >&2
  exit 1
fi
cut -d' ' -f1 "$work/missing-codes" | sort > "$work/missing"
printf 'closure: %s paths; not in cache.nixos.org: %s\n' "$(wc -l < "$work/closure")" "$(wc -l < "$work/missing")"

sed 's#^/nix/store/[a-z0-9]*-#  #' "$work/missing"

mkdir -p "$out"
# Signs each path as it copies (the binary cache store's secret-key setting).
# nix copy always copies whole closures, so afterwards drop every path that
# cache.nixos.org already serves, and the NAR files only they used.
xargs -a "$work/missing" "${nix[@]}" copy \
  --to "file://$out?compression=zstd&secret-key=$key&parallel-compression=true"
declare -A keep_info=() keep_nar=()
while read -r path; do keep_info["$(basename "$path" | cut -c1-32).narinfo"]=1; done < "$work/missing"
for info in "$out"/*.narinfo; do
  name=${info##*/}
  if [[ -n ${keep_info[$name]:-} ]]; then
    keep_nar["$(sed -n 's/^URL: //p' "$info")"]=1
  else
    rm -f -- "$info"
  fi
done
for nar in "$out"/nar/*; do
  [[ -n ${keep_nar["nar/${nar##*/}"]:-} ]] || rm -f -- "$nar"
done
# Refuse to publish anything outside the list.
[[ $(find "$out" -maxdepth 1 -name '*.narinfo' | wc -l) == $(wc -l < "$work/missing") ]] ||
  { echo "build-cache: narinfo count doesn't match the list" >&2; exit 1; }
# cache.nixos.org (priority 40) is asked first; this cache second.
printf 'StoreDir: /nix/store\nWantMassQuery: 1\nPriority: 41\n' > "$out/nix-cache-info"
# GitHub Pages: serve every file as is.
: > "$out/.nojekyll"
cp "$work/missing" "$out/paths.txt"
printf 'cache: %s, %s narinfo files\n' "$(du -sh "$out" | cut -f1)" "$(find "$out" -maxdepth 1 -name '*.narinfo' | wc -l)"
