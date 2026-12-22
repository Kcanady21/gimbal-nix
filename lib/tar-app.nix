# Turns one apps.json `tars` entry (a tar archive imported by Gimbal Manager
# through gimbald) into a package (gimbal-manager-prompts/M52-apps-from-a-tar.md,
# T4, T5; M52-r1-fixes.md F2–F5).
#
# The tar is already in the Nix store: gimbald added it with
# `nix-store --add-fixed sha256` under `app.file` and keeps it with a GC
# root, so `src` below finds it by name and hash without downloading.
#
# gimbald never opens the tar (T4): unpacking happens only here inside the
# Nix sandbox. Every untrusted value from apps.json is passed via
# lib.escapeShellArg or written as Nix data (never expanded by bash).
{ lib, pkgs, stdenv, autoPatchelfHook, makeWrapper
, wrapGAppsHook3, buildFHSEnv, appimageTools, writeShellScript, xdg-utils
, gnutar, gzip, xz, bzip2, zstd, python3 }:
app:
let
  prebuilt = import ./prebuilt-app.nix {
    inherit lib pkgs stdenv autoPatchelfHook makeWrapper
      wrapGAppsHook3 buildFHSEnv appimageTools writeShellScript xdg-utils;
  };

  relOk = p:
    builtins.isString p
    && p != ""
    && !(lib.hasPrefix "/" p)
    && !(builtins.elem ".." (lib.splitString "/" p))
    && !(lib.hasInfix "\n" p)
    && !(lib.hasInfix "\r" p)
    && !(lib.hasInfix "\t" p);

  idOk = builtins.match "[A-Za-z0-9][A-Za-z0-9._+-]*" (app.id or "") != null;
  fileOk =
    builtins.isString (app.file or "")
    && (app.file or "") != ""
    && !(lib.hasInfix "/" app.file)
    && !(lib.hasInfix "\n" app.file)
    && !(lib.hasInfix "\r" app.file);
  progOk = relOk (app.program or "");
  menu = app.menu or null;
  desktopName =
    if menu != null && (menu.desktopName or "") != ""
    then menu.desktopName
    else "${app.id}.desktop";
  desktopNameOk = builtins.match "[A-Za-z0-9][A-Za-z0-9._+-]*\\.desktop" desktopName != null;
  desktopSrc = if menu != null then (menu.desktop or "") else "";
  desktopSrcOk = desktopSrc == "" || relOk desktopSrc;
  iconPath = if menu != null then (menu.icon or "") else "";
  iconAsar = if menu != null then (menu.iconAsar or "") else "";
  iconOk = (iconPath == "" || relOk iconPath) && (iconAsar == "" || relOk iconAsar);

  # Command-line name for $out/bin/<binName>; must agree with
  # gm_core::tarapp::bin_name (allows starting with _, +, alphanumeric).
  binName =
    let
      base = builtins.baseNameOf (app.program or app.id);
      clean = lib.removeSuffix ".sh" base;
    in
    if builtins.match "[A-Za-z0-9_+][A-Za-z0-9._+-]*" clean != null then clean else app.id;

  # Desktop Entry string escaping (for Name= and Comment=).
  desktopEscape = s:
    let
      cleaned = builtins.replaceStrings [ "\r" "\n" "\t" ] [ "" " " " " ] s;
    in
    builtins.replaceStrings [ "\\" ] [ "\\\\" ] cleaned;

  checked =
    if !idOk then throw "apps.json: tar app ${app.id or "?"} has an invalid id"
    else if !fileOk then throw "apps.json: tar app ${app.id}: invalid file name"
    else if !progOk then throw "apps.json: tar app ${app.id}: invalid program path"
    else if menu != null && !desktopNameOk then throw "apps.json: tar app ${app.id}: invalid desktopName"
    else if menu != null && !desktopSrcOk then throw "apps.json: tar app ${app.id}: invalid desktop path"
    else if menu != null && !iconOk then throw "apps.json: tar app ${app.id}: invalid icon path"
    else app;

  displayName = if menu != null && (menu.name or "") != "" then menu.name else checked.name;

  generatedDesktop = pkgs.writeText "${checked.id}-generated.desktop" (
    lib.concatStringsSep "\n" (
      [
        "[Desktop Entry]"
        "Type=Application"
        "Name=${desktopEscape displayName}"
      ]
      ++ lib.optional ((checked.summary or "") != "") "Comment=${desktopEscape checked.summary}"
      ++ [ "Exec=${binName} %U" ]
      ++ lib.optional (iconPath != "") "Icon=${checked.id}"
      ++ [
        "Terminal=false"
        "Categories=Utility;"
        ""
      ]
    )
  );

  # A fixed-output derivation for the stored tar file, matching deb-app.nix.
  src = stdenv.mkDerivation {
    name = checked.file;
    outputHashMode = "flat";
    outputHashAlgo = "sha256";
    outputHash = checked.sha256;
    preferLocalBuild = true;
    allowSubstitutes = false;
    dontUnpack = true;
    buildCommand = ''
      printf '%s\n' ${lib.escapeShellArg "${checked.file} (${checked.id} ${checked.version}) isn't in the Nix store. It was imported with Gimbal Manager; install it again from its tar file."} >&2
      exit 1
    '';
  };

  # Unpack safely in the build sandbox, dropping Chromium's setuid
  # chrome-sandbox and macOS metadata (__MACOSX, ._*) before checking for a
  # single top-level folder so the build matches the reader (F5).
  unpack = ''
    mkdir -p .tar-raw
    tar -xf "$src" -C .tar-raw --no-same-owner \
      --exclude='*/chrome-sandbox' --exclude='chrome-sandbox' \
      --exclude='__MACOSX' --exclude='__MACOSX/*' \
      --exclude='*/__MACOSX' --exclude='*/__MACOSX/*' \
      --exclude='._*' --exclude='*/._*'
    find .tar-raw \( -name '__MACOSX' -o -name '._*' \) -exec rm -rf {} +
    # Strip any lone top-level folder (skipping `.`).
    entries=()
    while IFS= read -r -d "" e; do
      entries+=("$e")
    done < <(find .tar-raw -mindepth 1 -maxdepth 1 -print0)
    if [ ''${#entries[@]} -eq 1 ] && [ -d "''${entries[0]}" ] && [ ! -L "''${entries[0]}" ]; then
      appSrc="''${entries[0]}"
    else
      appSrc=".tar-raw"
    fi
    prog="$appSrc/"${lib.escapeShellArg checked.program}
    if [ ! -e "$prog" ]; then
      printf 'tar-app: named program %s is not in %s\n' ${lib.escapeShellArg checked.program} ${lib.escapeShellArg checked.file} >&2
      exit 1
    fi
    mkdir -p .tar-app
    cp -a "$appSrc/." .tar-app/
    chmod -R u+w .tar-app || true
  '';

  extractAsarIcon = lib.optionalString (menu != null && iconAsar != "" && iconPath != "") ''
    asarFile="$appDir/"${lib.escapeShellArg iconAsar}
    iconDest=".tar-icon.$(basename -- ${lib.escapeShellArg iconPath})"
    ${python3}/bin/python3 ${./tar-asar-icon.py} "$asarFile" ${lib.escapeShellArg iconPath} "$iconDest"
  '';

  installIcon = lib.optionalString (menu != null && iconPath != "") ''
    iconSrc=${if iconAsar != "" then "\".tar-icon.$(basename -- ${lib.escapeShellArg iconPath})\"" else "\"$appDir/\"${lib.escapeShellArg iconPath}"}
    if [ -f "$iconSrc" ]; then
      case "$iconSrc" in
        *.svg|*.SVG)
          mkdir -p "$out/share/icons/hicolor/scalable/apps"
          cp -- "$iconSrc" "$out/share/icons/hicolor/scalable/apps/"${lib.escapeShellArg "${checked.id}.svg"}
          ;;
        *.xpm|*.XPM)
          mkdir -p "$out/share/icons/hicolor/32x32/apps"
          cp -- "$iconSrc" "$out/share/icons/hicolor/32x32/apps/"${lib.escapeShellArg "${checked.id}.xpm"}
          ;;
        *.png|*.PNG)
          b=$(od -An -tu1 -j16 -N8 -- "$iconSrc" || true)
          set -- $b
          placed=no
          if [ $# -eq 8 ]; then
            w=$(( ($1 << 24) + ($2 << 16) + ($3 << 8) + $4 ))
            h=$(( ($5 << 24) + ($6 << 16) + ($7 << 8) + $8 ))
            if [ "$w" -eq "$h" ]; then
              case " 16 22 24 32 48 64 96 128 192 256 512 " in
                *" $w "*)
                  mkdir -p "$out/share/icons/hicolor/''${w}x''${w}/apps"
                  cp -- "$iconSrc" "$out/share/icons/hicolor/''${w}x''${w}/apps/"${lib.escapeShellArg "${checked.id}.png"}
                  placed=yes
                  ;;
              esac
            fi
          fi
          if [ "$placed" = no ]; then
            mkdir -p "$out/share/pixmaps"
            cp -- "$iconSrc" "$out/share/pixmaps/"${lib.escapeShellArg "${checked.id}.png"}
          fi
          ;;
      esac
    fi
  '';

  installDesktop = lib.optionalString (menu != null) ''
    mkdir -p "$out/share/applications"
    desktopOut="$out/share/applications/"${lib.escapeShellArg desktopName}
    ${if desktopSrc != "" then ''
      srcDesktop="$appDir/"${lib.escapeShellArg desktopSrc}
      if [ -f "$srcDesktop" ]; then
        cp -- "$srcDesktop" "$desktopOut"
        chmod u+w "$desktopOut"
        ${python3}/bin/python3 ${./tar-desktop.py} \
          "$desktopOut" \
          ${lib.escapeShellArg binName} \
          ${lib.escapeShellArg (builtins.baseNameOf checked.program)} \
          ${lib.escapeShellArg (if iconPath != "" then checked.id else "")} \
          ${lib.escapeShellArg displayName}
      else
        cp -- ${generatedDesktop} "$desktopOut"
      fi
    '' else ''
      cp -- ${generatedDesktop} "$desktopOut"
    ''}
  '';

  layout = ''
    appDir="$out/opt/"${lib.escapeShellArg checked.id}
    mkdir -p "$appDir" "$out/bin"
    cp -a .tar-app/. "$appDir/"
    chmod -R u+w "$appDir" || true
    # Make sure the named program is executable and linked into $out/bin.
    progFile="$appDir/"${lib.escapeShellArg checked.program}
    if [ -f "$progFile" ]; then
      chmod u+x "$progFile" || true
    fi
    ln -s -- "$progFile" "$out/bin/"${lib.escapeShellArg binName}
    ${extractAsarIcon}
    ${installIcon}
    ${installDesktop}
  '';

  extraEnv = lib.optionalString (menu != null && (menu.electron or false))
    "--set-default NIXOS_OZONE_WL 1 --set-default ELECTRON_OZONE_PLATFORM_HINT auto";
in
prebuilt {
  app = checked;
  inherit src unpack layout extraEnv;
  unpackNativeBuildInputs = [ gnutar gzip xz bzip2 zstd python3 ];
  sourceLabel = "tar-app";
}
