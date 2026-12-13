# M41 (D19): "Most up to date" and "Stable" apps, evaluated on an installed
# system (checks/apps-channels/: apps.json and apps-held.json).
#   nix build .#checks.x86_64-linux.apps-channels
#
# Each app must come from the package set its entry asks for:
# - a latest app (OpenCode) and an unfree latest app (Discord) from NixOS's
#   rolling builds (appsPkgs, with this system's unfree names allowed);
# - a stable app (uv) and an app with no channel (zoxide, as installed
#   before M41) from Gimbal OS's nixpkgs;
# - a latest recipe (Ollama) with its module's package from the rolling
#   builds, and a recipe with no channel (Proton VPN) from Gimbal OS's;
# - a held app (OrcaSlicer) from the revision apps-held.json names.
# And the Store's index must carry both versions. Everything is decided at
# evaluation; a failure stops the check with "FAIL: …". Nothing is built
# but the result file.
{ pkgs, lib, installed }:
let
  cfg = installed.config;
  stable = installed.pkgs;
  latest = installed._module.args.appsPkgs;
  heldRev = (lib.importJSON ./apps-channels/apps-held.json).orca-slicer;
  heldSet = import
    (builtins.fetchTree { type = "github"; owner = "NixOS"; repo = "nixpkgs"; inherit (heldRev) rev narHash; })
    { system = "x86_64-linux"; };
  outs = map (p: p.outPath) cfg.environment.systemPackages;
  has = p: builtins.elem p.outPath outs;
  check = cond: msg: if cond then msg else throw "FAIL: ${msg}";
  results = [
    (check (latest.opencode.version != stable.opencode.version)
      "OpenCode's two versions differ (${stable.opencode.version}, ${latest.opencode.version}), so the check means something")
    (check (has latest.opencode && !(has stable.opencode))
      "latest OpenCode is the rolling one, ${latest.opencode.version}")
    (check (has latest.discord && !(has stable.discord))
      "latest Discord, not open source, is the rolling one, ${latest.discord.version}")
    (check (has stable.uv) "stable uv is Gimbal OS's, ${stable.uv.version}")
    (check (has stable.zoxide && !(has latest.zoxide))
      "zoxide, with no channel, is Gimbal OS's ${stable.zoxide.version}, not the rolling ${latest.zoxide.version}")
    (check (cfg.services.ollama.package.outPath == latest.ollama-vulkan.outPath)
      "the latest Ollama recipe runs the rolling ollama-vulkan, ${latest.ollama-vulkan.version}")
    (check (has stable.proton-vpn)
      "the Proton VPN recipe with no channel installs Gimbal OS's proton-vpn, ${stable.proton-vpn.version}")
    (check (has heldSet.orca-slicer && !(has latest.orca-slicer))
      "held OrcaSlicer is ${heldSet.orca-slicer.version} from ${builtins.substring 0 7 heldRev.rev}, not the rolling ${latest.orca-slicer.version}")
  ];
  index = builtins.fromJSON (builtins.readFile
    "${lib.findFirst (p: p.name == "nixpkgs-apps.json") (throw "FAIL: no index") cfg.environment.systemPackages}/share/gimbal/nixpkgs-apps.json");
  ollama = index.recipes.ollama;
  indexResults = [
    (check (ollama.version == stable.ollama-vulkan.version && ollama.latestVersion == latest.ollama-vulkan.version)
      "the index gives Ollama's versions: ${ollama.version} and ${ollama.latestVersion}")
    (check (index.recipes.docker ? package == false) "Docker's recipe offers no choice (always rolling)")
    (check (index.noChoice == [ "R" ]) "R offers no choice")
  ];
in
pkgs.writeText "apps-channels.txt" (lib.concatMapStrings (l: "ok: ${l}\n") (results ++ indexResults))
