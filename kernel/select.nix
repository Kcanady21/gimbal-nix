{ lib }:
pkgs: skip:
let
  latest = pkgs.linuxPackages_latest;
  latestVersion = latest.kernel.version;
  seriesNames = builtins.filter
    (name: builtins.match "linuxPackages_[0-9]+_[0-9]+" name != null)
    (builtins.attrNames pkgs);
  candidates = lib.concatMap (name:
    let
      packages = pkgs.${name};
      version = builtins.tryEval packages.kernel.version;
    in lib.optional (version.success && !(builtins.elem version.value skip)) {
      inherit packages;
      version = version.value;
    }
  ) seriesNames;
  ordered = builtins.sort (a: b: lib.versionOlder b.version a.version) candidates;
in
if !(builtins.elem latestVersion skip) then latest
else if ordered == [ ] then
  throw "Gimbal kernel ${latestVersion} is skipped and no supported, unskipped kernel series is available."
else
  let chosen = builtins.head ordered;
  in lib.warn "Gimbal kernel ${latestVersion} is skipped; using ${chosen.version}." chosen.packages
