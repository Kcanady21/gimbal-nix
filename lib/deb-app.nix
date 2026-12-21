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
#   .deb's Depends: maps to (lib/deb-depends.nix). A program (or Qt's
#   platform plugin) with a library still missing fails the build, and
#   gimbald retries with mode "fhs". Optional modules the app only opens
#   while running may miss libraries: that part of the app doesn't load
#   (the build log names it), the rest works.
# mode "fhs": the unpacked .deb runs inside an FHS environment
#   (buildFHSEnv with appimageTools' library set), with its /opt bound in.
#
# Both: maintainer scripts never run (A7); Chromium's setuid chrome-sandbox
# is dropped (Electron then uses the user-namespace sandbox, as Claude
# Desktop does here); desktop files and /usr/bin and /opt programs get
# wrappers in $out/bin; desktop entries point at those wrappers.
{ lib, pkgs, stdenv, dpkg, autoPatchelfHook, makeWrapper
, wrapGAppsHook3, buildFHSEnv, appimageTools, writeShellScript, xdg-utils
# Gimbal's R (packages/gimbal-r), for RStudio: apps.nix builds RStudio with
# R's own package set and passes it (HANDOFF-16).
, gimbalR ? null }:
app:
let
  depMap = import ./deb-depends.nix pkgs;
  fromDepends = lib.concatMap (d: depMap.${d} or [ ]) (app.depends or [ ])
    ++ ((import ./deb-extra-libs.nix { inherit pkgs gimbalR; }).${app.id} or [ ]);
  # Settings a vendor's program needs to find things that live elsewhere on
  # NixOS (lib/deb-extra-env.nix), given to every wrapper it gets.
  extraEnv = lib.concatStringsSep " " (lib.mapAttrsToList
    (name: value: "--set-default ${lib.escapeShellArg name} ${lib.escapeShellArg value}")
    ((import ./deb-extra-env.nix { inherit pkgs gimbalR; }).${app.id} or { }));
  # Changes after wrapping, by package name (lib/deb-extra-fixup.nix).
  extraFixup = (import ./deb-extra-fixup.nix { inherit stdenv; }).${app.id} or "";

  inherit (import ./desktop-libs.nix pkgs) libs runtimeLibs;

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

  meta = {
    description = app.summary or app.id;
    platforms = [ "x86_64-linux" ];
    # A vendor's binary, not built from source here.
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
  };

  # Rewrites each desktop entry's Exec and TryExec to a program in $out/bin
  # (made by `makeLauncher`), by its bare name, and absolute Icon paths into
  # $out. The bare name is found on PATH (/run/current-system/sw/bin) when
  # the entry is opened, so a launcher that still holds the entry from
  # before an update opens the updated app, not the old store copy (Claude
  # Desktop reopened as the old version after an update, Dec 10, 2026).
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
        case "$exec_line" in
          # A quoted program path may hold spaces (Mullvad's
          # "/opt/Mullvad VPN/mullvad-vpn").
          \"*) program=''${exec_line#\"}; program=''${program%%\"*} ;;
          *) program=''${exec_line%% *} ;;
        esac
        if [ -n "$program" ]; then
          name=$(basename "$program")
          ${makeLauncher} "$program" "$name"
          sed -i -E "s#^(Try)?Exec=\"?$program\"?#\1Exec=$name#" "$desktop"
        fi
        sed -i -e "s#^Icon=/opt/#Icon=$out/opt/#" -e "s#^Icon=/usr/#Icon=$out/#" "$desktop"
      done
    fi
  '';

  # Apps on Gimbal's apt bridge list (lib/apt-bridge.nix, M30): their
  # listed programs start through `gimbal-apt-bridge run <id> --`, so the
  # launcher's own apt-driven Install and Update buttons reach gimbald.
  # In libexec/gimbal-apt-bridge/:
  # - usr-bin/<name>: a link to each of the .deb's /usr/bin programs' real
  #   file. The bridge copies them into its view's /usr/bin, where Ubuntu
  #   has them: ArtCraft Launcher updates itself only when it runs as
  #   /usr/bin/artcraft-launcher, and copies its MCP gateway from beside
  #   itself.
  # - <name>: the program's usual settings (GTK, xdg-utils), then
  #   /usr/bin/<name>; it works only in the view.
  # - <name>.direct: the program as it was, for when Gimbal Manager's
  #   bridge isn't on the system.
  # Only programs patched in place (a .<name>-wrapped file) get a
  # usr-bin/ link; others start as they were, through the bridge.
  bridgeWrap = lib.optionalString (app ? aptBridge) ''
    b="$out/libexec/gimbal-apt-bridge"
    mkdir -p "$b/usr-bin"
    for program in "$out"/bin/*; do
      name=$(basename "$program")
      if [ -e "$out/bin/.$name-wrapped" ]; then
        ln -s "$out/bin/.$name-wrapped" "$b/usr-bin/$name"
      fi
    done
    for name in ${lib.escapeShellArgs (app.aptBridge.programs or [ app.id ])}; do
      [ -e "$out/bin/$name" ] || continue
      echo "deb-app: bin/$name starts through Gimbal's apt bridge"
      mv "$out/bin/$name" "$b/$name.direct"
      if [ -L "$b/usr-bin/$name" ]; then
        real=$(readlink "$b/usr-bin/$name")
        makeShellWrapper "$real" "$b/$name" \
          "''${gappsWrapperArgs[@]}" --prefix PATH : "${xdg-utils}/bin"
        substituteInPlace "$b/$name" --replace-fail "\"$real\"" "\"/usr/bin/$name\""
      else
        ln -s "$name.direct" "$b/$name"
      fi
      cat > "$out/bin/$name" <<WRAP
    #!${stdenv.shell}
    # The bridge is a part of the app's room (M51); an older Gimbal Manager
    # has only the bridge.
    for start in gimbal-room gimbal-apt-bridge; do
      if [ -x "/run/current-system/sw/bin/\$start" ]; then
        exec "/run/current-system/sw/bin/\$start" run ${lib.escapeShellArg app.id} -- "$b/$name" "\$@"
      fi
    done
    exec "$b/$name.direct" "\$@"
    WRAP
      chmod +x "$out/bin/$name"
    done
  '';

  # Every program in $out/bin starts in the app's room (M51).
  roomWrap = (import ./room.nix { inherit lib stdenv; }).wrap {
    inherit (app) id;
    bridge = lib.optionals (app ? aptBridge) (app.aptBridge.programs or [ app.id ]);
  };

  patched = stdenv.mkDerivation {
    pname = app.id;
    inherit (app) version;
    inherit src meta;
    nativeBuildInputs = [ dpkg autoPatchelfHook makeWrapper wrapGAppsHook3 ];
    buildInputs = libs ++ ubuntuBase ++ fromDepends;
    runtimeDependencies = runtimeLibs;
    dontWrapGApps = true;
    dontStrip = true;
    # Libraries a program opens by name while it runs (dlopen) aren't in
    # its DT_NEEDED list, so autoPatchelf doesn't see them: Chromium and
    # Electron open GTK this way (file dialogs, theme), Sublime Text its
    # whole toolkit and libcurl. For each patched program or library, the
    # library names written in it that the library set here has (the
    # libraries autoPatchelf searched) get their folder added to the end of
    # its RUNPATH, so what it already loads doesn't change. Files naming no
    # such library are left as they were.
    preFixup = ''
      dlopenRunpath() {
        local file name dir have libc
        local -a add
        # The C library's folder (libc.so.6, libm.so.6...) the loader
        # always searches.
        libc=$(dirname "$(cat "$NIX_CC/nix-support/dynamic-linker")")
        while IFS= read -r -d "" file; do
          isELF "$file" || continue
          have=$(patchelf --print-rpath "$file" 2>/dev/null) || continue
          have=":$have:"
          add=()
          while read -r name; do
            # Already found through its RUNPATH.
            ( IFS=:; for dir in $have; do [ -n "$dir" ] && [ -e "$dir/$name" ] && exit 0; done; exit 1 ) && continue
            for dir in "''${autoPatchelfLibs[@]}"; do
              [ -e "$dir/$name" ] || continue
              [ "$dir" != "$libc" ] || break
              case "$have" in *":$dir:"*) ;; *) add+=("$dir"); have="$have$dir:" ;; esac
              break
            done
          done < <(grep -aoE 'lib[A-Za-z0-9_+-]+(\.[0-9]+)*\.so(\.[0-9]+)*' "$file" | sort -u)
          [ ''${#add[@]} -gt 0 ] || continue
          echo "deb-app: $file opens libraries from: ''${add[*]}"
          patchelf --add-rpath "$(IFS=:; echo "''${add[*]}")" "$file"
        done < <(find "$out" -type f -print0)
      }

      # autoPatchelf is told to accept any missing library (below), and this
      # check fails the build instead when one is missing for something that
      # has to load for the app to start: a program (ELF with an
      # interpreter), with every library it links, or Qt's desktop platform
      # plugins (platforms/libqxcb.so and libqwayland*.so: one of them loads
      # at every start; the embedded ones like eglfs never do on a desktop,
      # and Zoom ships its eglfs plugin without the library it needs).
      # What's left are modules the app opens only for a feature: Chromium's
      # Qt 5/6 shims (used only in a Qt desktop session), extensions' native
      # modules (VS Code's Microsoft sign-in broker), unused Qt plugins.
      requiredLibs() {
        local file interp missing failed=0
        while IFS= read -r -d "" file; do
          isELF "$file" || continue
          if interp=$(patchelf --print-interpreter "$file" 2>/dev/null); then
            # 32-bit or other programs autoPatchelf didn't patch.
            case "$interp" in "$NIX_STORE"/*) ;; *) continue ;; esac
          else
            case "$file" in */platforms/libqxcb.so | */platforms/libqwayland*.so) ;; *) continue ;; esac
            interp=$(cat "$NIX_CC/nix-support/dynamic-linker")
          fi
          missing=$("$interp" --list "$file" 2>&1 | grep -E "not found|error while loading" | sort -u || true)
          [ -n "$missing" ] || continue
          echo "deb-app: $file can't load:" >&2
          echo "$missing" >&2
          failed=1
        done < <(find "$out" -type f -print0)
        if [ $failed -ne 0 ]; then
          echo "deb-app: libraries a program needs to start are missing (above)." >&2
          exit 1
        fi
      }
      # After autoPatchelf, whose hook is already in postFixupHooks.
      postFixupHooks+=(dlopenRunpath requiredLibs)
    '';
    autoPatchelfIgnoreMissingDeps = [ "*" ];
    unpackPhase = unpack;
    installPhase = ''
      runHook preInstall
      ${layout}
      runHook postInstall
    '';
    postFixup = ''
      gappsWrapperArgs+=(${extraEnv})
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
      ${bridgeWrap}
      ${extraFixup}
      ${roomWrap}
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
    targetPkgs = p: (appimageTools.defaultFhsEnvArgs.targetPkgs p) ++ libs ++ ubuntuBase ++ fromDepends ++ [ root xdg-utils ];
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
        printf '#!${stdenv.shell}\nexec ${fhs}/bin/${app.id}-env %q "$@"\n' "$inside" > "$out/bin/$name"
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
      ${bridgeWrap}
      ${roomWrap}
      runHook postInstall
    '';
  };
in
if (app.mode or "patch") == "fhs" then compat else patched
