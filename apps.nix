# The apps a user installed with Gimbal Manager (architecture section 6;
# gimbal-manager-prompts/SCOPE-APPS.md). gimbald writes apps.json beside the
# machine's configuration.nix; mkInstalledSystem passes its path as
# `appsFile`. The VM and the installer USB have none.
#
# apps.json has three lists:
# - `debs`: imported .deb files, built by lib/deb-app.nix;
# - `nixpkgs`: NixOS apps: the versions chosen instead of a .deb (A10), an
#   install command (P6a) or a Flatpak, and since P5b (F14, Kyle: "Yes, any
#   package") any top-level package from Gimbal Manager's search. Hand-list
#   attributes (lib/deb-nixpkgs.nix, install-commands.nix,
#   appimage-nixpkgs.nix, flathub-nixpkgs.nix) are allowed when unfree by
#   their hand-list name; a searched one by the `pname` gimbald recorded
#   with `unfree`. Anything else must be a top-level attribute that exists;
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
#   that doesn't exist. Unfree ones fail the build: they aren't allowed;
# - `flakes` (M49, gimbal-manager-prompts/M49-apps-from-a-flake.md): apps
#   built from a project's own flake: `url` (github:, gitlab:, sourcehut:
#   or git+https://), the commit `rev` that locks it, and the package
#   `attr`; only `packages.<system>.<attr>` is used, never the flake's
#   modules, overlays or nixConfig. Gimbal Manager built it as the user
#   first, so the rebuild only links it in. `menu` (when the package has
#   no menu entry) becomes a desktop entry made here from its fields.
#
# M41 (D19, "apps roll, the system doesn't"): a `nixpkgs` or recipe entry
# may say `"channel": "latest"` (Gimbal Manager's "Most up to date") or
# `"stable"`. Absent means stable, so apps installed before M41 don't move
# by themselves. A latest app comes from NixOS's own builds of the rolling
# branch (`appsPkgs`: flake.nix's nixpkgs-unstable, with this system's
# nixpkgs.config, so the same unfree names are allowed); a stable one from
# Gimbal OS's nixpkgs. R stays as it is (D18).
#
# Held apps (M41, decision 5): gimbald writes `apps-held.json` beside
# apps.json when a latest app doesn't build on an update, mapping its
# attribute (or recipe id) to the rolling revision this computer last built
# it from: `{ "orca-slicer": { "rev", "narHash", "why" } }`. That app is
# taken from that revision (fetched by narHash, so pure) until a later
# update builds it again and gimbald takes it out. Stable apps are never
# held.
#
# M45 (pinning any Library app): gimbald writes `apps-pinned.json` beside
# apps.json: `{ "<attr or recipe id>": { "rev", "narHash", "version" } }`.
# A pinned NixOS app, recipe or install command takes its package from that
# revision (fetched by narHash, so pure), even when Gimbal OS or the rolling
# branch moves; a pin beats a hold. Pinning causes no rebuild: the entry
# names the package set the app already came from. `appsPinnedFile` is
# passed the same way as `appsFile`/`appsHeldFile`.
#
# This module also installs the index Gimbal Manager reads to offer the
# NixOS version (share/gimbal/nixpkgs-apps.json) and the whole package list
# its search uses (share/gimbal/nixpkgs-packages.json, lib/nixpkgs-packages.nix),
# and makes Gimbal Manager the app that opens .deb files, AppImages and
# .flatpakref files.
{ config, lib, pkgs, rPkgs, gimbalR, appsPkgs, appsRev, appsFile ? null, appsHeldFile ? null, appsPinnedFile ? null, inputRevs ? { }, rollingFor ? { }, ... }:
let
  apps =
    if appsFile != null && builtins.pathExists appsFile
    then builtins.fromJSON (builtins.readFile appsFile)
    else { version = 1; debs = [ ]; nixpkgs = [ ]; recipes = [ ]; translated = [ ]; };

  # M45: pinned apps name the package set they were built from. Entries
  # without a revision (.deb, AppImage, Flatpak and Maya markers) don't
  # affect a NixOS package.
  pinnedRaw =
    if appsPinnedFile != null && builtins.pathExists appsPinnedFile
    then builtins.fromJSON (builtins.readFile appsPinnedFile)
    else { };
  pinned = lib.filterAttrs
    (_: p: p ? rev && p ? narHash && p.rev != "" && p.narHash != "")
    pinnedRaw;
  # F7: one tree and one nixpkgs import per revision, however many pinned
  # apps stay on it (each import costs ~50 MB of evaluation memory).
  pinnedSources = lib.unique (map (p: { inherit (p) rev narHash; }) (lib.attrValues pinned));
  pinnedRevTrees = lib.listToAttrs (map
    (s: lib.nameValuePair s.rev (builtins.fetchTree {
      type = "github";
      owner = "NixOS";
      repo = "nixpkgs";
      inherit (s) rev narHash;
    }))
    pinnedSources);
  pinnedRevSets = lib.listToAttrs (map
    (s: lib.nameValuePair s.rev (import pinnedRevTrees.${s.rev} {
      system = pkgs.stdenv.hostPlatform.system;
      config = config.nixpkgs.config;
    }))
    pinnedSources);
  pinnedTreeFor = id: pinnedRevTrees.${pinned.${id}.rev};
  pinnedSets = lib.mapAttrs (id: _: pinnedRevSets.${pinned.${id}.rev}) pinned;

  # M41: which package set an app's entry takes its package from.
  noChoice = [ "R" ];
  isLatest = id: e: (e.channel or "stable") == "latest" && !(builtins.elem id noChoice);
  held =
    if appsHeldFile != null && builtins.pathExists appsHeldFile
    then lib.filterAttrs
      (id: h: h ? rev && h ? narHash && !(pinned ? ${id}))
      (builtins.fromJSON (builtins.readFile appsHeldFile))
    else { };
  # One package set per held revision, however many apps stay on it.
  heldSets = lib.listToAttrs (map
    (h: lib.nameValuePair h.rev (import
      (builtins.fetchTree { type = "github"; owner = "NixOS"; repo = "nixpkgs"; inherit (h) rev narHash; })
      { system = pkgs.stdenv.hostPlatform.system; config = config.nixpkgs.config; }))
    (lib.attrValues held));
  # A pin beats a hold and the latest/stable channel (M45, A2).
  setFor = id: e:
    if pinnedSets ? ${id} then pinnedSets.${id}
    else if !(isLatest id e) then pkgs
    else if held ? ${id} then heldSets.${held.${id}.rev}
    else appsPkgs;
  attrIn = set: a: lib.attrByPath (lib.splitString "." a) null set;
  # What an app somebody else made adds to the system, for all four kinds:
  # a few folders only, and never over the system's own files
  # (lib/imported-app.nix). nixpkgs apps and recipes are trusted as they are.
  importedApp = pkgs.callPackage ./lib/imported-app.nix { };
  debApp = pkgs.callPackage ./lib/deb-app.nix { };
  # RStudio runs R in its own process, so it's built from R's own package
  # set, with Gimbal's R (HANDOFF-16: one snapshot for R's whole world).
  rWorld = [ "rstudio" ];
  rDebApp = rPkgs.callPackage ./lib/deb-app.nix { inherit gimbalR; };
  debAppFor = d: if builtins.elem d.id rWorld then rDebApp else debApp;
  # Apps run through Gimbal's apt bridge (M30), and their bridged programs:
  # the installed ones, and all on the list.
  aptBridge = import ./lib/apt-bridge.nix;
  bridgedPrograms = lib.concatMap
    (d: lib.optionals (aptBridge ? ${d.id}) (aptBridge.${d.id}.programs or [ d.id ]))
    (apps.debs or [ ]);
  allBridgePrograms = lib.concatLists (lib.mapAttrsToList (id: b: b.programs or [ id ]) aptBridge);
  appImageApp = pkgs.callPackage ./lib/appimage-app.nix { };
  appimages = apps.appimages or [ ];
  tarApp = pkgs.callPackage ./lib/tar-app.nix { };
  tars = apps.tars or [ ];
  debIds = map (d: d.id) (apps.debs or [ ]);
  appimageIds = map (a: a.id) appimages;
  flakeIds = map (f: f.id) (apps.flakes or [ ]);
  clashingAppimages = lib.filter (a: builtins.elem a.id debIds) appimages;
  clashingTars = lib.filter (t: builtins.elem t.id (debIds ++ appimageIds ++ flakeIds)) tars;
  # ArtCraft Launcher's Settings › AI agents (and its apps' connection to
  # AI apps over MCP) is hidden behind ArtCraft's `AI-MCP` feature flag,
  # which its .debs leave off; the flag is read only from
  # ~/.config/ArtCraft/flags.toml or CRAFT_FLAGS. Kyle, Dec 10: the setting
  # shows by default, and its switch ("Let AI agents use Craft apps") stays
  # off until the person turns it on.
  artcraftInstalled = builtins.elem "artcraft-launcher" debIds;
  artcraftFlags = pkgs.writeText "artcraft-flags.toml" ''
    # Gimbal OS: shows ArtCraft Launcher's Settings > AI agents. Its switch
    # stays off until you turn it on. Set this to false to hide the setting.
    [flags]
    "AI-MCP" = true
  '';

  known = import ./lib/deb-nixpkgs.nix;
  commands = import ./lib/install-commands.nix;
  knownAppimages = import ./lib/appimage-nixpkgs.nix;
  knownTars = import ./lib/tar-nixpkgs.nix;
  knownTarsAttr = lib.filterAttrs (_: e: e ? attr) knownTars;
  knownFlathub = import ./lib/flathub-nixpkgs.nix;
  knownByAttr = lib.listToAttrs (map (e: lib.nameValuePair e.attr e)
    (lib.attrValues known ++ lib.attrValues commands ++ lib.attrValues knownAppimages
      ++ lib.attrValues knownTarsAttr ++ lib.attrValues knownFlathub));
  # The package list search uses (F11), for this system's own nixpkgs.
  # Since M41 it also lists the rolling branch's version where it differs.
  packageList = pkgs.callPackage ./lib/nixpkgs-packages.nix { } config.system.nixos.revision appsRev;
  # nixpkgs apps that need system setup through their NixOS module, not
  # just a package: search never installs them as a package (Gimbal Manager
  # and gimbald both read this from the index).
  needsSetup = [
    "steam" "teamviewer" "virtualbox" "vmware-workstation" "sunshine"
    "protonvpn-gui" "proton-vpn" "mullvad-vpn" "mullvad" "docker" "podman" "virt-manager"
    "wireshark" "tailscale" "syncthing" "flatpak" "gamemode" "lact"
    "ollama" "ollama-vulkan" "ollama-rocm" "ollama-cuda"
  ];
  recipes = import ./recipes/index.nix;
  chosenRecipes = apps.recipes or [ ];
  # The R recipe's R takes the place of NixOS's plain R (the welcome's
  # before HANDOFF-16), which can't compile packages with libraries.
  rRecipeOn = lib.any (r: r.id == "r" && (r.users or [ ]) != [ ]) chosenRecipes;
  chosen = lib.filter (n: !(rRecipeOn && n.attr == "R")) (apps.nixpkgs or [ ]);
  unknownRecipes = lib.filter (r: !(recipes ? ${r.id})) chosenRecipes;
  knownRecipes = lib.filter (r: recipes ? ${r.id} && (r.users or [ ]) != [ ]) chosenRecipes;

  # Install-command translation (P6c2): Debian names -> nixpkgs. M45: a
  # pinned install command takes every package it added (programs,
  # libraries and the assistant's picks) from its pinned set, as one unit.
  debPrograms = import ./lib/deb-programs.nix pkgs;
  debLibraries = import ./lib/deb-depends.nix pkgs;
  translatedNames = lib.concatMap (t: t.debs or [ ]) (apps.translated or [ ]);
  unknownDebs = lib.filter (n: !(debPrograms ? ${n} || debLibraries ? ${n})) translatedNames;
  translatedEntries = map (t:
    let
      pinnedSet = if pinnedSets ? ${t.id} then pinnedSets.${t.id} else null;
      set = if pinnedSet != null then pinnedSet else pkgs;
      progs = if pinnedSet != null then import ./lib/deb-programs.nix set else debPrograms;
      libs = if pinnedSet != null then import ./lib/deb-depends.nix set else debLibraries;
      debNames = t.debs or [ ];
      packageAttrs = t.packages or [ ];
      libraryAttrs = t.libraries or [ ];
    in {
      programs = lib.concatMap (n: progs.${n} or [ ]) debNames;
      libraries = lib.concatMap
        (n: if progs ? ${n} then [ ] else libs.${n} or [ ]) debNames;
      picks = map (a: attrIn set a) packageAttrs;
      pickLibs = map (a: attrIn set a) libraryAttrs;
      missing = lib.filter (a: attrIn set a == null) (packageAttrs ++ libraryAttrs);
      inherit debNames;
    }) (apps.translated or [ ]);
  translatedPrograms = lib.concatMap (e: e.programs) translatedEntries;
  translatedLibraries = lib.concatMap (e: e.libraries) translatedEntries;
  # The assistant's picks, by attribute.
  attrOf = a: lib.attrByPath (lib.splitString "." a) null pkgs;
  pickedPackages = lib.concatMap (e: e.picks) translatedEntries;
  pickedLibraries = lib.concatMap (e: e.pickLibs) translatedEntries;
  missingPicks = lib.concatMap (e: e.missing) translatedEntries;
  # The index's view: what each name installs, and whether it's a library
  # (nix-ld) or already part of every Gimbal OS (`base`, an empty list).
  # Names whose packages don't evaluate are left out.
  debEntry = kind: list:
    let
      names = builtins.tryEval (map (p: p.name) list);
      packages = builtins.tryEval (map (p: {
        name = lib.getName p;
        version = p.version or "";
      }) list);
    in
    if !names.success then null
    else {
      kind = if list == [ ] then "base" else kind;
      provides = names.value;
      # M45 F4: each translated package's name and version for the per-app
      # check (a package without a version still shows its name).
      packages = if packages.success then packages.value else [ ];
    };
  debIndex = lib.filterAttrs (_: v: v != null)
    (lib.mapAttrs (_: debEntry "library") debLibraries
      // lib.mapAttrs (_: debEntry "program") debPrograms);
  chosenKnown = lib.filter (n: knownByAttr ? ${n.attr}) chosen;
  # From search (F14): top-level attributes only, never one needing setup.
  chosenSearched = lib.filter (n: !(knownByAttr ? ${n.attr})) chosen;
  unknown = lib.filter
    (n: lib.hasInfix "." n.attr || builtins.elem n.attr needsSetup || attrIn (setFor n.attr n) n.attr == null)
    chosenSearched;
  # A hand-list app chosen as most up to date that the rolling branch no
  # longer has (renamed or dropped).
  missingLatest = lib.filter (n: isLatest n.attr n && attrIn (setFor n.attr n) n.attr == null) chosenKnown;
  # The names allowUnfreePredicate sees: taken from the hand lists and from
  # what gimbald recorded, not from the packages, so the check never needs
  # pkgs (which depends on it).
  # - A hand-list entry's `unfree` names the other unfree packages it pulls
  #   in (Lutris brings Steam's runtime).
  # - Every allowed name also allows `<name>-unwrapped`: nixpkgs often
  #   splits an unfree app into a wrapper and its `-unwrapped` package
  #   (Discord 1.0.168 in 8ce6465). On Kyle's desktop (Dec 9) that alone
  #   stopped every install until unfree was turned on by hand.
  # tools/check-apps.sh evaluates every listed app with exactly these names.
  unfreeNames = map (n: knownByAttr.${n.attr}.pname or n.attr) chosenKnown
    ++ lib.concatMap (n: knownByAttr.${n.attr}.unfree or [ ]) chosenKnown
    ++ map (n: n.pname or n.attr) (lib.filter (n: n.unfree or false) chosenSearched)
    ++ lib.concatMap (r: recipes.${r.id}.unfree or [ ]) knownRecipes;
  unfreeAllowed = unfreeNames ++ map (n: "${n}-unwrapped") unfreeNames;

  # One index entry: the app's version, description and licence from
  # Gimbal's own nixpkgs, and (M41) its version on the rolling branch
  # (`latestVersion`, "" when the rolling branch doesn't have it) and its
  # `pname` (gimbald matches a failed build to an app by it). A package
  # nixpkgs dropped is left out.
  lookup = set: attr:
    let found = builtins.tryEval (attrIn set attr); in
    if found.success then found.value else null;
  fieldOf = p: f: d: let r = builtins.tryEval (f p); in if r.success then r.value else d;
  versionsIn = stableSet: latestSet: attr:
    let
      p = lookup stableSet attr;
      l = lookup latestSet attr;
    in
    {
      version = fieldOf p (x: x.version or "") "";
      latestVersion = if l == null then "" else fieldOf l (x: x.version or "") "";
      pname = fieldOf p (x: lib.getName x) "";
    };
  versions = attr: versionsIn pkgs appsPkgs attr;
  entry = e:
    let
      p = lookup pkgs e.attr;
      field = fieldOf p;
    in
    if p == null then null else {
      inherit (e) attr name;
      description = field (x: x.meta.description or "") "";
      unfree = field (x: lib.any (l: !(l.free or true)) (lib.toList (x.meta.license or [ ]))) false;
      selfUpdating = e.selfUpdating or false;
    } // versions e.attr
      // lib.optionalAttrs (e ? vars) { inherit (e) vars; }
      // lib.optionalAttrs (e ? distro) { inherit (e) distro; };
  # Recipes whose module takes a package (M41) carry its versions too; Docker,
  # Tailscale and R carry their own package's versions for M45's per-app
  # check (without `package`, so they still offer no version choice).
  recipeVersions = id: r:
    let
      spec =
        if r ? package then { attr = r.package; stable = pkgs; latest = appsPkgs; }
        else if id == "docker" && rollingFor ? docker then
          { attr = "docker"; stable = rollingFor.docker; latest = rollingFor.docker; }
        else if id == "tailscale" && rollingFor ? tailscale then
          { attr = "tailscale"; stable = rollingFor.tailscale; latest = rollingFor.tailscale; }
        else if id == "r" then
          { attr = "R"; stable = rPkgs; latest = rPkgs; }
        else null;
    in if spec == null then { } else versionsIn spec.stable spec.latest spec.attr;
  indexRecipes = lib.mapAttrs (id: r: r // recipeVersions id r) recipes;
  # M49: apps from a project's own flake, locked by their commit (a
  # commit is locked for pure evaluation; Nix 2.35 takes no narHash in a
  # git URL). The same checks as gimbald's, so a hand-edited entry can't
  # name a local path or an unlocked branch.
  flakeLocked = f:
    if lib.hasPrefix "git+" f.url then "${f.url}?rev=${f.rev}" else "${f.url}/${f.rev}";
  flakeFieldsOk = f:
    builtins.match "[0-9a-f]{40}" (f.rev or "") != null
    && lib.any (p: lib.hasPrefix p (f.url or "")) [ "github:" "gitlab:" "sourcehut:" "git+https://" ]
    && builtins.match "[A-Za-z0-9_.+-]+" (f.attr or "") != null
    && !(lib.hasInfix "?" f.url) && !(lib.hasInfix "#" f.url);
  # A flake app's package as it is, but for its programs, which start in
  # its room (M51), and what names them by full path: menu entries, D-Bus
  # services and autostart entries. The project's own package isn't rebuilt.
  # `dbusLib`: libdbus from the flake's own nixpkgs, for programs that look
  # for it as they run (lib/find-dbus.nix); null when it has none.
  roomedFlake = id: pkg: dbusLib: pkgs.runCommandLocal "${pkg.name or id}-room" {
    passthru = { flakePackage = pkg; };
    meta = lib.filterAttrs (n: _: builtins.elem n [ "description" "homepage" "mainProgram" ]) (pkg.meta or { });
  } ''
    mkdir -p "$out"
    ${pkgs.lndir}/bin/lndir -silent ${pkg} "$out"
    for d in "$out"/share/applications "$out"/share/dbus-1 "$out"/etc/xdg/autostart; do
      [ -d "$d" ] || continue
      find "$d" -type l | while read -r f; do
        [ -f "$f" ] && grep -qF "${pkg}/bin/" "$f" || continue
        cp --remove-destination "$(readlink -f "$f")" "$f"
        chmod u+w "$f"
        sed -i "s#${pkg}/bin/#$out/bin/#g" "$f"
      done
    done
    ${(import ./lib/find-dbus.nix { inherit lib; inherit (pkgs) stdenv patchelf; }).add { package = pkg; inherit dbusLib; }}
    ${(import ./lib/room.nix { inherit lib; inherit (pkgs) stdenv; }).wrap { inherit id; }}
  '';
  flakeApp = f:
    let
      ok = if flakeFieldsOk f then f
        else throw "apps.json: flake app ${f.id or "?"} has a link, commit or package Gimbal doesn't take";
      outputs = builtins.getFlake (flakeLocked ok);
      system = pkgs.stdenv.hostPlatform.system;
      pkg = (outputs.packages.${system} or { }).${f.attr}
        or (throw "apps.json: flake app ${f.id}: its flake has no package ${f.attr} for ${system}");
      roomed = importedApp {
        inherit (f) id;
        package = roomedFlake f.id pkg
          (outputs.inputs.nixpkgs.legacyPackages.${system}.dbus.lib or null);
      };
      menu = f.menu or null;
      menuOk = menu != null
        && builtins.match "[A-Za-z0-9_.+-]+" menu.program != null
        && lib.all (a: builtins.match "[A-Za-z0-9_.,:=+@%/-]+" a != null) (menu.args or [ ]);
      item = pkgs.makeDesktopItem ({
        name = f.id;
        desktopName = menu.name;
        exec = lib.concatStringsSep " " ([ "${roomed}/bin/${menu.program}" ] ++ (menu.args or [ ]));
        categories = [ "Utility" ];
      } // lib.optionalAttrs ((menu.icon or "") != "") { icon = menu.icon; });
    in
    [ roomed ] ++ lib.optional (menu != null)
      (if menuOk then lib.setPrio roomed.meta.priority item else throw "apps.json: flake app ${f.id}: its menu entry has a program or words Gimbal doesn't take");

  # M48 B1: lib/program-packages.nix, every attribute checked to exist, so
  # a renamed package fails the build here, not in an installer's retry.
  programPackages = lib.mapAttrs
    (prog: attr:
      if pkgs ? ${attr} then attr
      else throw "lib/program-packages.nix: ${prog} = \"${attr}\", which nixpkgs doesn't have")
    (import ./lib/program-packages.nix);
  zenVersion = fieldOf (pkgs.callPackage ./packages/zen.nix { }) (x: x.version or "") "";
  tarEntry = e:
    if e ? attr then entry e
    else if e ? recipe && recipes ? ${e.recipe} then {
      recipe = e.recipe;
      name = e.name;
      description = recipes.${e.recipe}.summary or "";
    } // recipeVersions e.recipe recipes.${e.recipe}
    else if e ? builtin && e.builtin == "zen" then {
      builtin = "zen";
      name = e.name;
      description = "Zen Browser, a Firefox-based web browser (Gimbal OS's own build).";
      version = zenVersion;
    }
    else null;
  index = pkgs.writeTextDir "share/gimbal/nixpkgs-apps.json" (builtins.toJSON {
    version = 1;
    apps = lib.filterAttrs (_: v: v != null) (lib.mapAttrs (_: entry) known);
    commands = lib.filterAttrs (_: v: v != null) (lib.mapAttrs (_: entry) commands);
    appimages = lib.filterAttrs (_: v: v != null) (lib.mapAttrs (_: entry) knownAppimages);
    tars = lib.filterAttrs (_: v: v != null) (lib.mapAttrs (_: tarEntry) knownTars);
    flathub = lib.filterAttrs (_: v: v != null) (lib.mapAttrs (_: entry) knownFlathub);
    recipes = indexRecipes;
    inherit needsSetup;
    # Apps that never offer a choice of version (M41): R has its own (D18).
    inherit noChoice;
    debPackages = debIndex;
    # Where imported .debs are checked for updates (P5d), passed through as
    # data: nothing in it is fetched at build time.
    debUpdates = import ./lib/deb-updates.nix;
    # Apps whose own apt updates go through Gimbal's apt bridge (M30).
    inherit aptBridge;
    # M45: the locked package sets this index's versions came from.
    inputs = inputRevs;
    # M48 B1: program names -> the attribute that has them, each checked.
    programs = programPackages;
  });
  # M41: each recipe with a package takes it from its chosen set.
  # M45: a pinned recipe's package comes from its pinned set: Docker and
  # Tailscale take the pinned set's package (their modules stay Gimbal
  # OS's); R's gimbal-r is built against the pinned snapshot; Maya's and
  # Camofox's own packages are built from the pinned set.
  recipePkgsBase = map (r: lib.nameValuePair r.id (setFor r.id r))
    (lib.filter (r: recipes.${r.id} ? package) knownRecipes);
  recipeOn = id: lib.any (r: r.id == id && (r.users or [ ]) != [ ]) knownRecipes;
  pinnedSpecialRecipes = lib.filter
    (id: pinnedSets ? ${id} && recipes ? ${id} && !(recipes.${id} ? package) && recipeOn id)
    (lib.attrNames recipes);
  pinnedRecipePkgs = map (id:
    if id == "r" then lib.nameValuePair "r" {
      gimbalR = rPkgs.callPackage ./packages/gimbal-r {
        nixpkgsSource = pinnedTreeFor id;
        nixpkgsRev = pinned.${id}.rev;
      };
    } else lib.nameValuePair id pinnedSets.${id}
  ) pinnedSpecialRecipes;
  recipePkgs = lib.listToAttrs (recipePkgsBase ++ pinnedRecipePkgs);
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
      message = "apps.json lists NixOS apps Gimbal can't install as a package: ${lib.concatMapStringsSep ", " (n: n.attr) unknown}.";
    }
    {
      assertion = missingLatest == [ ];
      message = "apps.json asks for the most up-to-date version of apps NixOS's rolling branch doesn't have: ${lib.concatMapStringsSep ", " (n: n.attr) missingLatest}.";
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
      assertion = clashingTars == [ ];
      message = "apps.json lists a tar app with the same id as another app: ${lib.concatMapStringsSep ", " (t: t.id) clashingTars}.";
    }
    {
      assertion = unknownRecipes == [ ];
      message = "apps.json lists recipes Gimbal doesn't have: ${lib.concatMapStringsSep ", " (r: r.id) unknownRecipes}.";
    }
  ];

  # Apps on Gimbal's apt bridge (M30) run as /usr/bin/<name> in the
  # bridge's view, and record that path (ArtCraft Launcher's start-at-login
  # entry, its restart after updating itself). While one is installed,
  # /usr/bin/<name> outside the view is a link to the system's program,
  # which starts it through the bridge; once it's removed, so is the link.
  systemd.tmpfiles.rules =
    map (n: "L+ /usr/bin/${n} - - - - /run/current-system/sw/bin/${n}") bridgedPrograms
    ++ map (n: "r /usr/bin/${n}") (lib.subtractLists bridgedPrograms allBridgePrograms);

  # While ArtCraft Launcher is installed, each person gets the flags file
  # above if they have none. An existing file (their own, or this one with
  # the flag set to false) is never changed. A deleted one comes back at the
  # next switch.
  home-manager.sharedModules = lib.optional artcraftInstalled ({ config, lib, ... }: {
    home.activation.seedArtcraftFlags = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
      flags="${config.xdg.configHome}/ArtCraft/flags.toml"
      if [[ ! -e "$flags" && ! -L "$flags" ]]; then
        run ${pkgs.coreutils}/bin/install -D -m 0644 ${artcraftFlags} "$flags"
      fi
    '';
  });

  gimbal.recipes = lib.listToAttrs (map (r: lib.nameValuePair r.id { inherit (r) users; }) knownRecipes);
  gimbal.recipePkgs = recipePkgs;

  environment.systemPackages = lib.mkMerge [
    (map (n: attrIn (setFor n.attr n) n.attr) chosenKnown
      ++ lib.filter (p: p != null) (map (n: attrIn (setFor n.attr n) n.attr) chosenSearched)
      ++ lib.filter (p: p != null) translatedPrograms
      ++ lib.filter (p: p != null) pickedPackages
      ++ [ index packageList ])
    # Apps from outside, last (buildEnv settles a folder against a file by
    # order, not priority), and only through importedApp.
    (lib.mkAfter (lib.concatMap flakeApp (apps.flakes or [ ])
      ++ map (d: importedApp {
        inherit (d) id;
        package = debAppFor d (d // lib.optionalAttrs (aptBridge ? ${d.id}) { aptBridge = aptBridge.${d.id}; });
      }) (apps.debs or [ ])
      ++ map (a: importedApp { inherit (a) id; package = appImageApp a; }) appimages
      ++ map (t: importedApp { inherit (t) id; package = tarApp t; }) tars))
  ];
  # /libexec/gimbal-apps: each imported app's programs under its own id,
  # which its menu entries name (lib/imported-app.nix).
  environment.pathsToLink = [ "/share/gimbal" "/libexec/gimbal-apps" ];

  # Build tools for Gimbal Manager's install-command sandbox only, never on
  # the desktop's PATH (gimbal-manager-prompts/M42-failed-install-help.md,
  # A1): the sandbox adds /etc/gimbal/sandbox-tools/bin after the
  # computer's own folders, so installers that compile (node-gyp, Python
  # sources, make) can. About 550 MB, so installed systems only, not the
  # USB stick.
  environment.etc."gimbal/sandbox-tools" = lib.mkIf (!config.gimbal.live) {
    source = pkgs.callPackage ./packages/sandbox-tools.nix { };
  };

  # Libraries an install command asked for, for its prebuilt programs
  # (nix-ld is on for installed systems, laptop.nix).
  programs.nix-ld.libraries = lib.filter (p: p != null) translatedLibraries
    ++ lib.filter (p: p != null) pickedLibraries;

  # Always defined (home-manager reads it): with nothing chosen it allows
  # nothing, as before.
  nixpkgs.config.allowUnfreePredicate = pkg: builtins.elem (lib.getName pkg) unfreeAllowed;

  # Double-clicking a .deb (P4), an AppImage (P5a, B8) or a .flatpakref
  # (P5b, F9) opens Gimbal Manager's preview. Running AppImages from a terminal still works
  # (programs.appimage.binfmt, laptop.nix).
  xdg.mime.defaultApplications = lib.genAttrs [
    "application/vnd.debian.binary-package"
    "application/vnd.appimage"
    "application/x-iso9660-appimage"
    "application/vnd.flatpak.ref"
  ] (_: "io.github.kcanady21.GimbalManager.desktop");
}
