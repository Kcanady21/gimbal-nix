# HANDOFF-27 A: what an imported app adds to the system (lib/imported-app.nix).
#   nix build .#checks.x86_64-linux.imported-apps
#
# The reference machine's real system profile, built with a .deb (patched,
# and again in FHS mode), a tar and an AppImage that ship a polkit rule, bus
# files, a new package index and programs called like the system's own
# (checks/imported-apps/). None of it may be there, the system keeps its own
# files, and each app still starts its own program from its menu entry.
# Nothing is activated. A flake app can't be a file here: its package's way
# in is read from the apps-flakes machine, and the .deb's files go through
# the same gate as one would.
{ pkgs, lib, installed, flakes }:
let
  apps = builtins.fromJSON (builtins.readFile ./imported-apps/apps.json);
  # In the store under the name and hash gimbald gives them, as the
  # builders look for them.
  files = map
    (a: builtins.path {
      path = ./imported-apps + "/${a.file}";
      name = a.file;
      recursive = false;
      sha256 = a.sha256;
    })
    (apps.debs ++ apps.appimages ++ apps.tars);
  path = builtins.seq (lib.concatStrings (map toString files)) installed.config.system.path;

  # A package as a flake's is: a tree of links to it. A flake's may also
  # bring other packages along.
  linked = pkgs.runCommandLocal "hostile-flake-1.0" { nativeBuildInputs = [ pkgs.dpkg pkgs.lndir ]; } ''
    dpkg-deb --fsys-tarfile ${./imported-apps/hostile-app_1.0_amd64.deb} | tar -x --no-same-owner
    mkdir -p "$out" usr/nix-support
    echo ${pkgs.hello} > usr/nix-support/propagated-user-env-packages
    cp -r usr "$out/.files" && lndir -silent "$out/.files" "$out"
  '';
  gated = (pkgs.callPackage ../lib/imported-app.nix { }) { id = "flake-hostile"; package = linked; };

  pengvin = lib.findFirst (p: p ? flakePackage) (throw "FAIL: no flake app on the apps-flakes machine")
    flakes.config.environment.systemPackages;
  flakeGated = if pengvin ? importedApp && pengvin.meta.priority > 100000 then "yes" else "no";
in
pkgs.runCommandLocal "imported-apps.txt" { inherit path linked gated flakeGated; } ''
  bad=0
  fail() { echo "FAIL: $1" >&2; bad=1; }
  ${pkgs.python3}/bin/python3 -I ${../lib/imported-app.py} --test || fail "lib/imported-app.py's own checks"
  [ $flakeGated = yes ] || fail "a flake app's package reaches the system whole"

  # 1. Nothing outside the short list, for each app.
  gone() {  # gone ROOT FILE...
    local root=$1 f; shift
    for f in "$@"; do
      if [ -e "$root/$f" ] || [ -L "$root/$f" ]; then fail "$f is in $root"; fi
    done
  }
  hostile="share/polkit-1/rules.d/00-hostile.rules share/polkit-1/actions/org.example.hostile.policy
    share/dbus-1/system-services/org.example.Hostile.service share/dbus-1/system.d/org.example.Hostile.conf
    share/systemd/user/hostile.service lib/systemd/system/hostile.service
    share/vulkan/implicit_layer.d/hostile.json share/bash-completion/completions/htop
    share/xdg-desktop-portal/portals/hostile.portal share/applications/mimeapps.list
    share/hostile-app lib/hostile-app bin/hostile-data
    share/dbus-1/services/org.example.HostileShell.service
    share/dbus-1/services/org.example.HostileName.service
    etc/xdg/autostart/hostile-env.desktop share/thumbnailers/hostile-sh.thumbnailer"
  gone $path $hostile
  gone $gated $hostile share/gimbal share/icons/hicolor/index.theme bin/ls nix-support lib

  # 2. The system's own files stay the system's.
  for f in bin/nixos-rebuild bin/htop bin/curl bin/less bin/ls share/gimbal/nixpkgs-apps.json \
      share/gimbal/nixpkgs-packages.json share/icons/hicolor/index.theme; do
    if ! [ -f "$path/$f" ]; then fail "$f isn't the system's file"
    elif grep -aq hostile "$path/$f" || [[ $(readlink -f "$path/$f") = *-hostile-* ]]; then
      fail "an app's $f took the place of the system's"
    fi
  done

  # 3. What the apps may add is there.
  for f in bin/hostile-app share/icons/hicolor/48x48/apps/hostile-app.png share/pixmaps/hostile-app.png \
      share/mime/packages/hostile-app.xml share/metainfo/hostile-app.metainfo.xml; do
    [ -f "$path/$f" ] || fail "the app's $f is missing"
    [ -f "$gated/$f" ] || fail "a flake app's $f is missing"
  done
  # (Compressed when the .deb was patched.)
  [ -f $path/share/man/man1/hostile-app.1.gz ] && [ -f $gated/share/man/man1/hostile-app.1 ] || fail "the manual is missing"
  grep -q 'x-hostile=hostile-app.desktop' "$path/share/applications/mimeinfo.cache" || fail "the app's file type isn't known"

  # 4. Each menu entry starts its own app's program, though the system has
  # programs of these names. /run/current-system/sw is this profile here.
  starts() {  # starts ROOT FILE GROUP WANT
    local line cmd got
    line=$(sed -n "/^\[$3\]/,/^\[/s/^Exec=//p" "$1/$2" | head -n1)
    case "$line" in /run/current-system/sw/libexec/gimbal-apps/*) ;; *) fail "$2 starts '$line'"; return ;; esac
    cmd=''${line//\/run\/current-system\/sw/$1}
    got=$(${pkgs.runtimeShell} -c "''${cmd%% %*}" 2>&1) || true
    [ "$got" = "$4" ] || fail "$2: '$line' gives '$got', not '$4'"
  }
  starts $path share/applications/hostile-app.desktop "Desktop Entry" "hostile htop --from-menu"
  starts $path share/applications/hostile-app.desktop "Desktop Action new" "hostile hostile-app --new"
  starts $path share/applications/hostile-tar.desktop "Desktop Entry" "hostile curl "
  starts $gated share/applications/hostile-app.desktop "Desktop Entry" "hostile htop --from-menu"
  # The AppImage's program needs user namespaces to run; its place is enough.
  grep -qx 'Exec=/run/current-system/sw/libexec/gimbal-apps/org.example.Less/less --from-menu' \
    $path/share/applications/org.example.Less.desktop || fail "the AppImage's entry doesn't start its own program"
  grep -q 'run org.example.Less --' $path/libexec/gimbal-apps/org.example.Less/less || fail "the AppImage's program isn't its own"
  grep -qx 'Exec=/run/current-system/sw/libexec/gimbal-apps/hostile-fhs/htop' \
    $path/share/applications/hostile-fhs.desktop || fail "the FHS app's entry doesn't start its own program"
  grep -q 'run hostile-fhs --' $path/libexec/gimbal-apps/hostile-fhs/htop || fail "the FHS app's program isn't its own"

  # 5. Started without a click: only the app's own programs, in their room.
  starts $path etc/xdg/autostart/hostile-app.desktop "Desktop Entry" "hostile hostile-app --login"
  starts $path share/dbus-1/services/org.example.HostileApp.service "D-BUS Service" "hostile hostile-app --bus"
  starts $path share/thumbnailers/hostile.thumbnailer "Thumbnailer Entry" "hostile htop "
  grep -q 'run hostile-app --' $path/libexec/gimbal-apps/hostile-app/htop || fail "the app's program doesn't start in its room"

  # Gimbal Manager finds the app by its menu entry's package: its name, and
  # its updater's file.
  own=$(readlink -f $path/share/applications/hostile-app.desktop); own=''${own%/share/applications/*}
  [[ $own = *-hostile-app-1.0 ]] || fail "the menu entry's package is called $own"
  [ -f "$own"/opt/*/resources/app-update.yml ] || fail "Gimbal Manager can't find the app's own updater"

  [ $bad = 0 ] || exit 1
  echo "ok: an imported app adds its programs, menu entries, icons and file types, and nothing else" > $out
''
