# M49: an app built from a project's own flake (checks/apps-flakes/: apps.json
# with PengVIn's flake at one commit, and bad/ with a local path).
#   nix build .#checks.x86_64-linux.apps-flakes
#
# The locked flake's package is on the system, its menu entry runs the
# package's program with the entry's words, and an entry naming a local
# path fails evaluation instead of building anything. PengVIn's flake is
# fetched at evaluation (like apps-pinned's package sets); nothing is built
# (the menu entry's text is read from its derivation, never its file).
# A failure stops the check with "FAIL: …".
{ pkgs, lib, installed, bad }:
let
  cfg = installed.config;
  pengvin = (builtins.getFlake
    "git+https://iris.radicle.network/z2K8fticzSEZb5PF9YDFk2GHY3V3b.git?rev=9293224623de3e6800214d2cdaad20cc475cdb5d"
  ).packages.x86_64-linux.pengvin;
  # The package as it's installed: PengVIn's own, started in its room (M51).
  roomed = lib.findFirst (p: (p.flakePackage.outPath or "") == pengvin.outPath) null
    cfg.environment.systemPackages;
  outs = map (p: p.outPath or "") cfg.environment.systemPackages;
  item = lib.findFirst (p: (p.name or "") == "flake-pengvin.desktop") null cfg.environment.systemPackages;
  # The entry's text from its derivation, not its file: reading the file
  # would build the item, and with it PengVIn itself.
  itemText = builtins.unsafeDiscardStringContext (item.drvAttrs.text or "");
  roomedPath = builtins.unsafeDiscardStringContext (roomed.outPath or "none");
  badEval = builtins.tryEval (builtins.deepSeq
    (map (p: p.outPath or "") bad.config.environment.systemPackages) true);
  check = cond: msg: if cond then msg else throw "FAIL: ${msg}";
  results = [
    (check (roomed != null && !(builtins.elem pengvin.outPath outs))
      "PengVIn's package (${pengvin.name}) from its locked flake is on the system, started in its room")
    (check (item != null && lib.hasInfix "Exec=${roomedPath}/bin/pengvin gui" itemText
        && lib.hasInfix "Name=PengVIn" itemText)
      "its menu entry runs its room's pengvin gui")
    (check (!badEval.success)
      "an entry with a local path (path:/etc) fails evaluation")
  ];
in
pkgs.writeText "apps-flakes.txt" (lib.concatMapStrings (l: "ok: ${l}\n") results)
