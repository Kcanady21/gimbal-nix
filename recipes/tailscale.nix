# The Tailscale recipe: the service on, and the first listed user as its
# operator (`tailscale set --operator`), so `tailscale up` and the rest work
# without sudo. Tailscale allows one operator.
{ config, lib, ... }:
let
  users = config.gimbal.recipes.tailscale.users;
in
{
  options.gimbal.recipes.tailscale.users = lib.mkOption {
    type = lib.types.listOf lib.types.str;
    default = [ ];
    description = "Users who set up Tailscale with Gimbal Manager (apps.json).";
  };

  config = lib.mkIf (users != [ ]) {
    services.tailscale = {
      enable = true;
      extraSetFlags = [ "--operator=${builtins.head users}" ];
    };
  };
}
