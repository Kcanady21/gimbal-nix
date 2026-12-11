# The packages gimbal-nix pins outside nixpkgs, for nix-update
# (checks/os-weekly/run.sh): `nix-update -f update-attrs.nix <name>` finds
# the newest upstream release, then rewrites the version and hash in the
# package's own file. Add a package here when gimbal-nix starts fetching
# one from its vendor by version.
{ ... }:
let
  flake = builtins.getFlake (toString ../..);
  pkgs = import flake.inputs.nixpkgs {
    system = "x86_64-linux";
    config.allowUnfree = true;
  };
in
{
  # Zen's own Linux tarball (packages/zen.nix); the wrapper's `unwrapped`
  # holds the version and the download.
  zen = (pkgs.callPackage ../../packages/zen.nix { }).unwrapped;
}
