# The LACT recipe (M29): LACT's daemon runs as root to read and set the
# graphics card's clocks, power limit and fans, so it's NixOS's own
# services.lact (Flathub's helper script doesn't work on NixOS). On for the
# whole computer once anyone sets it up.
{ config, lib, ... }:
let
  users = config.gimbal.recipes.lact.users;
in
{
  options.gimbal.recipes.lact.users = lib.mkOption {
    type = lib.types.listOf lib.types.str;
    default = [ ];
    description = "Users who set up LACT with Gimbal Manager (apps.json).";
  };

  config = lib.mkIf (users != [ ]) {
    services.lact.enable = true;
  };
}
