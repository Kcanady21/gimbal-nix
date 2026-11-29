{ lib }:
let
  select = import ../kernel/packages.nix {
    inherit lib;
    loadKeptPackages = keep: keep.pkgs;
  };
  packages = version: { kernel.version = version; };
  current.linuxPackages_latest = packages "7.3.6";
  older = {
    linuxPackages_latest = packages "7.3.5";
    linuxPackages_6_18 = packages "6.18.64";
    linuxPackages_7_1 = throw "end of life";
  };
  skip = {
    skip = "7.3.6";
    keep = { version = "7.3.5"; pkgs = older; };
  };
  version = pkgs: settings: (select pkgs settings).kernel.version;
in
assert version current { } == "7.3.6";
assert version current [ ] == "7.3.6";
assert version current { skip = "7.3.5"; keep = throw "stale pin was evaluated"; } == "7.3.6";
assert version current skip == "7.3.5";
assert version current (skip // { keep = skip.keep // { version = "6.18.64"; }; }) == "6.18.64";
assert version { linuxPackages_latest = packages "7.3.7"; } skip == "7.3.7";
assert !(builtins.tryEval (version current { inherit (skip) skip; })).success;
assert !(builtins.tryEval (version current [ "7.3.6" ])).success;
assert !(builtins.tryEval (version current (skip // {
  keep = skip.keep // { version = "7.3.4"; };
}))).success;
true
