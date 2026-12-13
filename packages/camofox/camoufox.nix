# Camoufox, the Firefox Camofox drives (AI8). Camofox pins this release in
# lib/camoufox-download.js; it is fetched from upstream's own release and
# patched for NixOS, so nothing downloads at run time.
{ lib, stdenv, fetchzip, autoPatchelfHook, makeWrapper, unzip,
  glib, gtk3, gdk-pixbuf, pango, cairo, atk, freetype, fontconfig,
  dbus, dbus-glib, alsa-lib, libGL, libdrm, libnotify, cups, nspr, nss,
  libxkbcommon, zlib, patchelfUnstable, libva, pipewire, curl, pciutils,
  xorg, ... }:
let
  version = "152.0.4-beta.30";
  runtimeLibs = [
    glib gtk3 gdk-pixbuf pango cairo atk freetype fontconfig
    dbus dbus-glib alsa-lib libGL libdrm libnotify cups nspr nss
    libxkbcommon zlib
    xorg.libX11 xorg.libXcomposite xorg.libXdamage xorg.libXext xorg.libXfixes
    xorg.libXrandr xorg.libXrender xorg.libXcursor xorg.libXi xorg.libxcb
    xorg.libXtst xorg.libXt xorg.libSM xorg.libICE
  ];
in
stdenv.mkDerivation {
  pname = "camoufox";
  inherit version;
  src = fetchzip {
    url = "https://github.com/daijro/camoufox/releases/download/v${version}/camoufox-${version}-lin.x86_64.zip";
    hash = "sha256-kVEMDYEPN4PIxgcjJehrdfjkrMLORhTWUYvfxFDCGZ4=";
    stripRoot = false;
  };
  nativeBuildInputs = [ autoPatchelfHook makeWrapper unzip patchelfUnstable ];
  buildInputs = runtimeLibs;
  # Firefox's "relrhack" processes relocations from a fixed offset;
  # patchelf must not clobber the sections that carry it.
  patchelfFlags = [ "--no-clobber-old-sections" ];
  # Libraries Firefox opens at run time (libGL, notifications) are found
  # through this path even when they are not DT_NEEDED entries.
  runtimeDependencies = runtimeLibs ++ [ curl pciutils libva.out pipewire ];
  appendRunpaths = [ "${pipewire}/lib" ];
  dontConfigure = true;
  dontBuild = true;
  installPhase = ''
    runHook preInstall
    mkdir -p $out/lib/camoufox $out/bin
    cp -a . $out/lib/camoufox/
    chmod -R u+w $out/lib/camoufox
    # camoufox-js reads this (the release archive itself has none).
    printf '%s\n' '{"version":"152.0.4","release":"beta.30"}' > $out/lib/camoufox/version.json
    ln -s $out/lib/camoufox/camoufox-bin $out/bin/camoufox
    ln -s $out/lib/camoufox/camoufox-bin $out/bin/camoufox-bin
    runHook postInstall
  '';
  meta = {
    description = "Camoufox, the anti-detection Firefox Camofox drives";
    homepage = "https://github.com/daijro/camoufox";
    license = lib.licenses.mpl20;
    platforms = [ "x86_64-linux" ];
    mainProgram = "camoufox";
  };
}