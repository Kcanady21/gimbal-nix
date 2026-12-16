# Every verified recipe's module (recipes/index.nix). Each one is off until
# apps.json lists a user for it; apps.nix sets gimbal.recipes.<id>.users.
#
# M41 (D19): a recipe whose NixOS module takes a package (index.nix's
# `package`) takes it from `gimbal.recipePkgs.<id>`, which apps.nix sets to
# the package set for the recipe's version in apps.json: Gimbal OS's own
# nixpkgs ("stable"), NixOS's rolling builds ("latest"), or, for a held
# recipe, the rolling revision it stays on.
{ lib, ... }:
{
  options.gimbal.recipePkgs = lib.mkOption {
    type = lib.types.attrsOf lib.types.raw;
    default = { };
    internal = true;
    description = "The package set each recipe takes its package from (apps.nix, M41).";
  };

  imports = [
    ./camofox.nix
    ./docker.nix
    ./firecrawl.nix
    ./lact.nix
    ./maya.nix
    ./mullvad-vpn.nix
    ./ollama.nix
    ./proton-vpn.nix
    ./r.nix
    ./searxng.nix
    ./steam.nix
    ./syncthing.nix
    ./tailscale.nix
    ./teamviewer.nix
  ];
}
