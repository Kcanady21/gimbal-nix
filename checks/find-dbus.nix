# lib/find-dbus.nix: an app that looks for libdbus as it runs finds it.
#   nix build .#checks.x86_64-linux.find-dbus
#
# Three small packages, installed the way a flake app is (links to the
# package, then this, then its room). One loads libdbus as it runs, as
# rfd's file dialogs do: it fails by itself and works once installed, with
# its arguments and the app's own LD_LIBRARY_PATH kept. One is linked to
# libdbus and one never names it: both stay as they were.
{ pkgs, lib }:
let
  package = name: flags: source: pkgs.runCommandCC name { buildInputs = [ pkgs.dbus ]; nativeBuildInputs = [ pkgs.pkg-config ]; } ''
    mkdir -p "$out/bin"
    cc -o "$out/bin/demo" ${pkgs.writeText "${name}.c" source} ${flags}
  '';
  looks = package "looks-for-dbus" "" ''
    #include <dlfcn.h>
    #include <stdio.h>
    #include <stdlib.h>
    int main(int c, char **v) {
      const char *path = getenv("LD_LIBRARY_PATH");
      printf("%s:%d:%s:%s\n", dlopen("libdbus-1.so.3", RTLD_NOW) ? "found" : "missing", c - 1, c > 1 ? v[1] : "", path ? path : "");
    }
  '';
  linked = package "linked-to-dbus" "$(pkg-config --cflags --libs dbus-1)" ''
    #include <dbus/dbus.h>
    int main(void) { int a, b, c; dbus_get_version(&a, &b, &c); return 0; }
  '';
  plain = package "no-dbus" "" "int main(void) { return 0; }";
  install = package: dbusLib: pkgs.runCommandLocal "${package.name}-installed" { } ''
    mkdir -p "$out"
    ${pkgs.lndir}/bin/lndir -silent ${package} "$out"
    ${(import ../lib/find-dbus.nix { inherit (pkgs) lib stdenv patchelf; }).add { inherit package dbusLib; }}
    ${(import ../lib/room.nix { inherit (pkgs) lib stdenv; }).wrap { id = "demo"; }}
  '';
  dbusLib = pkgs.dbus.lib;
in
pkgs.runCommandLocal "find-dbus.txt" { } ''
  fail() { echo "FAIL: $1" >&2; exit 1; }
  unset LD_LIBRARY_PATH
  case "$(${looks}/bin/demo)" in missing:*) ;; *) fail "the demo finds libdbus by itself, so this checks nothing" ;; esac
  [ "$(${install looks dbusLib}/bin/demo "a b" c)" = "found:2:a b:${dbusLib}/lib" ] || fail "libdbus isn't found, or the arguments changed"
  [ "$(LD_LIBRARY_PATH=/own ${install looks dbusLib}/bin/demo)" = "found:0::/own:${dbusLib}/lib" ] || fail "the app's own folders don't come first"
  case "$(${install looks null}/bin/demo)" in missing:*) ;; *) fail "something was added without a libdbus to add" ;; esac
  for p in ${install linked dbusLib} ${install plain dbusLib}; do
    [ -L "$p/libexec/gimbal-room/demo" ] || fail "$p was changed, though it doesn't look for libdbus"
    "$p/bin/demo" || fail "$p doesn't run"
  done
  echo "ok: an app that looks for libdbus finds it; others are left alone" > $out
''
