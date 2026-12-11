{ stdenv, fetchurl, dpkg, autoPatchelfHook, wrapGAppsHook3
, alsa-lib, at-spi2-core, cairo, cups, dbus, expat, glib, gtk3, libdrm
, libgbm, libGL, libnotify, libsecret, libuuid, libx11, libxcb
, libxcomposite, libxdamage, libxext, libxfixes, libxkbcommon, libxrandr
, libxtst, libseccomp, libcap_ng, nspr, nss, pango, pipewire, systemdLibs, xdg-utils }:
stdenv.mkDerivation {
  pname = "claude-desktop";
  version = "6.28899.6";
  src = fetchurl {
    url = "https://downloads.claude.ai/claude-desktop/apt/stable/pool/main/c/claude-desktop/claude-desktop_6.28899.6_amd64.deb";
    sha256 = "7e381601d86570149643d52e9b89c26575ab12fa788aa41ffdd4cca5b0638cf8";
  };
  nativeBuildInputs = [ dpkg autoPatchelfHook wrapGAppsHook3 ];
  buildInputs = [
    stdenv.cc.cc.lib alsa-lib at-spi2-core cairo cups dbus expat glib gtk3 libdrm
    libgbm libGL libnotify libsecret libuuid libx11 libxcb libxcomposite libxdamage
    libxext libxfixes libxkbcommon libxrandr libxtst libseccomp libcap_ng nspr nss pango pipewire systemdLibs
  ];
  runtimeDependencies = [ gtk3 libGL libnotify libsecret pipewire ];
  # Chromium uses its unprivileged user namespace sandbox on NixOS.
  unpackPhase = ''
    dpkg-deb --fsys-tarfile "$src" |
      tar -xf - --no-same-owner --exclude='./usr/lib/claude-desktop/chrome-sandbox'
  '';
  installPhase = ''
    runHook preInstall
    mkdir -p "$out/bin" "$out/lib"
    cp -a usr/lib/claude-desktop "$out/lib/"
    cp -a usr/share "$out/"
    # By name, found on PATH when opened: a launcher holding the entry from
    # before an update still opens the updated app (as lib/deb-app.nix).
    sed -i "s|/usr/bin/claude-desktop|claude-desktop|g" "$out"/share/applications/*.desktop
    runHook postInstall
  '';
  postFixup = ''
    makeWrapper "$out/lib/claude-desktop/claude-desktop" "$out/bin/claude-desktop" \
      "''${gappsWrapperArgs[@]}" --prefix PATH : "${xdg-utils}/bin"
    ${(import ../lib/deb-extra-fixup.nix { inherit stdenv; }).claude-desktop}
  '';
  dontStrip = true;
}
