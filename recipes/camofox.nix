# AI8: Camofox, a real browser agents can drive, on this computer only.
# A user service on 127.0.0.1:13302, started by Gimbal Manager and gated by
# ~/.config/gimbal-ai/tools/camofox.on. The browser is in the Nix store
# (packages/camofox), so starting needs no network.
{ config, lib, pkgs, ... }:
let
  users = config.gimbal.recipes.camofox.users;
  # M45: a pinned Camofox recipe builds its packages from the pinned set.
  p = config.gimbal.recipePkgs.camofox or pkgs;
  camofox = p.callPackage ../packages/camofox {
    camoufox = p.callPackage ../packages/camofox/camoufox.nix { };
  };
in
{
  options.gimbal.recipes.camofox.users = lib.mkOption {
    type = lib.types.listOf lib.types.str;
    default = [ ];
    description = "Users who set up Camofox for their AI tools (apps.json).";
  };

  config = lib.mkIf (users != [ ]) {
    environment.systemPackages = [ camofox ];
    systemd.user.services.gimbal-camofox = {
      description = "Camofox for Gimbal's AI tools";
      wantedBy = [ "default.target" ];
      unitConfig = {
        ConditionUser = map (u: "|${u}") users;
        ConditionPathExists = "%h/.config/gimbal-ai/tools/camofox.on";
      };
      serviceConfig = {
        Type = "simple";
        ExecStart = "${camofox}/bin/camofox-browser";
        Restart = "on-failure";
      };
    };
  };
}