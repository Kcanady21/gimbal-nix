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
#   one up. Only ids in recipes/index.nix are accepted;
# - `appimages`: imported AppImages, built by lib/appimage-app.nix (P5a);
#   ids may not clash with `debs` (gimbald's Remove looks in every list);
# - `translated`: what an install command's `apt-get install` lines became
#   (P6c2), by Debian package name: programs from lib/deb-programs.nix go
#   on the system, libraries from lib/deb-depends.nix go to nix-ld. Only
#   names in those two lists are accepted. An entry may also list nixpkgs
#   attributes the assistant picked (`packages` on the system, `libraries`
#   to nix-ld, P6c3); gimbald checked each one, and this module refuses any
#   that doesn't exist. Unfree ones fail the build: they aren't allowed.
#
# This module also installs the index Gimbal Manager reads to offer the
# NixOS version (share/gimbal/nixpkgs-apps.json), and makes Gimbal Manager
# the app that opens .deb files and AppImages.
{ config, lib, pkgs, appsFile ? null, ... }:
let
  apps =
    if appsFile != null && builtins.pathExists appsFile
    then builtins.fromJSON (builtins.readFile appsFile)
    else { version = 1; debs = [ ]; nixpkgs = [ ]; recipes = [ ]; translated = [ ]; };
  debApp = pkgs.callPackage ./lib/deb-app.nix { };
  appImageApp = pkgs.callPackage ./lib/appimage-app.nix { };
  appimages = apps.appimages or [ ];
  debIds = map (d: d.id) (apps.debs or [ ]);
  clashingAppimages = lib.filter (a: builtins.elem a.id debIds) appimages;

  known = import ./lib/deb-nixpkgs.nix;
  commands = import ./lib/install-commands.nix;
  knownAppimages = import ./lib/appimage-nixpkgs.nix;
  knownByAttr = lib.listToAttrs (map (e: lib.nameValuePair e.attr e)
    (lib.attrValues known ++ lib.attrValues commands ++ lib.attrValues knownAppimages));
  chosen = apps.nixpkgs or [ ];
  recipes = import ./recipes/index.nix;
  chosenRecipes = apps.recipes or [ ];
  unknownRecipes = lib.filter (r: !(recipes ? ${r.id})) chosenRecipes;
  knownRecipes = lib.filter (r: recipes ? ${r.id} && (r.users or [ ]) != [ ]) chosenRecipes;

  # Install-command translation (P6c2): Debian names -> nixpkgs.
  debPrograms = import ./lib/deb-programs.nix pkgs;
  debLibraries = import ./lib/deb-depends.nix pkgs;
  translatedNames = lib.concatMap (t: t.debs or [ ]) (apps.translated or [ ]);
  unknownDebs = lib.filter (n: !(debPrograms ? ${n} || debLibraries ? ${n})) translatedNames;
  translatedPrograms = lib.concatMap (n: debPrograms.${n} or [ ]) translatedNames;
  translatedLibraries = lib.concatMap
    (n: if debPrograms ? ${n} then [ ] else debLibraries.${n} or [ ]) translatedNames;
  # The assistant's picks, by attribute.
  attrOf = a: lib.attrByPath (lib.splitString "." a) null pkgs;
  pickedPackages = lib.concatMap (t: t.packages or [ ]) (apps.translated or [ ]);
  pickedLibraries = lib.concatMap (t: t.libraries or [ ]) (apps.translated or [ ]);
  missingPicks = lib.filter (a: attrOf a == null) (pickedPackages ++ pickedLibraries);
  # The index's view: what each name installs, and whether it's a library
  # (nix-ld) or already part of every Gimbal OS (`base`, an empty list).
  # Names whose packages don't evaluate are left out.
  debEntry = kind: list:
    let
      names = builtins.tryEval (map (p: p.name) list);
    in
    if !names.success then null
    else { kind = if list == [ ] then "base" else kind; provides = names.value; };
  debIndex = lib.filterAttrs (_: v: v != null)
    (lib.mapAttrs (_: debEntry "library") debLibraries
      // lib.mapAttrs (_: debEntry "program") debPrograms);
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
    } // lib.optionalAttrs (e ? vars) { inherit (e) vars; }
      // lib.optionalAttrs (e ? distro) { inherit (e) distro; };
  index = pkgs.writeTextDir "share/gimbal/nixpkgs-apps.json" (builtins.toJSON {
    version = 1;
    apps = lib.filterAttrs (_: v: v != null) (lib.mapAttrs (_: entry) known);
    commands = lib.filterAttrs (_: v: v != null) (lib.mapAttrs (_: entry) commands);
    appimages = lib.filterAttrs (_: v: v != null) (lib.mapAttrs (_: entry) knownAppimages);
    inherit recipes;
    debPackages = debIndex;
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
      assertion = unknownDebs == [ ];
      message = "apps.json asks for Debian packages Gimbal can't translate: ${lib.concatStringsSep ", " unknownDebs}.";
    }
    {
      assertion = missingPicks == [ ];
      message = "apps.json asks for packages Gimbal OS's nixpkgs doesn't have: ${lib.concatStringsSep ", " missingPicks}.";
    }
    {
      assertion = clashingAppimages == [ ];
      message = "apps.json lists an AppImage with the same id as a .deb: ${lib.concatMapStringsSep ", " (a: a.id) clashingAppimages}.";
    }
    {
      assertion = unknownRecipes == [ ];
      message = "apps.json lists recipes Gimbal doesn't have: ${lib.concatMapStringsSep ", " (r: r.id) unknownRecipes}.";
    }
  ];

  gimbal.recipes = lib.listToAttrs (map (r: lib.nameValuePair r.id { inherit (r) users; }) knownRecipes);

  environment.systemPackages =
    map debApp (apps.debs or [ ])
    ++ map appImageApp appimages
    ++ map (n: lib.attrByPath (lib.splitString "." n.attr) null pkgs) chosenKnown
    ++ translatedPrograms
    ++ lib.filter (p: p != null) (map attrOf pickedPackages)
    ++ [ index ];
  environment.pathsToLink = [ "/share/gimbal" ];

  # Libraries an install command asked for, for its prebuilt programs
  # (nix-ld is on for installed systems, laptop.nix).
  programs.nix-ld.libraries = translatedLibraries
    ++ lib.filter (p: p != null) (map attrOf pickedLibraries);

  # Always defined (home-manager reads it): with nothing chosen it allows
  # nothing, as before.
  nixpkgs.config.allowUnfreePredicate = pkg: builtins.elem (lib.getName pkg) unfreeAllowed;

  # Double-clicking a .deb (P4) or an AppImage (P5a, B8) opens Gimbal
  # Manager's preview. Running AppImages from a terminal still works
  # (programs.appimage.binfmt, laptop.nix).
  xdg.mime.defaultApplications = lib.genAttrs [
    "application/vnd.debian.binary-package"
    "application/vnd.appimage"
    "application/x-iso9660-appimage"
  ] (_: "io.github.kcanady21.GimbalManager.desktop");
}
