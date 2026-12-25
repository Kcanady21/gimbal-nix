# Shared builder for prebuilt vendor apps unpacked under opt/ (lib/deb-app.nix,
# lib/tar-app.nix; M52 T5).
#
# mode "patch" (the default): the programs are patched (autoPatchelfHook) to
#   load their libraries from nixpkgs: the broad desktop set
#   (lib/desktop-libs.nix) plus whatever the caller adds (`extraDeps`). A
#   program (or Qt's platform plugin) with a library still missing fails the
#   build, and gimbald retries with mode "fhs". Optional modules the app only
#   opens while running may miss libraries: that part of the app doesn't load
#   (the build log names it), the rest works.
# mode "fhs": the unpacked files run inside an FHS environment (buildFHSEnv
#   with appimageTools' library set), with its /opt bound in.
#
# Both: desktop files and /usr/bin and /opt programs get wrappers in
# $out/bin; desktop entries point at those wrappers; every program in $out/bin
# starts in the app's room (M51).
{ lib, pkgs, stdenv, autoPatchelfHook, makeWrapper
, wrapGAppsHook3, buildFHSEnv, appimageTools, writeShellScript, xdg-utils }:
{ app
, src
, unpack
, layout
, unpackNativeBuildInputs ? [ ]
, extraDeps ? [ ]
, extraEnv ? ""
, extraFixup ? ""
, sourceLabel ? "deb-app"
, extraBase ? [ ]
}:
let
  inherit (import ./desktop-libs.nix pkgs) libs runtimeLibs;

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
  # Once installed, lib/imported-app.nix names the same program by the
  # app's own lasting path, as the system's programs keep their names.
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
      echo "${sourceLabel}: bin/$name starts through Gimbal's apt bridge"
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
    nativeBuildInputs = unpackNativeBuildInputs ++ [ autoPatchelfHook makeWrapper wrapGAppsHook3 ];
    buildInputs = libs ++ extraBase ++ extraDeps;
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
          echo "${sourceLabel}: $file opens libraries from: ''${add[*]}"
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
          echo "${sourceLabel}: $file can't load:" >&2
          echo "$missing" >&2
          failed=1
        done < <(find "$out" -type f -print0)
        if [ $failed -ne 0 ]; then
          echo "${sourceLabel}: libraries a program needs to start are missing (above)." >&2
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

  # The app's files, unpatched, for the FHS environment.
  root = stdenv.mkDerivation {
    pname = "${app.id}-files";
    inherit (app) version;
    inherit src;
    nativeBuildInputs = unpackNativeBuildInputs;
    dontFixup = true;
    unpackPhase = unpack;
    installPhase = layout;
  };

  fhs = buildFHSEnv {
    pname = "${app.id}-env";
    inherit (app) version;
    targetPkgs = p: (appimageTools.defaultFhsEnvArgs.targetPkgs p) ++ libs ++ extraBase ++ extraDeps ++ [ root xdg-utils ];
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
