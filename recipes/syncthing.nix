# The Syncthing recipe (M29): Syncthing runs as the first person who set it
# up, with their home folder and their own settings
# (~/.config/syncthing), and the web page on this computer only. Its sync
# ports open on home networks only (Settings → Firewall's home zone, M26),
# not on every network. Syncthing runs for one person at a time.
{ config, lib, pkgs, ... }:
let
  users = config.gimbal.recipes.syncthing.users;
  user = builtins.head users;
  home = config.users.users.${user}.home or "/home/${user}";
  # M41: Gimbal OS's nixpkgs or NixOS's rolling builds (apps.nix).
  p = config.gimbal.recipePkgs.syncthing or pkgs;
in
{
  options.gimbal.recipes.syncthing.users = lib.mkOption {
    type = lib.types.listOf lib.types.str;
    default = [ ];
    description = "Users who set up Syncthing with Gimbal Manager (apps.json).";
  };

  config = lib.mkIf (users != [ ]) {
    services.syncthing = {
      enable = true;
      package = p.syncthing;
      inherit user;
      group = "users";
      dataDir = home;
      configDir = "${home}/.config/syncthing";
      openDefaultPorts = false;
      guiAddress = "127.0.0.1:8384";
    };
    # Sync and local discovery, as openDefaultPorts would, home only.
    gimbal.firewall.homePorts = {
      tcp = [ 22000 ];
      udp = [ 22000 21027 ];
    };
  };
}
