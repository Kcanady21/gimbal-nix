# M52 r1 F11: real builds of small fixture tars in both patch and fhs modes.
#   nix build .#checks.x86_64-linux.tar-app-build
#
# Imports each deterministic fixture flat with `builtins.path` under its
# `app.file` name so it lands at the exact store path `lib/tar-app.nix` looks
# for, then builds through `lib.trialApp` in both `patch` and `fhs` modes and
# asserts Exec=, Name=, Icon=, and the launcher in $out/bin.
{ pkgs, lib, trialApp }:
let
  fixture = file:
    let
      raw = ./fixtures/tar + "/${file}";
      sha256 = builtins.hashFile "sha256" raw;
      imported = builtins.path {
        path = raw;
        name = file;
        recursive = false;
        inherit sha256;
      };
    in
    { inherit file sha256 imported; };

  buildOne = { file, id, name, version, program, mode, menu ? null }:
    let f = fixture file;
    in builtins.seq "${f.imported}" (trialApp {
      kind = "tar";
      app = {
        inherit id name version program mode menu;
        inherit (f) file sha256;
      };
    });

  shippedMenu = {
    name = "Shipped App";
    desktopName = "shipped-app.desktop";
    desktop = "shipped-app.desktop";
    icon = "icon.png";
    electron = false;
  };
  shippedPatch = buildOne {
    file = "shipped-1.0.tar";
    id = "shipped-app";
    name = "Shipped App";
    version = "1.0";
    program = "bin/shipped-app";
    mode = "patch";
    menu = shippedMenu;
  };
  shippedFhs = buildOne {
    file = "shipped-1.0.tar";
    id = "shipped-app";
    name = "Shipped App";
    version = "1.0";
    program = "bin/shipped-app";
    mode = "fhs";
    menu = shippedMenu;
  };

  genMenu = {
    name = "Gen Tool";
    desktopName = "gen-tool.desktop";
    icon = "icon.png";
    electron = false;
  };
  genPatch = buildOne {
    file = "generated-1.0.tar";
    id = "gen-tool";
    name = "Gen Tool";
    version = "1.0";
    program = "gen-tool";
    mode = "patch";
    menu = genMenu;
  };
  genFhs = buildOne {
    file = "generated-1.0.tar";
    id = "gen-tool";
    name = "Gen Tool";
    version = "1.0";
    program = "gen-tool";
    mode = "fhs";
    menu = genMenu;
  };

  elecMenu = {
    name = "Demo Elec";
    desktopName = "demo-elec.desktop";
    icon = "icon.png";
    iconAsar = "resources/app.asar";
    electron = true;
  };
  elecPatch = buildOne {
    file = "electron-1.0.tar";
    id = "demo-elec";
    name = "Demo Elec";
    version = "1.0";
    program = "demo-elec";
    mode = "patch";
    menu = elecMenu;
  };
  elecFhs = buildOne {
    file = "electron-1.0.tar";
    id = "demo-elec";
    name = "Demo Elec";
    version = "1.0";
    program = "demo-elec";
    mode = "fhs";
    menu = elecMenu;
  };

  spaceMenu = {
    name = "Space App";
    desktopName = "space-app.desktop";
    icon = "icon.png";
    electron = false;
  };
  spacePatch = buildOne {
    file = "space-1.0.tar";
    id = "space-app";
    name = "Space App";
    version = "1.0";
    program = "My App";
    mode = "patch";
    menu = spaceMenu;
  };
  spaceFhs = buildOne {
    file = "space-1.0.tar";
    id = "space-app";
    name = "Space App";
    version = "1.0";
    program = "My App";
    mode = "fhs";
    menu = spaceMenu;
  };

  injectName = "Weird $HOME `id` App";
  injectMenu = {
    name = injectName;
    desktopName = "inject-app.desktop";
    icon = "icon.png";
    electron = false;
  };
  injectPatch = buildOne {
    file = "inject-1.0.tar";
    id = "inject-app";
    name = injectName;
    version = "1.0";
    program = "we$ird`id`";
    mode = "patch";
    menu = injectMenu;
  };
  injectFhs = buildOne {
    file = "inject-1.0.tar";
    id = "inject-app";
    name = injectName;
    version = "1.0";
    program = "we$ird`id`";
    mode = "fhs";
    menu = injectMenu;
  };

  # The entry starts the program through `env` (M52 r2 G9).
  envPatch = buildOne {
    file = "env-1.0.tar";
    id = "env-app";
    name = "Env App";
    version = "1.0";
    program = "env-app";
    mode = "patch";
    menu = {
      name = "Env App";
      desktopName = "env-app.desktop";
      desktop = "env-app.desktop";
      icon = "icon.png";
      electron = false;
    };
  };

  gaPatch = buildOne {
    file = "gitarchive-1.0.tar";
    id = "ga-tool";
    name = "GA Tool";
    version = "1.0";
    program = "ga-tool";
    mode = "patch";
  };
  macPatch = buildOne {
    file = "macosx-1.0.tar";
    id = "mac-tool";
    name = "Mac Tool";
    version = "1.0";
    program = "mac-tool";
    mode = "patch";
  };
in
pkgs.runCommand "tar-app-build-check" { } ''
  set -euo pipefail

  check_pkg() {
    local label="$1" pkg="$2" bin="$3" desktop="$4" want_name="$5" want_exec="$6" want_icon="$7"
    echo "Checking $label ($pkg)..."
    test -x "$pkg/bin/$bin" || { echo "FAIL: $label missing $pkg/bin/$bin"; exit 1; }
    if [ -n "$desktop" ]; then
      local df="$pkg/share/applications/$desktop"
      test -f "$df" || { echo "FAIL: $label missing $df"; exit 1; }
      grep -Fxq "Name=$want_name" "$df" || { echo "FAIL: $label Name mismatch in $df:"; cat "$df"; exit 1; }
      grep -Fq "Exec=$want_exec" "$df" || { echo "FAIL: $label Exec mismatch (want $want_exec) in $df:"; cat "$df"; exit 1; }
      if [ -n "$want_icon" ]; then
        grep -Fxq "Icon=$want_icon" "$df" || { echo "FAIL: $label Icon mismatch (want $want_icon) in $df:"; cat "$df"; exit 1; }
        test -f "$pkg/share/icons/hicolor/256x256/apps/$want_icon.png" \
          || ls "$pkg/share/icons/hicolor/"*"/apps/$want_icon."* >/dev/null 2>&1 \
          || { echo "FAIL: $label missing icon file for $want_icon"; find "$pkg/share/icons" || true; exit 1; }
      fi
    fi
    echo "ok: $label" >> "$out"
  }

  check_pkg "shipped-patch" "${shippedPatch}" "shipped-app" "shipped-app.desktop" "Shipped App" "shipped-app" "shipped-app"
  # TryExec and Path are dropped, and the Desktop Action's Exec is rewritten
  # too. (`! grep` can't fail a script under `set -e`, so these are `if`s.)
  absent() {
    if grep -q -- "$2" "$1"; then
      echo "FAIL: $1 still has $2:"; cat "$1"; exit 1
    fi
  }
  shippedEntry="${shippedPatch}/share/applications/shipped-app.desktop"
  absent "$shippedEntry" '^TryExec='
  absent "$shippedEntry" '^Path='
  absent "$shippedEntry" '/opt/old/'
  grep -Fxq 'Exec=shipped-app --flag %F' "$shippedEntry"
  grep -Fxq 'Exec=shipped-app --new-window' "$shippedEntry"

  ${pkgs.python3}/bin/python3 ${../lib/tar-desktop.py} --test
  check_pkg "env-patch" "${envPatch}" "env-app" "env-app.desktop" "Env App" "env DEMO=1 env-app %U" "env-app"
  grep -Fxq 'Exec=env-app' "${envPatch}/share/applications/env-app.desktop"

  check_pkg "shipped-fhs" "${shippedFhs}" "shipped-app" "shipped-app.desktop" "Shipped App" "shipped-app" "shipped-app"
  check_pkg "gen-patch" "${genPatch}" "gen-tool" "gen-tool.desktop" "Gen Tool" "gen-tool %U" "gen-tool"
  check_pkg "gen-fhs" "${genFhs}" "gen-tool" "gen-tool.desktop" "Gen Tool" "gen-tool %U" "gen-tool"
  check_pkg "elec-patch" "${elecPatch}" "demo-elec" "demo-elec.desktop" "Demo Elec" "demo-elec %U" "demo-elec"
  check_pkg "elec-fhs" "${elecFhs}" "demo-elec" "demo-elec.desktop" "Demo Elec" "demo-elec %U" "demo-elec"
  check_pkg "space-patch" "${spacePatch}" "space-app" "space-app.desktop" "Space App" "space-app %U" "space-app"
  check_pkg "space-fhs" "${spaceFhs}" "space-app" "space-app.desktop" "Space App" "space-app %U" "space-app"
  check_pkg "inject-patch" "${injectPatch}" "inject-app" "inject-app.desktop" 'Weird $HOME `id` App' "inject-app %U" "inject-app"
  check_pkg "inject-fhs" "${injectFhs}" "inject-app" "inject-app.desktop" 'Weird $HOME `id` App' "inject-app %U" "inject-app"
  check_pkg "git-archive-patch" "${gaPatch}" "ga-tool" "" "" "" ""
  check_pkg "macosx-patch" "${macPatch}" "mac-tool" "" "" "" ""
''
