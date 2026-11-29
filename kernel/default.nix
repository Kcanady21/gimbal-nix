{ lib, pkgs, kernelSkipFile, ... }:
let
  settings =
    if builtins.pathExists kernelSkipFile then
      builtins.fromJSON (builtins.readFile kernelSkipFile)
    else
      { };
  loadKeptPackages = { rev, narHash, ... }:
    let
      source = builtins.fetchTree {
        type = "github";
        owner = "NixOS";
        repo = "nixpkgs";
        inherit rev narHash;
      };
    in
    import source.outPath { inherit (pkgs.stdenv.hostPlatform) system; };
in
{
  # Additional kernel modules should also use config.boot.kernelPackages so
  # their ABI follows the selected kernel.
  boot.kernelPackages = import ./packages.nix { inherit lib loadKeptPackages; } pkgs settings;
}
