# Evaluates every app Gimbal OS can install as a NixOS package, as an
# installed system would build it (checks/apps.sh runs this). For each
# attribute: does its derivation evaluate in gimbal-nix's nixpkgs, allowing
# exactly the unfree names apps.nix would allow for it? Nothing is built.
#
# Kyle's desktop, Dec 9, 2026: the welcome offered Discord (its
# `discord-unwrapped` wasn't allowed), RStudio (its Quarto fails a pandoc
# check) and Zotero (its Firefox ESR is marked insecure). One such app in
# apps.json stops every later install, so these are checked before a release.
#
# M41: `resultsLatest` does the same from NixOS's rolling builds
# (nixpkgs-unstable), where "Most up to date" apps come from.
{ gimbalNix, extraAttrs ? [ ] }:
let
  lock = builtins.fromJSON (builtins.readFile (gimbalNix + "/flake.lock"));
  nixpkgsSrc = builtins.fetchTree lock.nodes.${lock.nodes.root.inputs.nixpkgs}.locked;
  latestSrc = builtins.fetchTree lock.nodes.${lock.nodes.root.inputs.nixpkgs-unstable}.locked;
  lib = import (nixpkgsSrc + "/lib");
  hand = lib.attrValues (import (gimbalNix + "/lib/deb-nixpkgs.nix"))
    ++ lib.attrValues (import (gimbalNix + "/lib/flathub-nixpkgs.nix"))
    ++ lib.attrValues (import (gimbalNix + "/lib/appimage-nixpkgs.nix"))
    ++ builtins.filter (e: e ? attr) (lib.attrValues (import (gimbalNix + "/lib/tar-nixpkgs.nix")))
    ++ lib.attrValues (import (gimbalNix + "/lib/install-commands.nix"));
  knownByAttr = lib.listToAttrs (map (e: lib.nameValuePair e.attr e) hand);
  attrs = lib.unique (map (e: e.attr) hand ++ extraAttrs);
  free = import nixpkgsSrc { config.allowUnfree = true; system = "x86_64-linux"; };
  # The names apps.nix allows for one chosen app (see unfreeNames there).
  allowedFor = attr:
    let
      names =
        if knownByAttr ? ${attr}
        then [ (knownByAttr.${attr}.pname or attr) ] ++ (knownByAttr.${attr}.unfree or [ ])
        else [ (lib.getName free.${attr}) ];
    in
    names ++ map (n: "${n}-unwrapped") names;
  one = src: attr:
    let
      allowed = allowedFor attr;
      pkgs = import src {
        system = "x86_64-linux";
        config.allowUnfreePredicate = pkg: builtins.elem (lib.getName pkg) allowed;
      };
      exists = (builtins.tryEval (lib.hasAttrByPath (lib.splitString "." attr) pkgs)).value or false;
      drv = builtins.tryEval (builtins.seq (lib.attrByPath (lib.splitString "." attr) null pkgs).drvPath true);
    in
    {
      inherit attr allowed;
      known = knownByAttr ? ${attr};
      ok = exists && drv.success;
      missing = !exists;
    };
in
{
  results = map (one nixpkgsSrc) attrs;
  resultsLatest = map (one latestSrc) attrs;
  # For the whole-system evaluation: an apps.json entry per app, as gimbald
  # writes them (hand-list apps by attribute; others with pname and unfree).
  entry = channel: attr: { inherit channel; } // (
    if knownByAttr ? ${attr}
    then { inherit attr; name = knownByAttr.${attr}.name; version = ""; insteadOf = ""; }
    else {
      inherit attr;
      name = attr;
      version = free.${attr}.version or "";
      insteadOf = "";
      pname = lib.getName free.${attr};
      unfree = lib.any (l: !(l.free or true)) (lib.toList (free.${attr}.meta.license or [ ]));
    });
  recipes = lib.attrNames (import (gimbalNix + "/recipes/index.nix"));
}
