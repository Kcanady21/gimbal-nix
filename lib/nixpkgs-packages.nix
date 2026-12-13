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
#
# M41 (D19): apps can also come from NixOS's rolling builds ("Most up to
# date"), so the list adds `latest`: attr -> the rolling branch's version,
# for packages whose version there differs (1,566 packages, 36 KB, for
# 4d32be5 against unstable f13cc22, Dec 13, 2026; a second full list would
# be 3.4 MB). Packages only on the rolling branch (96) aren't listed:
# search offers what Gimbal OS's own nixpkgs has. `latestRelease` is the
# folder under https://releases.nixos.org/nixos/unstable/ for flake.lock's
# nixpkgs-unstable, moved by the weekly update the same way.
{ lib, runCommand, fetchurl, brotli, jq }:
nixpkgsRev: latestRev:
let
  release = {
    name = "nixos-26.11.1731.4d32be5ef474";
    rev = "4d32be5ef474bfdd57d7074c70e61e1f029b62af";
    sha256 = "db8ee1e38ad5e36b06fbc4bcf98f4618994efe7007791123187006137a014d5f";
  };
  latestRelease = {
    name = "nixos-27.05pre1137158.f13cc2263db2";
    rev = "f13cc2263db2091fb4650f8029eb334455cbde33";
    sha256 = "4e0c0aabdd38e47ee00c8c79f38a0a8831e8036d4537b43607dfcf15456c1769";
  };
  # The same packages search keeps, as attr -> version.
  keep = ''
    .packages
    | with_entries(
        select((.key | contains(".") | not)
          and .value.system == "x86_64-linux"
          and ((.value.meta.platforms // ["x86_64-linux"]) | index("x86_64-linux") != null)
          and (.value.meta.broken | not)
          and (.value.meta.insecure | not)
          and (.value.meta.unsupported | not)))
  '';
  latestVersions = builtins.toFile "latest-versions.jq" ''
    ${keep} | map_values(.version)
  '';
  reduce = builtins.toFile "reduce-packages.jq" ''
    ${keep}
    | map_values([
        .pname,
        .version,
        (.meta.description // ""),
        ((.meta.homepage // "") | if type == "array" then (.[0] // "") else . end),
        (.meta.mainProgram // ""),
        (if .meta.unfree then 1 else 0 end)
      ])
    | . as $p
    | {version: 1, rev: $rev, packages: $p,
       latestRev: $latestRev,
       latest: ($latest[0] | with_entries(select($p[.key] != null and $p[.key][1] != .value)))}
  '';
in
assert lib.assertMsg (lib.hasSuffix (builtins.substring 0 12 release.rev) release.name)
  "lib/nixpkgs-packages.nix: release.name ${release.name} isn't the folder for ${release.rev}.";
assert lib.assertMsg (lib.hasSuffix (builtins.substring 0 12 latestRelease.rev) latestRelease.name)
  "lib/nixpkgs-packages.nix: latestRelease.name ${latestRelease.name} isn't the folder for ${latestRelease.rev}.";
assert lib.assertMsg (nixpkgsRev == release.rev) ''
  lib/nixpkgs-packages.nix: its package list is for nixpkgs ${release.rev},
  but flake.lock pins ${nixpkgsRev}. Update `release` from
  https://releases.nixos.org/nixos/26.11/ (the folder ending in
  ${builtins.substring 0 12 nixpkgsRev}): its name, the full revision, and
  packages.json.br's SHA-256.'';
assert lib.assertMsg (latestRev == latestRelease.rev) ''
  lib/nixpkgs-packages.nix: its rolling list is for nixpkgs-unstable
  ${latestRelease.rev}, but flake.lock pins ${latestRev}. Update
  `latestRelease` from https://releases.nixos.org/nixos/unstable/ (the
  folder ending in ${builtins.substring 0 12 latestRev}): its name, the full
  revision, and packages.json.br's SHA-256.'';
runCommand "gimbal-nixpkgs-packages-${builtins.substring 0 7 release.rev}-${builtins.substring 0 7 latestRelease.rev}"
  {
    nativeBuildInputs = [ brotli jq ];
    src = fetchurl {
      url = "https://releases.nixos.org/nixos/26.11/${release.name}/packages.json.br";
      inherit (release) sha256;
    };
    latest = fetchurl {
      url = "https://releases.nixos.org/nixos/unstable/${latestRelease.name}/packages.json.br";
      inherit (latestRelease) sha256;
    };
  } ''
  mkdir -p $out/share/gimbal
  brotli -d -c $latest > latest.json
  jq -c -f ${latestVersions} latest.json > latest-versions.json
  rm latest.json
  brotli -d -c $src > packages.json
  jq -c --arg rev ${release.rev} --arg latestRev ${latestRelease.rev} \
    --slurpfile latest latest-versions.json \
    -f ${reduce} packages.json > $out/share/gimbal/nixpkgs-packages.json
  rm packages.json latest-versions.json
  n=$(jq '.packages | length' $out/share/gimbal/nixpkgs-packages.json)
  [ "$n" -gt 10000 ] || { echo "only $n packages in the list" >&2; exit 1; }
  l=$(jq '.latest | length' $out/share/gimbal/nixpkgs-packages.json)
  [ "$l" -gt 0 ] || { echo "no rolling versions in the list" >&2; exit 1; }
''
