{ lib }:
let
  select = import ../kernel/select.nix { inherit lib; };
  packages = version: { kernel.version = version; };
  pinned = {
    linuxPackages_latest = packages "7.3.6";
    linuxPackages_7_3 = packages "7.3.6";
    linuxPackages_7_2 = packages "7.2.10";
    linuxPackages_7_1 = throw "end of life";
    linuxPackages_6_18 = packages "6.18.45";
    linuxPackages_testing = packages "8.0-rc1";
  };
  version = pkgs: skipped: (select pkgs skipped).kernel.version;
  refreshed = pinned // { linuxPackages_latest = packages "7.3.7"; };
in
assert version pinned [ ] == "7.3.6";
assert version pinned [ "7.3.5" ] == "7.3.6";
assert version pinned [ "7.3.6" ] == "7.2.10";
assert version pinned [ "7.3.6" "7.2.10" ] == "6.18.45";
assert version refreshed [ "7.3.6" ] == "7.3.7";
assert !(builtins.tryEval (version pinned [ "7.3.6" "7.2.10" "6.18.45" ])).success;
true
