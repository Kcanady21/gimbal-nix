# Turns one apps.json entry (a .deb imported by Gimbal Manager through
# gimbald) into a package (gimbal-manager-prompts/SCOPE-APPS.md, A5–A7).
#
# The .deb is already in the Nix store: gimbald added it with
# `nix-store --add-fixed sha256` under `app.file` and keeps it with a GC
# root, so `src` below finds it by name and hash without downloading.
#
# mode "patch" (the default): the programs are patched (autoPatchelfHook) to
#   load their libraries from nixpkgs: a broad desktop set (the one
#   packages/claude-desktop.nix uses, plus common extras) and whatever the
#   .deb's Depends: maps to (lib/deb-depends.nix). Any library still missing
#   fails the build, and gimbald retries with mode "fhs".
# mode "fhs": the unpacked .deb runs inside an FHS environment
#   (buildFHSEnv with appimageTools' library set), with its /opt bound in.
#
# Both: maintainer scripts never run (A7); Chromium's setuid chrome-sandbox
# is dropped (Electron then uses the user-namespace sandbox, as Claude
# Desktop does here); desktop files and /usr/bin and /opt programs get
# wrappers in $out/bin; desktop entries point at those wrappers.
{ lib, pkgs, stdenv, dpkg, autoPatchelfHook, makeWrapper
, wrapGAppsHook3, buildFHSEnv, appimageTools, writeShellScript, xdg-utils }:
app:
let
  depMap = import ./deb-depends.nix pkgs;
  fromDepends = lib.concatMap (d: depMap.${d} or [ ]) (app.depends or [ ]);

  libs = with pkgs; [
    stdenv.cc.cc.lib alsa-lib at-spi2-core cairo cups dbus expat glib gtk3
    gdk-pixbuf pango fontconfig freetype libdrm libgbm libGL libglvnd
    libnotify libsecret libuuid libx11 libxcb libxcomposite libxdamage
    libxext libxfixes libxkbcommon libxrandr libxrender libxtst libxi
    libxcursor libxscrnsaver libxshmfence libxkbfile nspr nss pipewire
    libpulseaudio systemdLibs zlib vulkan-loader wayland libva libseccomp
    libcap_ng libcap libappindicator-gtk3 libayatana-appindicator
  ];

  # Loaded with dlopen at run time, so autoPatchelf can't see them.
  runtimeLibs = with pkgs; [
    libGL libglvnd libnotify libsecret pipewire libpulseaudio systemdLibs
    vulkan-loader wayland libva libappindicator-gtk3 libayatana-appindicator
  ];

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
    ${icons}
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

  meta = {
    description = app.summary or app.id;
    platforms = [ "x86_64-linux" ];
    # A vendor's binary, not built from source here.
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
  };

  # Rewrites each desktop entry's Exec and TryExec to a program in $out/bin
  # (made by `makeLauncher`) and absolute Icon paths into $out.
  desktopFix = makeLauncher: ''
    if [ -d "$out/share/applications" ]; then
      for desktop in "$out"/share/applications/*.desktop; do
        [ -f "$desktop" ] || continue
        # Desktop files from the .deb may be symlinks into the store copy.
        if [ -L "$desktop" ]; then
          cp --remove-destination "$(readlink -f "$desktop")" "$desktop"
        fi
        chmod u+w "$desktop"
        exec_line=$(grep -m1 '^Exec=' "$desktop" | cut -d= -f2-)
        program=''${exec_line%% *}
        program=''${program#\"}; program=''${program%\"}
        if [ -n "$program" ]; then
          name=$(basename "$program")
          ${makeLauncher} "$program" "$name"
          sed -i -E "s#^(Try)?Exec=\"?$program\"?#\1Exec=$out/bin/$name#" "$desktop"
        fi
        sed -i -e "s#^Icon=/opt/#Icon=$out/opt/#" -e "s#^Icon=/usr/#Icon=$out/#" "$desktop"
      done
    fi
  '';

  patched = stdenv.mkDerivation {
    pname = app.id;
    inherit (app) version;
    inherit src meta;
    nativeBuildInputs = [ dpkg autoPatchelfHook makeWrapper wrapGAppsHook3 ];
    buildInputs = libs ++ fromDepends;
    runtimeDependencies = runtimeLibs;
    dontWrapGApps = true;
    dontStrip = true;
    unpackPhase = unpack;
    installPhase = ''
      runHook preInstall
      ${layout}
      runHook postInstall
    '';
    postFixup = ''
      # Wrap a program found at its .deb path (/usr/bin/x, /opt/...) as
      # $out/bin/<name>: GTK settings and xdg-utils for links.
      launcher() {
        local program=$1 name=$2 real
        # Already wrapped by the bin/ loop above (or an earlier entry).
        [ -e "$out/bin/$name" ] && return 0
        case "$program" in
          /opt/*) real="$out$program" ;;
          /usr/*) real="$out''${program#/usr}" ;;
          /*) return 0 ;;
          *) real="$out/bin/$program" ;;
        esac
        real=$(readlink -f "$real") || return 0
        [ -f "$real" ] && [ -x "$real" ] || return 0
        mkdir -p "$out/bin"
        makeWrapper "$real" "$out/bin/$name" \
          "''${gappsWrapperArgs[@]}" --prefix PATH : "${xdg-utils}/bin"
      }
      if [ -d "$out/bin" ]; then
        for program in "$out"/bin/*; do
          name=$(basename "$program")
          real=$(readlink -f "$program")
          case "$real" in "$out"/*) ;; *) continue ;; esac
          [ -f "$real" ] && [ -x "$real" ] || continue
          if [ "$real" = "$program" ]; then
            # The program itself, not a link into opt/: wrap it in place
            # (it moves to .<name>-wrapped).
            wrapProgram "$program" \
              "''${gappsWrapperArgs[@]}" --prefix PATH : "${xdg-utils}/bin"
            continue
          fi
          rm "$program"
          makeWrapper "$real" "$out/bin/$name" \
            "''${gappsWrapperArgs[@]}" --prefix PATH : "${xdg-utils}/bin"
        done
      fi
      ${desktopFix "launcher"}
    '';
  };

  # The .deb's files, unpatched, for the FHS environment.
  root = stdenv.mkDerivation {
    pname = "${app.id}-files";
    inherit (app) version;
    inherit src;
    nativeBuildInputs = [ dpkg ];
    dontFixup = true;
    unpackPhase = unpack;
    installPhase = layout;
  };

  fhs = buildFHSEnv {
    pname = "${app.id}-env";
    inherit (app) version;
    targetPkgs = p: (appimageTools.defaultFhsEnvArgs.targetPkgs p) ++ libs ++ fromDepends ++ [ root xdg-utils ];
    inherit (appimageTools.defaultFhsEnvArgs) multiPkgs;
    extraBwrapArgs = [ "--ro-bind-try ${root}/opt /opt" ];
    runScript = writeShellScript "${app.id}-run" ''exec "$@"'';
  };

  compat = stdenv.mkDerivation {
    pname = app.id;
    inherit (app) version;
    inherit meta;
    dontUnpack = true;
    installPhase = ''
      runHook preInstall
      mkdir -p "$out/bin" "$out/share"
      # Inside the environment the .deb's own paths are real: /usr/bin is
      # the merged FHS /usr, /opt is the .deb's opt.
      launcher() {
        local program=$1 name=$2 inside
        case "$program" in
          /*) inside=$program ;;
          *) inside=/usr/bin/$program ;;
        esac
        [ -e "$out/bin/$name" ] && return 0
        printf '#!${stdenv.shell}\nexec ${fhs}/bin/${app.id}-env %s "$@"\n' "$inside" > "$out/bin/$name"
        chmod +x "$out/bin/$name"
      }
      if [ -d ${root}/bin ]; then
        for program in ${root}/bin/*; do
          launcher "/usr/bin/$(basename "$program")" "$(basename "$program")"
        done
      fi
      for d in applications icons pixmaps; do
        if [ -d ${root}/share/$d ]; then cp -rL ${root}/share/$d "$out/share/"; fi
      done
      chmod -R u+w "$out/share"
      ${desktopFix "launcher"}
      runHook postInstall
    '';
  };
in
if (app.mode or "patch") == "fhs" then compat else patched
