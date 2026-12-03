# The apps a user installed with Gimbal Manager (architecture section 6;
# gimbal-manager-prompts/SCOPE-APPS.md). gimbald writes apps.json beside the
# machine's configuration.nix; mkInstalledSystem passes its path as
# `appsFile`. The VM and the installer USB have none.
#
# apps.json has three lists:
# - `debs`: imported .deb files, built by lib/deb-app.nix;
# - `nixpkgs`: the NixOS versions chosen instead of a .deb (A10) or an
#   install command (P6a). Only attributes from lib/deb-nixpkgs.nix and
#   lib/install-commands.nix are accepted, and only those chosen are allowed
#   when unfree;
# - `recipes`: verified recipes (recipes/, P6c1) and the users who set each
#   one up. Only ids in recipes/index.nix are accepted.
#
# This module also installs the index Gimbal Manager reads to offer the
# NixOS version (share/gimbal/nixpkgs-apps.json), and makes Gimbal Manager
# the app that opens .deb files.
{ config, lib, pkgs, appsFile ? null, ... }:
let
  apps =
    if appsFile != null && builtins.pathExists appsFile
    then builtins.fromJSON (builtins.readFile appsFile)
    else { version = 1; debs = [ ]; nixpkgs = [ ]; recipes = [ ]; };
  debApp = pkgs.callPackage ./lib/deb-app.nix { };

  known = import ./lib/deb-nixpkgs.nix;
  commands = import ./lib/install-commands.nix;
  knownByAttr = lib.listToAttrs (map (e: lib.nameValuePair e.attr e)
    (lib.attrValues known ++ lib.attrValues commands));
  chosen = apps.nixpkgs or [ ];
  recipes = import ./recipes/index.nix;
  chosenRecipes = apps.recipes or [ ];
  unknownRecipes = lib.filter (r: !(recipes ? ${r.id})) chosenRecipes;
  knownRecipes = lib.filter (r: recipes ? ${r.id} && (r.users or [ ]) != [ ]) chosenRecipes;
  unknown = lib.filter (n: !(knownByAttr ? ${n.attr})) chosen;
  chosenKnown = lib.filter (n: knownByAttr ? ${n.attr}) chosen;
  # The names allowUnfreePredicate sees: taken from the hand list, not from
  # the packages, so the check never needs pkgs (which depends on it).
  unfreeAllowed = map (n: knownByAttr.${n.attr}.pname or n.attr) chosenKnown;

  # One index entry: the app's version, description and licence from
  # Gimbal's own nixpkgs. A package nixpkgs dropped is left out.
  entry = e:
    let
      found = builtins.tryEval (lib.attrByPath (lib.splitString "." e.attr) null pkgs);
      p = if found.success then found.value else null;
      field = f: d: let r = builtins.tryEval (f p); in if r.success then r.value else d;
    in
    if p == null then null else {
      inherit (e) attr name;
      version = field (x: x.version or "") "";
      description = field (x: x.meta.description or "") "";
      unfree = field (x: lib.any (l: !(l.free or true)) (lib.toList (x.meta.license or [ ]))) false;
      selfUpdating = e.selfUpdating or false;
    };
  index = pkgs.writeTextDir "share/gimbal/nixpkgs-apps.json" (builtins.toJSON {
    version = 1;
    apps = lib.filterAttrs (_: v: v != null) (lib.mapAttrs (_: entry) known);
    commands = lib.filterAttrs (_: v: v != null) (lib.mapAttrs (_: entry) commands);
    inherit recipes;
  });
in
{
  imports = [ ./recipes ];

  assertions = [
    {
      assertion = (apps.version or 1) <= 1;
      message = "apps.json uses schema ${toString (apps.version or 1)}, newer than this Gimbal OS understands. Update Gimbal OS.";
    }
    {
      assertion = unknown == [ ];
      message = "apps.json lists NixOS apps Gimbal doesn't offer: ${lib.concatMapStringsSep ", " (n: n.attr) unknown}.";
    }
    {
      assertion = unknownRecipes == [ ];
      message = "apps.json lists recipes Gimbal doesn't have: ${lib.concatMapStringsSep ", " (r: r.id) unknownRecipes}.";
    }
  ];

  gimbal.recipes = lib.listToAttrs (map (r: lib.nameValuePair r.id { inherit (r) users; }) knownRecipes);

  environment.systemPackages =
    map debApp (apps.debs or [ ])
    ++ map (n: lib.attrByPath (lib.splitString "." n.attr) null pkgs) chosenKnown
    ++ [ index ];
  environment.pathsToLink = [ "/share/gimbal" ];

  # Always defined (home-manager reads it): with nothing chosen it allows
  # nothing, as before.
  nixpkgs.config.allowUnfreePredicate = pkg: builtins.elem (lib.getName pkg) unfreeAllowed;

  # Double-clicking a .deb opens Gimbal Manager's preview (P4).
  xdg.mime.defaultApplications."application/vnd.debian.binary-package" =
    "io.github.kcanady21.GimbalManager.desktop";
}
