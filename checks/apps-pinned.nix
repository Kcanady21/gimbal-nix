# M45: pinned Library apps (checks/apps-pinned/: apps.json, apps-held.json
# and apps-pinned.json).
#   nix build .#checks.x86_64-linux.apps-pinned
#
# A pinned app takes its package from its pinned revision even when its
# channel moved (OpenCode, "latest", pinned to Gimbal OS's stable set), an
# unpinned latest app follows the rolling set (Discord), a pin beats a hold
# (OrcaSlicer is held in apps-held.json but pinned to stable), Docker and
# Tailscale take the pinned set's package with their modules unchanged, and
# an install command's translated packages come from its pinned set. The
# index names the package sets it came from. Everything is decided at
# evaluation; nothing is built. A failure stops the check with "FAIL: …".
{ pkgs, lib, installed }:
let
  cfg = installed.config;
  stable = installed.pkgs;
  latest = installed._module.args.appsPkgs;
  rolling = installed._module.args.rollingFor;
  index = builtins.fromJSON (builtins.readFile
    "${lib.findFirst (p: p.name == "nixpkgs-apps.json") (throw "FAIL: no index") cfg.environment.systemPackages}/share/gimbal/nixpkgs-apps.json");
  stableRev = index.inputs.nixpkgs;
  unstableRev = index.inputs.nixpkgs-unstable;
  fetchSet = s: import
    (builtins.fetchTree { type = "github"; owner = "NixOS"; repo = "nixpkgs"; inherit (s) rev narHash; })
    { system = "x86_64-linux"; config = cfg.nixpkgs.config; };
  stableSet = fetchSet stableRev;
  unstableSet = fetchSet unstableRev;
  heldRev = (builtins.fromJSON (builtins.readFile ./apps-pinned/apps-held.json)).orca-slicer;
  heldSet = import
    (builtins.fetchTree { type = "github"; owner = "NixOS"; repo = "nixpkgs"; inherit (heldRev) rev narHash; })
    { system = "x86_64-linux"; };
  outs = map (p: p.outPath or "") cfg.environment.systemPackages;
  has = p: builtins.elem p.outPath outs;
  check = cond: msg: if cond then msg else throw "FAIL: ${msg}";
  results = [
    (check (stable.opencode.outPath != latest.opencode.outPath)
      "OpenCode's two versions differ (${stable.opencode.version}, ${latest.opencode.version}), so the check means something")
    (check (has stableSet.opencode && !(has latest.opencode))
      "pinned OpenCode is the stable set's ${stableSet.opencode.version}, not the rolling ${latest.opencode.version}")
    (check (has latest.discord && !(has stable.discord))
      "unpinned latest Discord moves with the rolling set, ${latest.discord.version}")
    (check (has heldSet.orca-slicer && !(has stable.orca-slicer))
      "pinned held OrcaSlicer keeps the held set's store path (${heldSet.orca-slicer.version}; stable is ${stable.orca-slicer.version}; the paths differ: ${heldSet.orca-slicer.outPath} vs ${stable.orca-slicer.outPath})")
    (check (cfg.virtualisation.docker.package.outPath == stableSet.docker.outPath)
      "pinned Docker's package is the pinned set's ${stableSet.docker.version}")
    (check (cfg.services.tailscale.package.outPath == stableSet.tailscale.outPath)
      "pinned Tailscale's package is the pinned set's ${stableSet.tailscale.version}")
    (check (has unstableSet.ripgrep && !(has stable.ripgrep))
      "pinned install command's ripgrep is from its pinned set")
    (check (stableSet.docker.outPath != rolling.docker.docker.outPath)
      "Docker's pinned set differs from the rolling one, so the check means something")
    (check (index.inputs ? nixpkgs && index.inputs.nixpkgs.rev == stableRev.rev && index.inputs ? nixpkgs-unstable)
      "the index carries the package sets' revisions")
    (check (index.recipes.docker.version or "" != "" && index.recipes.docker ? package == false)
      "the index gives Docker's version without offering a channel choice")
    (check (index.debPackages.ripgrep.packages or [ ] != [ ]
        && builtins.head index.debPackages.ripgrep.packages == { name = "ripgrep"; version = stable.ripgrep.version; })
      "the index carries translated packages' names and versions (ripgrep ${stable.ripgrep.version})")
  ];
in
pkgs.writeText "apps-pinned.txt" (lib.concatMapStrings (l: "ok: ${l}\n") results)
