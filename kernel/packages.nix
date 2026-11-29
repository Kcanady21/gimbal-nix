{ lib, loadKeptPackages }:
pkgs: settings:
let
  latest = pkgs.linuxPackages_latest;
  latestVersion = latest.kernel.version;
  # Earlier installations used an array. An active legacy skip still needs
  # a recorded pin before it can safely retain a kernel.
  skipped =
    if builtins.isList settings then
      builtins.elem latestVersion settings
    else if builtins.isAttrs settings then
      (settings.skip or null) == latestVersion
    else
      throw "Gimbal kernel-skip.json must contain an object.";
  keep = if builtins.isAttrs settings then settings.keep or null else null;
in
if !skipped then
  latest
else if keep == null then
  throw "Gimbal kernel ${latestVersion} is skipped but no kernel to keep is recorded."
else
  let
    version = keep.version or (throw "Gimbal kernel-skip.json is missing keep.version.");
    keptPkgs = loadKeptPackages keep;
    seriesNames = builtins.filter
      (name: builtins.match "linuxPackages_[0-9]+_[0-9]+" name != null)
      (builtins.attrNames keptPkgs);
    matchesVersion = packages:
      let candidate = builtins.tryEval packages.kernel.version;
      in candidate.success && candidate.value == version;
    kept = lib.findFirst matchesVersion null
      ([ keptPkgs.linuxPackages_latest ] ++ map (name: keptPkgs.${name}) seriesNames);
  in
  if kept == null then
    throw "Gimbal kernel ${version} is unavailable in the recorded nixpkgs revision."
  else
    lib.warn "Gimbal kernel ${latestVersion} is skipped; keeping ${version}." kept
