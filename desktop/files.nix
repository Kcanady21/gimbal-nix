{ gimbalFiles }:
{ config, lib, pkgs, ... }:
let
  zen = pkgs.callPackage ../packages/zen.nix { };
in
{
  environment.systemPackages = [ gimbalFiles zen ];
  # D-Bus starts Gimbal through the user manager, which does not inherit
  # the GVfs module path that NixOS supplies to PAM login sessions.
  environment.etc."environment.d/60-gimbal-files-gvfs.conf".text =
    lib.mkIf config.services.gvfs.enable ''
      GIO_EXTRA_MODULES=${lib.concatStringsSep ":" (lib.toList config.environment.sessionVariables.GIO_EXTRA_MODULES)}
    '';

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
