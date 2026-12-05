# The TeamViewer recipe (gimbal-manager-prompts/P5f-smarter-deb-imports.md,
# F3): NixOS's TeamViewer setting, which runs the `teamviewerd` service the
# app needs, with the app. TeamViewer isn't open source; recipes/index.nix
# lists the name apps.nix allows for it.
{ config, lib, ... }:
let
  users = config.gimbal.recipes.teamviewer.users;
in
{
  options.gimbal.recipes.teamviewer.users = lib.mkOption {
    type = lib.types.listOf lib.types.str;
    default = [ ];
    description = "Users who set up TeamViewer with Gimbal Manager (apps.json).";
  };

  config = lib.mkIf (users != [ ]) {
    services.teamviewer.enable = true;
  };
}
