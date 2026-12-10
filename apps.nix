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
#   that doesn't exist. Unfree ones fail the build: they aren't allowed.
#
# This module also installs the index Gimbal Manager reads to offer the
# NixOS version (share/gimbal/nixpkgs-apps.json) and the whole package list
# its search uses (share/gimbal/nixpkgs-packages.json, lib/nixpkgs-packages.nix),
# and makes Gimbal Manager the app that opens .deb files, AppImages and
# .flatpakref files.
{ config, lib, pkgs, rPkgs, gimbalR, appsFile ? null, ... }:
let
  apps =
    if appsFile != null && builtins.pathExists appsFile
    then builtins.fromJSON (builtins.readFile appsFile)
    else { version = 1; debs = [ ]; nixpkgs = [ ]; recipes = [ ]; translated = [ ]; };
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
  debIds = map (d: d.id) (apps.debs or [ ]);
  clashingAppimages = lib.filter (a: builtins.elem a.id debIds) appimages;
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
  knownFlathub = import ./lib/flathub-nixpkgs.nix;
  knownByAttr = lib.listToAttrs (map (e: lib.nameValuePair e.attr e)
    (lib.attrValues known ++ lib.attrValues commands ++ lib.attrValues knownAppimages
      ++ lib.attrValues knownFlathub));
  # The package list search uses (F11), for this system's own nixpkgs.
  packageList = pkgs.callPackage ./lib/nixpkgs-packages.nix { } config.system.nixos.revision;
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
  chosenKnown = lib.filter (n: knownByAttr ? ${n.attr}) chosen;
  # From search (F14): top-level attributes only, never one needing setup.
  chosenSearched = lib.filter (n: !(knownByAttr ? ${n.attr})) chosen;
  unknown = lib.filter
    (n: lib.hasInfix "." n.attr || builtins.elem n.attr needsSetup || attrOf n.attr == null)
    chosenSearched;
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
    flathub = lib.filterAttrs (_: v: v != null) (lib.mapAttrs (_: entry) knownFlathub);
    inherit recipes needsSetup;
    debPackages = debIndex;
    # Where imported .debs are checked for updates (P5d), passed through as
    # data: nothing in it is fetched at build time.
    debUpdates = import ./lib/deb-updates.nix;
    # Apps whose own apt updates go through Gimbal's apt bridge (M30).
    inherit aptBridge;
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
      message = "apps.json lists NixOS apps Gimbal can't install as a package: ${lib.concatMapStringsSep ", " (n: n.attr) unknown}.";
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

  environment.systemPackages =
    map (d: debAppFor d (d // lib.optionalAttrs (aptBridge ? ${d.id}) { aptBridge = aptBridge.${d.id}; })) (apps.debs or [ ])
    ++ map appImageApp appimages
    ++ map (n: lib.attrByPath (lib.splitString "." n.attr) null pkgs) chosenKnown
    ++ lib.filter (p: p != null) (map (n: attrOf n.attr) chosenSearched)
    ++ translatedPrograms
    ++ lib.filter (p: p != null) (map attrOf pickedPackages)
    ++ [ index packageList ];
  environment.pathsToLink = [ "/share/gimbal" ];

  # Libraries an install command asked for, for its prebuilt programs
  # (nix-ld is on for installed systems, laptop.nix).
  programs.nix-ld.libraries = translatedLibraries
    ++ lib.filter (p: p != null) (map attrOf pickedLibraries);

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
