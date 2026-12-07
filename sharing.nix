# Gimbal Manager's Settings → Sharing (gimbal-manager-prompts/M21-sharing.md).
# gimbald writes sharing.json beside configuration.nix, and mkInstalledSystem
# passes its path as `sharingFile`. Each value it has wins over the
# machine's own lines (mkOverride 90, as computer.json's do: the laptop's
# configuration.nix has its own services.openssh block):
# - "ssh": remote login. Always keys only, whoever turned it on;
# - "folders": Samba as a standalone server with usershares (the person
#   shares folders with `net usershare`, no root), wsdd for Windows'
#   network view, the firewall for both. Shares need a sharing password
#   (gimbald's SetSharingPassword, smbpasswd). The usershare folder is
#   1770 root:users, sticky: `users` is every person's own group on NixOS,
#   so it works in the session that turned sharing on. (A `sambashare`
#   group added by the switch only reaches the next login, so sharing a
#   folder failed right after turning this on; 1777 Samba refuses, "writable
#   by anyone"; build VM.) `usershare owner only` lets each person share
#   only folders they own;
# - "remote-desktop": Sunshine for Moonlight. `capture = wlr`: without it
#   Sunshine stalls on Mango looking for a RemoteDesktop portal (build VM,
#   m21-logs); its web page only from this computer.
{ config, lib, sharingFile ? null, ... }:
let
  chosen =
    if sharingFile != null && builtins.pathExists sharingFile
    then builtins.fromJSON (builtins.readFile sharingFile)
    else null;
  get = key: if chosen == null then null else chosen.${key} or null;
  ssh = get "ssh";
  folders = get "folders";
  desktop = get "remote-desktop";
in
{
  config = lib.mkMerge [
    (lib.mkIf (ssh != null) {
      services.openssh.enable = lib.mkOverride 90 ssh;
    })
    (lib.mkIf config.services.openssh.enable {
      services.openssh.settings = {
        PasswordAuthentication = lib.mkOverride 90 false;
        KbdInteractiveAuthentication = lib.mkOverride 90 false;
        PermitRootLogin = lib.mkOverride 90 "prohibit-password";
      };
    })
    (lib.mkIf (folders == true) {
      services.samba = {
        enable = true;
        openFirewall = true;
        settings.global = {
          "server role" = "standalone server";
          "usershare path" = "/var/lib/samba/usershares";
          "usershare max shares" = "100";
          "usershare allow guests" = "no";
          "usershare owner only" = "yes";
        };
      };
      services.samba-wsdd = {
        enable = true;
        openFirewall = true;
      };
      systemd.tmpfiles.rules = [ "d /var/lib/samba/usershares 1770 root users -" ];
      # gimbald sets the sharing password with Samba's own tool.
      systemd.services.gimbald.environment.GIMBALD_SMBPASSWD =
        "${config.services.samba.package}/bin/smbpasswd";
    })
    (lib.mkIf (desktop == true) {
      services.sunshine = {
        enable = true;
        autoStart = true;
        capSysAdmin = true;
        openFirewall = true;
        settings = {
          capture = "wlr";
          origin_web_ui_allowed = "pc";
        };
      };
    })
  ];
}
