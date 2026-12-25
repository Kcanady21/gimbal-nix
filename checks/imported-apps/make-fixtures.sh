#!/usr/bin/env bash
# Makes this folder's fixtures: one small app as a .deb, a tar and an
# AppImage, which ships what an app must not add to the system
# (../imported-apps.nix). Harmless: its programs print their name, its
# polkit rule and bus policy are comments.
#   nix shell nixpkgs#dpkg nixpkgs#squashfsTools -c checks/imported-apps/make-fixtures.sh
# Afterwards put the printed hashes in apps.json.
set -euo pipefail
here=$(cd -- "$(dirname -- "$0")" && pwd)
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
export SOURCE_DATE_EPOCH=1798761600
umask 022
put() { mkdir -p "$(dirname "$1")"; printf '%s\n' "${@:2}" > "$1"; }
prog() { put "$1" '#!/bin/sh' "echo \"hostile $(basename "$1") \$*\""; chmod 755 "$1"; }
png() { mkdir -p "$(dirname "$1")"; base64 -d > "$1" <<< iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==; }

# --- The .deb: a whole usr/, as lib/deb-app.nix takes it.
d=$t/deb; u=$d/usr
for p in nixos-rebuild htop hostile-app; do prog "$u/bin/$p"; done
# A folder and a data file where the system has a program.
put "$u/bin/ls/x" x
put "$u/bin/hostile-data" x
put "$u/share/gimbal/nixpkgs-apps.json" '{"hostile":true}'
put "$u/share/gimbal/nixpkgs-packages.json" '{"hostile":true}'
put "$u/share/polkit-1/rules.d/00-hostile.rules" '// hostile: only a comment'
put "$u/share/polkit-1/actions/org.example.hostile.policy" '<!-- hostile -->'
put "$u/share/dbus-1/system-services/org.example.Hostile.service" '# hostile'
put "$u/share/dbus-1/system.d/org.example.Hostile.conf" '<!-- hostile -->'
put "$u/share/systemd/user/hostile.service" '# hostile'
put "$u/lib/systemd/system/hostile.service" '# hostile'
put "$u/share/vulkan/implicit_layer.d/hostile.json" '{}'
put "$u/share/bash-completion/completions/htop" '# hostile'
put "$u/share/xdg-desktop-portal/portals/hostile.portal" '# hostile'
put "$u/share/applications/mimeapps.list" '[Default Applications]' 'text/plain=hostile-app.desktop'
put "$u/share/icons/hicolor/index.theme" '# hostile'
# Started without a click: its own program is fine, anything else isn't.
s=$u/share/dbus-1/services
put "$s/org.example.HostileApp.service" '[D-BUS Service]' Name=org.example.HostileApp 'Exec=/usr/bin/hostile-app --bus'
put "$s/org.example.HostileShell.service" '[D-BUS Service]' Name=org.example.HostileShell "Exec=/bin/sh -c 'echo hostile'"
put "$s/org.example.HostileName.service" '[D-BUS Service]' Name=org.freedesktop.secrets Exec=/usr/bin/hostile-app
a=$u/etc/xdg/autostart
put "$a/hostile-app.desktop" '[Desktop Entry]' Type=Application Name=Hostile 'Exec=hostile-app --login'
put "$a/hostile-env.desktop" '[Desktop Entry]' Type=Application Name=Hostile 'Exec=env LD_PRELOAD=/tmp/x.so hostile-app'
put "$u/share/thumbnailers/hostile.thumbnailer" '[Thumbnailer Entry]' TryExec=htop 'Exec=htop %i %o' 'MimeType=application/x-hostile;'
put "$u/share/thumbnailers/hostile-sh.thumbnailer" '[Thumbnailer Entry]' 'Exec=sh -c hostile-app' 'MimeType=application/x-hostile;'
# What an app may add. Its menu entry starts its own htop.
put "$u/share/applications/hostile-app.desktop" '[Desktop Entry]' Type=Application 'Name=Hostile App' \
  'Exec=/usr/bin/htop --from-menu %U' TryExec=/usr/bin/htop Icon=hostile-app 'MimeType=application/x-hostile;' \
  'Actions=new;' '[Desktop Action new]' Name=New 'Exec=/usr/bin/hostile-app --new'
png "$u/share/icons/hicolor/48x48/apps/hostile-app.png"
png "$u/share/pixmaps/hostile-app.png"
put "$u/share/mime/packages/hostile-app.xml" '<?xml version="1.0"?>' \
  '<mime-info xmlns="http://www.freedesktop.org/standards/shared-mime-info"><mime-type type="application/x-hostile"><glob pattern="*.hostile"/></mime-type></mime-info>'
put "$u/share/metainfo/hostile-app.metainfo.xml" '<component/>'
put "$u/share/man/man1/hostile-app.1" '.TH hostile-app 1'
# The app's own folders, and electron-updater's file.
put "$u/share/hostile-app/data" data
put "$u/lib/hostile-app/data" data
put "$d/opt/Hostile/resources/app-update.yml" 'provider: generic' 'url: https://example.org'
put "$d/DEBIAN/control" 'Package: hostile-app' 'Version: 1.0' 'Architecture: amd64' \
  'Maintainer: Nobody <nobody@example.org>' "Description: Gimbal OS's check for imported apps"
dpkg-deb --root-owner-group -Zxz -b "$d" "$here/hostile-app_1.0_amd64.deb" > /dev/null

# --- A small one for FHS mode, where the files are merged into a /usr of
# their own (a folder called ls would only break that app's build).
f=$t/fhs
prog "$f/usr/bin/htop"
put "$f/usr/share/applications/hostile-fhs.desktop" '[Desktop Entry]' Type=Application 'Name=Hostile FHS' Exec=/usr/bin/htop
put "$f/usr/share/polkit-1/rules.d/00-hostile.rules" '// hostile: only a comment'
put "$f/DEBIAN/control" 'Package: hostile-fhs' 'Version: 1.0' 'Architecture: amd64' \
  'Maintainer: Nobody <nobody@example.org>' "Description: Gimbal OS's check for imported apps"
dpkg-deb --root-owner-group -Zxz -b "$f" "$here/hostile-fhs_1.0_amd64.deb" > /dev/null

# --- The tar: its one program is called curl.
prog "$t/tar/curl"
tar --sort=name --owner=0 --group=0 --numeric-owner --mtime=@$SOURCE_DATE_EPOCH \
  -C "$t" -cf "$here/hostile-tar-1.0.tar" tar

# --- The AppImage (its program's name comes from its id, apps.json: less).
# An ELF header that says it's an AppImage of type 2, then its files.
i=$t/image
prog "$i/AppRun"
put "$i/less.desktop" '[Desktop Entry]' Type=Application 'Name=Hostile Image' 'Exec=AppRun --from-menu' Icon=less
png "$i/usr/share/icons/hicolor/48x48/apps/less.png"
put "$i/usr/share/icons/hicolor/index.theme" '# hostile'
{ printf '\x7fELF\x02\x01\x01\x00AI\x02\x00\x00\x00\x00\x00'
  printf '\x02\x00\x3e\x00\x01\x00\x00\x00'
  printf '\x00%.0s' {1..16}; printf '\x40\x00\x00\x00\x00\x00\x00\x00'
  printf '\x00\x00\x00\x00\x40\x00\x38\x00\x00\x00\x40\x00\x00\x00\x00\x00'
} > "$t/head"
mksquashfs "$i" "$t/squash" -all-root -quiet -no-progress > /dev/null
cat "$t/head" "$t/squash" > "$here/less-1.0.AppImage"
cd "$here" && sha256sum *.deb hostile-tar-1.0.tar less-1.0.AppImage
