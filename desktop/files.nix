{ pkgs, ... }:
let
  gimbalFiles = pkgs.callPackage ../packages/gimbal-files.nix { };
  zen = pkgs.callPackage ../packages/zen.nix { };
in
{
  environment.systemPackages = [ gimbalFiles zen ];
  xdg.portal = {
    extraPortals = [ gimbalFiles ];
    config.mango."org.freedesktop.impl.portal.FileChooser" = [ "gimbal" "gtk" ];
  };

  xdg.mime.defaultApplications = {
    "inode/directory" = "io.github.kcanady21.GimbalFiles.desktop";
    "x-scheme-handler/http" = "zen.desktop";
    "x-scheme-handler/https" = "zen.desktop";
    "text/html" = "zen.desktop";
    "application/xhtml+xml" = "zen.desktop";
    "application/pdf" = "zen.desktop";
  };
}
