# Gimbal Manager's Settings → Graphics & gaming
# (gimbal-manager-prompts/M28-graphics-and-gaming.md, GG3–GG6).
#
# gimbald writes gaming.json beside configuration.nix (SetGaming), and
# mkInstalledSystem passes its path as `gamingFile`:
#   {"version":1,"gamemode":true,"overlay":false,"geProton":false,
#    "gamescope":false,"steamSession":false}
# Everything is off without the file. Steam's options apply only when the
# Steam recipe is set up (recipes/steam.nix), so a switch never installs
# Steam itself.
{ config, lib, pkgs, gamingFile ? null, ... }:
let
  chosen =
    if gamingFile != null && builtins.pathExists gamingFile
    then builtins.fromJSON (builtins.readFile gamingFile)
    else { };
  on = key: chosen.${key} or false;
  steam = config.gimbal.recipes.steam.users != [ ];
  people = lib.attrNames (lib.filterAttrs (_: u: u.isNormalUser) config.users.users);
in
{
  # Hardware video in words on the page (`vainfo`), for every card.
  environment.systemPackages = [ pkgs.libva-utils ]
    ++ lib.optional (on "overlay") pkgs.mangohud;

  # GameMode: games that ask get full speed; renice needs the group.
  programs.gamemode = lib.mkIf (on "gamemode") {
    enable = true;
    enableRenice = true;
  };
  users.groups.gamemode.members = lib.mkIf (on "gamemode") people;

  programs.gamescope = lib.mkIf (on "gamescope") {
    enable = true;
    capSysNice = true;
  };

  programs.steam = lib.mkIf steam (lib.mkMerge [
    # The overlay only in games started from Steam (Steam's own environment).
    (lib.mkIf (on "overlay") {
      package = pkgs.steam.override { extraEnv.MANGOHUD = "1"; };
    })
    (lib.mkIf (on "geProton") { extraCompatPackages = [ pkgs.proton-ge-bin ]; })
    # A Steam Big Picture session in Gamescope at the login screen (GG5).
    (lib.mkIf (on "steamSession") { gamescopeSession.enable = true; })
  ]);
}
