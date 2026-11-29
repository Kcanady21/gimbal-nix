{ config, pkgs, ... }:
let
  gimbalFiles = pkgs.callPackage ../packages/gimbal-files.nix { };
in
{
  environment.systemPackages = [ gimbalFiles ];
  xdg.portal = {
    extraPortals = [ gimbalFiles ];
    config.mango."org.freedesktop.impl.portal.FileChooser" = [ "gimbal" "gtk" ];
  };

  home-manager.users.${config.gimbal.user}.xdg.mimeApps = {
    enable = true;
    defaultApplications."inode/directory" = "io.github.kcanady21.GimbalFiles.desktop";
  };
}
