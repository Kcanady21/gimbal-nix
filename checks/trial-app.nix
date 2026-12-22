# M50 B3: lib.trialApp, the builder Gimbal Manager's trial launch uses for an
# imported .deb or AppImage before any password.
#   nix build .#checks.x86_64-linux.trial-app
#
# Both kinds evaluate to the same builders apps.nix uses (the .deb's name
# and version, the AppImage's program), in patch and FHS mode. Nothing is
# built: the files aren't in the store, and only the derivations' names
# are read. A failure stops the check with "FAIL: …".
{ pkgs, lib, trialApp }:
let
  deb = trialApp {
    kind = "deb";
    app = {
      id = "demo-tool";
      version = "1.0";
      file = "demo-tool_1.0_amd64.deb";
      sha256 = "0000000000000000000000000000000000000000000000000000000000000000";
      depends = [ "libc6" ];
      mode = "patch";
    };
  };
  fhs = trialApp {
    kind = "deb";
    app = {
      id = "demo-tool";
      version = "1.0";
      file = "demo-tool_1.0_amd64.deb";
      sha256 = "0000000000000000000000000000000000000000000000000000000000000000";
      depends = [ ];
      mode = "fhs";
    };
  };
  image = trialApp {
    kind = "appimage";
    app = {
      id = "com.example.Demo";
      name = "Demo";
      version = "2.0";
      file = "com.example.Demo-2.0.AppImage";
      sha256 = "0000000000000000000000000000000000000000000000000000000000000000";
    };
  };
  tar = trialApp {
    kind = "tar";
    app = {
      id = "demo-tar";
      name = "Demo Tar";
      version = "3.0";
      file = "demo-tar-3.0.tar.gz";
      sha256 = "0000000000000000000000000000000000000000000000000000000000000000";
      program = "bin/demo-tar";
      mode = "patch";
      menu = {
        name = "Demo Tar";
        desktopName = "demo-tar.desktop";
        electron = false;
      };
    };
  };
  check = cond: msg: if cond then msg else throw "FAIL: ${msg}";
  results = [
    (check (lib.hasPrefix "demo-tool" deb.name) "a .deb builds as ${deb.name}")
    (check (fhs.name or "" != "") "the same .deb in FHS mode builds as ${fhs.name}")
    (check (lib.hasInfix "demo" (lib.toLower image.name)) "an AppImage builds as ${image.name}")
    (check (lib.hasPrefix "demo-tar" tar.name) "a tar builds as ${tar.name}")
  ];
in
pkgs.writeText "trial-app.txt" (lib.concatMapStrings (l: "ok: ${l}\n") results)
