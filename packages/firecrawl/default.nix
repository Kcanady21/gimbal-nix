# AI8c: Firecrawl on this computer, with Camoufox as its browser.
#   nix build .#firecrawl-stack   (the compose file, the images, start/stop)
{ lib, callPackage, linkFarm, dockerTools, socat, cacert, writeText,
  writeShellApplication, coreutils, docker, camofox, camoufox }:
let
  browser = callPackage ./browser { inherit camofox camoufox; };
  images = import ./images.nix { inherit dockerTools socat cacert browser; };
  compose = import ./compose.nix { inherit writeText images; };
  run = import ./run.nix { inherit writeShellApplication coreutils docker images compose; };
in
{
  inherit browser images compose;
  inherit (run) start stop;
  inherit (images) version;
  stack = linkFarm "gimbal-firecrawl-stack" ([
    { name = "compose.json"; path = compose.file; }
    { name = "bin/gimbal-firecrawl-start"; path = lib.getExe run.start; }
    { name = "bin/gimbal-firecrawl-stop"; path = lib.getExe run.stop; }
  ] ++ map (n: { name = "images/${n}"; path = images.${n}; })
    [ "api" "postgres" "redis" "rabbitmq" "browser" "gate" ]);
}
