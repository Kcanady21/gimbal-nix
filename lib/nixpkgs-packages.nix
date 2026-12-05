# The NixOS packages Gimbal Manager's search knows
# (gimbal-manager-prompts/P5b-flatpaks-and-search.md, F11), installed as
# share/gimbal/nixpkgs-packages.json.
#
# Searching nixpkgs live (`nix search`) took 38 s and 4.5 GB of memory the
# first time in the build VM (Dec 4, 2026). Every revision Gimbal pins is a
# nixos-26.11 channel release, and the channel publishes the whole package
# list for it, so this file fetches that list (10.6 MB, brotli) and keeps
# only what search needs: top-level x86_64-linux packages that aren't
# broken, insecure or unsupported, as
#   attr -> [pname, version, description, homepage, mainProgram, unfree (0/1)]
# (3.4 MB, 24,568 packages for 8ce6465). It's in the Gimbal cache
# (gimbal-apps in flake.nix), so machines download it instead of building it.
#
# A nixpkgs bump must update `release` below: the folder under
# https://releases.nixos.org/nixos/26.11/ ending in the new revision's first
# 12 characters, its full revision, and packages.json.br's SHA-256 (the
# folder has packages.json.br.sha256). The build fails with that message if
# it's forgotten.
{ lib, runCommand, fetchurl, brotli, jq }:
nixpkgsRev:
let
  release = {
    name = "nixos-26.11beta392.8ce6465c7afa";
    rev = "8ce6465c7afa9179ae4f6d785e1f06dc1a5a6862";
    sha256 = "de60ef42c199fd47fa2491277befa864bb0798a7078f88f568b76668ca482b08";
  };
  reduce = builtins.toFile "reduce-packages.jq" ''
    .packages
    | with_entries(
        select((.key | contains(".") | not)
          and .value.system == "x86_64-linux"
          and ((.value.meta.platforms // ["x86_64-linux"]) | index("x86_64-linux") != null)
          and (.value.meta.broken | not)
          and (.value.meta.insecure | not)
          and (.value.meta.unsupported | not))
        | .value = [
            .value.pname,
            .value.version,
            (.value.meta.description // ""),
            ((.value.meta.homepage // "") | if type == "array" then (.[0] // "") else . end),
            (.value.meta.mainProgram // ""),
            (if .value.meta.unfree then 1 else 0 end)
          ])
    | {version: 1, rev: $rev, packages: .}
  '';
in
assert lib.assertMsg (lib.hasSuffix (builtins.substring 0 12 release.rev) release.name)
  "lib/nixpkgs-packages.nix: release.name ${release.name} isn't the folder for ${release.rev}.";
assert lib.assertMsg (nixpkgsRev == release.rev) ''
  lib/nixpkgs-packages.nix: its package list is for nixpkgs ${release.rev},
  but flake.lock pins ${nixpkgsRev}. Update `release` from
  https://releases.nixos.org/nixos/26.11/ (the folder ending in
  ${builtins.substring 0 12 nixpkgsRev}): its name, the full revision, and
  packages.json.br's SHA-256.'';
runCommand "gimbal-nixpkgs-packages-${builtins.substring 0 7 release.rev}"
  {
    nativeBuildInputs = [ brotli jq ];
    src = fetchurl {
      url = "https://releases.nixos.org/nixos/26.11/${release.name}/packages.json.br";
      inherit (release) sha256;
    };
  } ''
  mkdir -p $out/share/gimbal
  brotli -d -c $src > packages.json
  jq -c --arg rev ${release.rev} -f ${reduce} packages.json > $out/share/gimbal/nixpkgs-packages.json
  rm packages.json
  n=$(jq '.packages | length' $out/share/gimbal/nixpkgs-packages.json)
  [ "$n" -gt 10000 ] || { echo "only $n packages in the list" >&2; exit 1; }
''
