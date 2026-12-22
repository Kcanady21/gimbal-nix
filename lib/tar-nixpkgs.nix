# Tar apps that nixpkgs, a Gimbal recipe, or Gimbal OS itself already has
# (gimbal-manager-prompts/M52-apps-from-a-tar.md, T1): keyed by package.json
# name, desktop id, or lowercased app name.
#
# When Gimbal Manager opens one of these tars it offers the Gimbal/recipe/
# NixOS version first, as for .debs (A10) and AppImages (B7), showing both
# versions so a newer tar is visible.
#
# Entry kinds:
# - `{ attr, name, pname? }`: a nixpkgs package;
# - `{ recipe, name }`: a verified recipe in recipes/index.nix;
# - `{ builtin = "zen", name }`: a package Gimbal OS already ships.
{
  antigravity = { attr = "antigravity-hub"; name = "Antigravity"; pname = "antigravity-hub"; };
  "antigravity-app" = { attr = "antigravity-hub"; name = "Antigravity"; pname = "antigravity-hub"; };
  "jetbrains-toolbox" = { attr = "jetbrains-toolbox"; name = "JetBrains Toolbox"; pname = "jetbrains-toolbox"; };
  "jetbrains toolbox" = { attr = "jetbrains-toolbox"; name = "JetBrains Toolbox"; pname = "jetbrains-toolbox"; };
  syncthing = { recipe = "syncthing"; name = "Syncthing"; };
  zen = { builtin = "zen"; name = "Zen Browser"; };
  "zen browser" = { builtin = "zen"; name = "Zen Browser"; };
}
