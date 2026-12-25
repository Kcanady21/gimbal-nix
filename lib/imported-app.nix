# What an imported app adds to the system: the one gate between a package
# somebody else made and /run/current-system/sw. apps.nix puts every .deb,
# AppImage, tar app and flake app through it (HANDOFF-27).
#
# NixOS links many folders of every package in `environment.systemPackages`
# into the system profile, and root reads some of them: polkitd takes rules
# from share/polkit-1/rules.d, the system bus services and policy from
# share/dbus-1. A .deb's whole usr/ was in its package, so any .deb could
# add those, past its room. So the system gets this package instead, which
# has only (lib/imported-app.py):
# - bin/: the app's programs, each starting in its room;
# - share/applications, icons, pixmaps, mime/packages, metainfo, appdata and
#   man: menu entries, pictures, file types, descriptions and manuals, one
#   kind of file in each;
# - share/dbus-1/services, share/thumbnailers and etc/xdg/autostart, which
#   the desktop starts by itself: only files that start one of the app's own
#   programs, and so its room;
# - libexec/gimbal-apps/<id>/: its programs again, in a folder of its own.
# An allowlist: NixOS adds to the folders it links over time. Shell
# completions aren't on it: the person's own shell runs them, outside the
# room. Everything else (usr/share/<app>, usr/lib/<app>, opt/) stays in the
# app's own package, where its programs look for it.
#
# Nothing here wins over a file the system has: buildEnv takes the lowest
# priority number, and nixpkgs' own go no higher than a few thousand
# (packages other packages bring along count up from 1000). apps.nix also
# lists these packages last, for what buildEnv settles by order.
#
# So a program may lose its name to the system's. The app's menu entries
# name its programs in libexec/gimbal-apps/<id>/ by way of the installed
# system: always the app's own, and always the version installed now, like
# the bare names lib/prebuilt-app.nix writes (a launcher that still holds an
# entry from before an update opens the updated app).
#
# The name stays the package's: Gimbal Manager finds an app's icon, its own
# updater and its failed build by `<id>-<version>`.
{ lib, runCommandLocal, python3 }:
{ id, package }:
let
  folder = lib.strings.sanitizeDerivationName id;
in
lib.setPrio 1000000 (runCommandLocal package.name {
  passthru = (package.passthru or { }) // { importedApp = package; };
  meta = lib.filterAttrs
    (n: _: builtins.elem n [ "description" "homepage" "mainProgram" "platforms" "sourceProvenance" ])
    (package.meta or { });
} ''
  ${python3}/bin/python3 -I ${./imported-app.py} ${package} "$out" ${folder} \
    /run/current-system/sw/libexec/gimbal-apps/${folder}
'')
