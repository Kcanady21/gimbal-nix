# Turns one apps.json entry (a .deb imported by Gimbal Manager through
# gimbald) into a package (gimbal-manager-prompts/SCOPE-APPS.md, A5–A7).
#
# The .deb is already in the Nix store: gimbald added it with
# `nix-store --add-fixed sha256` under `app.file` and keeps it with a GC
# root, so `src` below finds it by name and hash without downloading.
#
# Maintainer scripts never run (A7); Chromium's setuid chrome-sandbox is
# dropped (Electron then uses the user-namespace sandbox, as Claude Desktop
# does here); lib/prebuilt-app.nix does the patching, FHS fallback, wrappers,
# and room.
{ lib, pkgs, stdenv, dpkg, autoPatchelfHook, makeWrapper
, wrapGAppsHook3, buildFHSEnv, appimageTools, writeShellScript, xdg-utils
# Gimbal's R (packages/gimbal-r), for RStudio: apps.nix builds RStudio with
# R's own package set and passes it (HANDOFF-16).
, gimbalR ? null }:
app:
let
  prebuilt = import ./prebuilt-app.nix {
    inherit lib pkgs stdenv autoPatchelfHook makeWrapper
      wrapGAppsHook3 buildFHSEnv appimageTools writeShellScript xdg-utils;
  };
  depMap = import ./deb-depends.nix pkgs;
  fromDepends = lib.concatMap (d: depMap.${d} or [ ]) (app.depends or [ ])
    ++ ((import ./deb-extra-libs.nix { inherit pkgs gimbalR; }).${app.id} or [ ]);
  # Settings a vendor's program needs to find things that live elsewhere on
  # NixOS (lib/deb-extra-env.nix), given to every wrapper it gets.
  extraEnv = lib.concatStringsSep " " (lib.mapAttrsToList
    (name: value: "--set-default ${lib.escapeShellArg name} ${lib.escapeShellArg value}")
    ((import ./deb-extra-env.nix { inherit pkgs gimbalR; }).${app.id} or { }));
  # Options for its programs, by package name (lib/deb-extra-flags.nix).
  # --add-flag, not --add-flags: the compiled wrappers take that one's text
  # as it is, quotes included.
  extraFlags = lib.concatMapStringsSep " "
    (flag: "--add-flag ${lib.escapeShellArg flag}")
    ((import ./deb-extra-flags.nix).${app.id} or [ ]);
  # Changes after wrapping, by package name (lib/deb-extra-fixup.nix).
  extraFixup = (import ./deb-extra-fixup.nix { inherit stdenv; }).${app.id} or "";

  # Libraries every Ubuntu has, which vendors' bundled copies of common
  # libraries link without the .deb declaring them: Kerberos (Qt's
  # libQt6Network, bundled by Zoom), the old libcrypt.so.1 (Debian's libc6
  # depends on it; Webex's bundled Kerberos links it), zstd (dpkg itself
  # depends on it; Zoom links it, which patch mode finds through another
  # library's inputs but the FHS environment didn't have) and libgcrypt
  # (systemd's library depends on it; Webex's app loader links it). Here
  # and not in lib/desktop-libs.nix, which AppImages share.
  ubuntuBase = with pkgs; [ krb5 libxcrypt-legacy zstd libgcrypt ];

  # The stored .deb, by name and hash: a fixed-output derivation that is
  # never built while gimbald's copy is in the store (what `requireFile`
  # does, without its unfree label: the user chose this file, and Gimbal OS
  # doesn't turn on allowUnfree for everything to install it).
  src = stdenv.mkDerivation {
    name = app.file;
    outputHashMode = "flat";
    outputHashAlgo = "sha256";
    outputHash = app.sha256;
    preferLocalBuild = true;
    allowSubstitutes = false;
    dontUnpack = true;
    buildCommand = ''
      echo "${app.file} (${app.id} ${app.version}) isn't in the Nix store. It was imported with Gimbal Manager; install it again from its .deb file." >&2
      exit 1
    '';
  };

  unpack = ''
    dpkg-deb --fsys-tarfile "$src" |
      tar -xf - --no-same-owner --exclude='*/chrome-sandbox'
    # The maintainer scripts, read by `layout` (never run, A7).
    dpkg-deb --control "$src" .deb-control
  '';

  # Copy usr/ to the top of $out and opt/ to $out/opt, then point absolute
  # symlinks and desktop files at $out. Other top-level folders (etc/, lib/,
  # var/) are system config a .deb would install with its scripts; they're
  # not taken.
  layout = ''
    mkdir -p "$out"
    if [ -d usr ]; then cp -a usr/. "$out/"; fi
    if [ -d opt ]; then mkdir -p "$out/opt"; cp -a opt/. "$out/opt/"; fi
    find "$out" -type l | while read -r link; do
      target=$(readlink "$link")
      case "$target" in
        /opt/*) ln -sfn "$out$target" "$link" ;;
        /usr/*) ln -sfn "$out''${target#/usr}" "$link" ;;
      esac
    done
    ${scriptLinks}
    ${binScripts}
    ${optDesktop}
    ${icons}
  '';

  # Program links in /usr/bin that the .deb's postinst makes instead of
  # shipping them (Warp: `ln -s /opt/warpdotdev/warp-terminal/warp
  # /usr/bin/warp-terminal`, then `Exec=warp-terminal`; VS Code, Cursor,
  # 1Password and electron-builder apps do the same). The script isn't run
  # (A7); `ln -s` lines with a literal /opt or /usr target and a /usr/bin
  # link are read from it and made in $out/bin, when the target is in the
  # package and the .deb has no file of that name. update-alternatives
  # lines are not taken: they name system-wide choices (x-www-browser,
  # editor).
  scriptLinks = ''
    if [ -f .deb-control/postinst ]; then
      sed -nE "s#.*\bln[[:space:]]+(-[A-Za-z]+[[:space:]]+)*-[A-Za-z]*s[A-Za-z]*[[:space:]]+(-[A-Za-z]+[[:space:]]+)*(--[[:space:]]+)?['\"]?(/(opt|usr)/[^'\" ;|&]+)['\"]?[[:space:]]+['\"]?/usr/bin/([^'\" ;|&/]+)['\"]?([[:space:];|&].*)?\$#\4 \6#p" \
        .deb-control/postinst | sort -u | while read -r target name; do
        case "$target" in
          /opt/*) real="$out$target" ;;
          *) real="$out''${target#/usr}" ;;
        esac
        [ -e "$real" ] && [ ! -e "$out/bin/$name" ] && [ ! -L "$out/bin/$name" ] || continue
        echo "deb-app: bin/$name -> $target (from postinst)"
        mkdir -p "$out/bin"
        ln -s "$real" "$out/bin/$name"
      done
    fi
  '';

  # Scripts in the .deb's /usr/bin that start the app by its /opt path
  # (ONLYOFFICE's onlyoffice-desktopeditors runs
  # /opt/onlyoffice/desktopeditors/DesktopEditors): each /opt/<folder> the
  # package has is pointed at $out/opt/<folder>. Only text scripts (#!), not
  # links or programs.
  binScripts = ''
    if [ -d "$out/bin" ] && [ -d "$out/opt" ]; then
      for script in "$out"/bin/*; do
        [ -f "$script" ] && [ ! -L "$script" ] || continue
        [ "$(head -c2 "$script")" = "#!" ] || continue
        for top in "$out"/opt/*; do
          t=/opt/$(basename "$top")
          grep -qF "$t" "$script" || continue
          echo "deb-app: bin/$(basename "$script") runs $t: pointed at the package"
          sed -i -E "s#(^|[^A-Za-z0-9_./-])$t([/\"' ]|\$)#\1$out$t\2#g" "$script"
        done
      done
    fi
  '';

  # Desktop entries a postinst copies out of /opt instead of shipping in
  # /usr/share/applications (Webex: `cp $INSTALL_DIR/bin/webex.desktop
  # /usr/share/applications`). Only when the package has none of its own.
  optDesktop = ''
    own=no
    for desktop in "$out"/share/applications/*.desktop; do
      [ -e "$desktop" ] && own=yes
    done
    if [ $own = no ] && [ -d "$out/opt" ]; then
      find "$out/opt" -name '*.desktop' -type f | while read -r desktop; do
        grep -q '^\[Desktop Entry\]' "$desktop" || continue
        echo "deb-app: desktop entry $(basename "$desktop") from opt/"
        mkdir -p "$out/share/applications"
        cp "$desktop" "$out/share/applications/"
      done
    fi
  '';

  # Icons a .deb keeps under /opt and copies into the icon theme from its
  # maintainer script, which never runs here (A7): Chromium-style browsers
  # (Brave, Chrome, Edge) ship /opt/<vendor>/<app>/product_logo_48.png and
  # run `xdg-icon-resource install` in postinst, so their desktop entry's
  # `Icon=brave-origin` names an icon nothing installs. For each desktop
  # entry whose Icon= name has no icon in the package, take the images
  # under opt/ named after it (<name>.png/.svg) or, failing that, Chromium's
  # product_logo_<size>.png, and install them as share/icons/hicolor/
  # <size>x<size>/apps/<name>.png (the size read from the PNG itself;
  # scalable/ for SVG; share/pixmaps/ when no size fits the theme).
  icons = ''
    put_icon() {  # put_icon FILE DEST: never replaces the .deb's own icons
      [ -e "$2" ] && return 0
      mkdir -p "$(dirname "$2")"
      cp "$1" "$2"
    }
    if [ -d "$out/share/applications" ] && [ -d "$out/opt" ]; then
      for desktop in "$out"/share/applications/*.desktop; do
        [ -f "$desktop" ] || continue
        { grep '^Icon=' "$desktop" || true; } | cut -d= -f2- | sort -u | while read -r icon; do
          case "$icon" in "" | */*) continue ;; esac
          icon=''${icon%.png}; icon=''${icon%.svg}
          if find "$out/share/icons" "$out/share/pixmaps" \
               \( -name "$icon.png" -o -name "$icon.svg" -o -name "$icon.xpm" \) \
               2>/dev/null | grep -q .; then
            continue
          fi
          found=$(find "$out/opt" -type f \( -name "$icon.png" -o -name "$icon.svg" \))
          [ -n "$found" ] || found=$(find "$out/opt" -type f -name 'product_logo_*.png')
          [ -n "$found" ] || continue
          echo "deb-app: icon $icon from the files under opt/"
          printf '%s\n' "$found" | {
            largest=""; largest_size=0
            while read -r image; do
              case "$image" in
                *.svg)
                  put_icon "$image" "$out/share/icons/hicolor/scalable/apps/$icon.svg"
                  continue ;;
              esac
              # A PNG's width and height are the big-endian words at bytes
              # 16 and 20 (its IHDR chunk).
              b=$(od -An -tu1 -j16 -N8 "$image")
              set -- $b
              [ $# -eq 8 ] || continue
              w=$(( ($1 << 24) + ($2 << 16) + ($3 << 8) + $4 ))
              h=$(( ($5 << 24) + ($6 << 16) + ($7 << 8) + $8 ))
              [ "$w" -eq "$h" ] || continue
              if [ "$w" -gt "$largest_size" ]; then largest=$image; largest_size=$w; fi
              case " 16 22 24 32 48 64 96 128 192 256 512 " in
                *" $w "*) put_icon "$image" "$out/share/icons/hicolor/''${w}x''${w}/apps/$icon.png" ;;
              esac
            done
            # No size the theme lists: the largest as a plain pixmap.
            if [ -n "$largest" ] && ! find "$out/share/icons/hicolor" -name "$icon.png" \
                 2>/dev/null | grep -q .; then
              put_icon "$largest" "$out/share/pixmaps/$icon.png"
            fi
          }
        done
      done
    fi
  '';
in
prebuilt {
  inherit app src unpack layout extraFixup;
  extraEnv = lib.concatStringsSep " " (lib.filter (s: s != "") [ extraEnv extraFlags ]);
  unpackNativeBuildInputs = [ dpkg ];
  extraBase = ubuntuBase;
  extraDeps = fromDepends;
  sourceLabel = "deb-app";
}
