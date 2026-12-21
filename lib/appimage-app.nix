# Turns one apps.json `appimages` entry (an AppImage imported by Gimbal
# Manager through gimbald) into a package (gimbal-manager-prompts/
# P5a-appimages.md, B3, B4).
#
# The AppImage is already in the Nix store: gimbald added it with
# `nix-store --add-fixed sha256` under `app.file` and keeps it with a GC
# root, so `src` below finds it by name and hash without downloading.
#
# appimageTools.wrapType2 runs the app in an FHS environment (so there is
# no patch/FHS retry as with .debs), with lib/desktop-libs.nix added. The
# program is `$out/bin/<program>`: the id's last dotted part, lowercased
# (gm_core::appimage::program_name). The AppImage's own desktop file is
# installed as `<id>.desktop`, pointing at that program, with its icons.
{ lib, pkgs, stdenv, appimageTools }:
app:
let
  inherit (import ./desktop-libs.nix pkgs) libs;
  program = lib.toLower (lib.last (lib.splitString "." app.id));
  version = lib.strings.sanitizeDerivationName app.version;

  # The stored AppImage, by name and hash (as lib/deb-app.nix's .deb).
  src = stdenv.mkDerivation {
    name = app.file;
    outputHashMode = "flat";
    outputHashAlgo = "sha256";
    outputHash = app.sha256;
    preferLocalBuild = true;
    allowSubstitutes = false;
    dontUnpack = true;
    buildCommand = ''
      echo "${app.file} (${app.id} ${app.version}) isn't in the Nix store. It was imported with Gimbal Manager; add it again from its AppImage file." >&2
      exit 1
    '';
  };

  contents = appimageTools.extract { pname = program; inherit version src; };
in
appimageTools.wrapType2 {
  pname = program;
  inherit version src;
  extraPkgs = _: libs;

  extraInstallCommands = ''
    contents=${contents}
    desktop=""
    for f in "$contents"/*.desktop; do
      [ -e "$f" ] || continue
      desktop=$f
      break
    done
    if [ -n "$desktop" ]; then
      mkdir -p "$out/share/applications"
      target="$out/share/applications/${app.id}.desktop"
      cp -L "$desktop" "$target"
      chmod u+w "$target"
      # Exec keeps its arguments (%U and the like); TryExec would name a
      # program inside the image.
      sed -i -E \
        -e "s#^Exec=(\"[^\"]*\"|[^ ]+)#Exec=$out/bin/${program}#" \
        -e '/^TryExec=/d' \
        "$target"
      icon=$(sed -n 's/^Icon=//p' "$target" | head -n1)
      if [ -d "$contents/usr/share/icons" ]; then
        mkdir -p "$out/share"
        cp -rL "$contents/usr/share/icons" "$out/share/" || true
        chmod -R u+w "$out/share/icons"
      fi
      # Without icons in the theme, the AppImage's own .DirIcon.
      if [ -n "$icon" ] && ! find "$out/share/icons" -name "$icon.*" 2>/dev/null | grep -q . \
          && [ -e "$contents/.DirIcon" ]; then
        mkdir -p "$out/share/pixmaps"
        ext=png
        if head -c 512 "$contents/.DirIcon" | grep -q '<svg'; then ext=svg; fi
        cp -L "$contents/.DirIcon" "$out/share/pixmaps/${app.id}.$ext"
        sed -i -E "s|^Icon=.*|Icon=${app.id}|" "$target"
      fi
    fi
    # It starts in its room (M51).
    ${(import ./room.nix { inherit lib stdenv; }).wrap { inherit (app) id; }}
  '';

  meta = {
    description = if (app.summary or "") != "" then app.summary else app.name;
    platforms = [ "x86_64-linux" ];
    # A publisher's binary, not built from source here.
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    mainProgram = program;
  };
}
