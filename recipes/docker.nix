# The Docker recipe: the service on, and the listed users in its group.
# Group membership goes through users.groups.docker.members, never
# users.users, so a recipe can't create or change an account.
{ config, lib, ... }:
let
  users = config.gimbal.recipes.docker.users;
in
{
  options.gimbal.recipes.docker.users = lib.mkOption {
    type = lib.types.listOf lib.types.str;
    default = [ ];
    description = "Users who set up Docker with Gimbal Manager (apps.json).";
  };

  config = lib.mkIf (users != [ ]) {
    virtualisation.docker.enable = true;
    users.groups.docker.members = users;
  };
}
