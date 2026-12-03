# The apps a user installed with Gimbal Manager (architecture section 6;
# gimbal-manager-prompts/SCOPE-APPS.md). gimbald writes apps.json beside the
# machine's configuration.nix; mkInstalledSystem passes its path as
# `appsFile`. The VM and the installer USB have none.
{ config, lib, pkgs, appsFile ? null, ... }:
let
  apps =
    if appsFile != null && builtins.pathExists appsFile
    then builtins.fromJSON (builtins.readFile appsFile)
    else { version = 1; debs = [ ]; };
  debApp = pkgs.callPackage ./lib/deb-app.nix { };
in
{
  assertions = [{
    assertion = (apps.version or 1) <= 1;
    message = "apps.json uses schema ${toString (apps.version or 1)}, newer than this Gimbal OS understands. Update Gimbal OS.";
  }];

  environment.systemPackages = map debApp (apps.debs or [ ]);
}
