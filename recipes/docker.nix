# The Docker recipe: the service on, and the listed users in its group.
# Group membership goes through users.groups.docker.members, never
# users.users, so a recipe can't create or change an account.
#
# HANDOFF-21 (D19): Docker is NixOS unstable's build, from the
# `nixpkgs-docker` input, with unstable's NixOS module (flake.nix,
# dockerModule). The weekly update moves it only when
# checks/rolling/docker-recipe.nix passes. Docker is a root service and
# runc, which starts containers, has a history of container-escape fixes.
{ config, lib, rollingFor, ... }:
let
  users = config.gimbal.recipes.docker.users;
  # M45: a pinned Docker recipe takes its package from the pinned set;
  # the NixOS module stays Gimbal OS's.
  p = config.gimbal.recipePkgs.docker or rollingFor.docker;
in
{
  options.gimbal.recipes.docker.users = lib.mkOption {
    type = lib.types.listOf lib.types.str;
    default = [ ];
    description = "Users who set up Docker with Gimbal Manager (apps.json).";
  };

  config = lib.mkIf (users != [ ]) {
    virtualisation.docker = {
      enable = true;
      package = p.docker;
    };
    users.groups.docker.members = users;
  };
}
