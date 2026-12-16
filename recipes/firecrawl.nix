# AI8c (AI-D21): Firecrawl on this computer, for reading pages into clean text,
# with Camoufox as its browser. It runs in Docker as the person: a user unit
# started by Gimbal Manager and gated by ~/.config/gimbal-ai/tools/firecrawl.on,
# like Camofox and SearXNG. Its images come from the Nix store
# (packages/firecrawl), so starting needs no network and never pulls. Nothing
# is published: the director reaches Firecrawl only through a 0600 Unix
# socket in the person's runtime folder.
#
# Setting it up also sets up Docker for the same people (the Store's plan
# says so): Firecrawl's own supported way to run is Docker Compose.
{ config, lib, pkgs, ... }:
let
  users = config.gimbal.recipes.firecrawl.users;
  # M45: a pinned Firecrawl recipe builds its packages from the pinned set.
  p = config.gimbal.recipePkgs.firecrawl or pkgs;
  camoufox = p.callPackage ../packages/camofox/camoufox.nix { };
  firecrawl = p.callPackage ../packages/firecrawl {
    inherit camoufox;
    camofox = p.callPackage ../packages/camofox { inherit camoufox; };
    docker = config.virtualisation.docker.package;
  };
in
{
  options.gimbal.recipes.firecrawl.users = lib.mkOption {
    type = lib.types.listOf lib.types.str;
    default = [ ];
    description = "Users who set up Firecrawl for their AI tools (apps.json).";
  };

  config = lib.mkIf (users != [ ]) {
    gimbal.recipes.docker.users = users;
    systemd.user.services.gimbal-firecrawl = {
      description = "Firecrawl for Gimbal's AI tools";
      wantedBy = [ "default.target" ];
      unitConfig = {
        ConditionUser = map (u: "|${u}") users;
        ConditionPathExists = "%h/.config/gimbal-ai/tools/firecrawl.on";
      };
      serviceConfig = {
        Type = "simple";
        ExecStart = lib.getExe firecrawl.start;
        ExecStop = lib.getExe firecrawl.stop;
        Restart = "on-failure";
        RestartSec = 10;
        # The first start loads the images from the Nix store into Docker.
        TimeoutStartSec = 300;
        TimeoutStopSec = 60;
      };
    };
  };
}
