{ stdenv, fetchurl, dpkg, autoPatchelfHook, makeWrapper, pkg-config, wrapGAppsHook4
, gtk4, libadwaita, libglvnd, glib, wayland, cairo, gdk-pixbuf, graphene, pango }:
stdenv.mkDerivation {
  pname = "gimbal-files";
  version = "0.1.8";
  src = fetchurl {
    url = "https://kcanady21.github.io/gimbal-files/apt/pool/main/g/gimbal-files/gimbal-files_0.1.8_amd64.deb";
    sha256 = "a84bd35035a3e2a7a5b14b2d137ab38e258befb342aa51811d39b670729586c3";
  };
  nativeBuildInputs = [ dpkg autoPatchelfHook makeWrapper pkg-config wrapGAppsHook4 ];
  buildInputs = [ stdenv.cc.cc.lib gtk4 libadwaita libglvnd glib wayland cairo gdk-pixbuf graphene pango ];
  unpackPhase = "dpkg-deb -x $src .";
  installPhase = ''
    runHook preInstall
    mkdir -p "$out"
    cp -a usr/bin usr/share "$out/"
    services="$out/share/dbus-1/services"
    mv "$services/io.github.kcanady21.GimbalFiles.FileManager1.service" \
      "$services/org.freedesktop.FileManager1.service"
    substituteInPlace "$services"/*.service \
      --replace-fail /usr/bin/ "$out/bin/"
    # Avoid a circular wait when the portal frontend activates this backend.
    mkdir -p "$out/lib"
    $CC -shared -fPIC "${./gimbal-files-portal.c}" $(pkg-config --cflags --libs gtk4) \
      -o "$out/lib/libgimbal-files-portal.so"
    makeWrapper "$out/bin/gimbal-files" "$out/bin/.gimbal-files-portal" \
      --prefix LD_PRELOAD : "$out/lib/libgimbal-files-portal.so" --add-flags --portal
    substituteInPlace "$services/org.freedesktop.impl.portal.desktop.gimbal.service" \
      --replace-fail "$out/bin/gimbal-files --portal" "$out/bin/.gimbal-files-portal"
    runHook postInstall
  '';
}
