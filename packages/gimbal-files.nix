{ stdenv, fetchurl, dpkg, autoPatchelfHook, makeWrapper, wrapGAppsHook4
, gtk4, libadwaita, libglvnd, glib, wayland, cairo, gdk-pixbuf, graphene, pango }:
stdenv.mkDerivation {
  pname = "gimbal-files";
  version = "0.1.8";
  src = fetchurl {
    url = "https://kcanady21.github.io/gimbal-files/apt/pool/main/g/gimbal-files/gimbal-files_0.1.8_amd64.deb";
    sha256 = "a84bd35035a3e2a7a5b14b2d137ab38e258befb342aa51811d39b670729586c3";
  };
  nativeBuildInputs = [ dpkg autoPatchelfHook makeWrapper wrapGAppsHook4 ];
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
    # GTK and libadwaita must avoid querying the portal during backend activation.
    makeWrapper "$out/bin/gimbal-files" "$out/bin/.gimbal-files-portal" \
      --set GDK_DEBUG no-portals --set ADW_DISABLE_PORTAL 1 --add-flags --portal
    substituteInPlace "$services/org.freedesktop.impl.portal.desktop.gimbal.service" \
      --replace-fail "$out/bin/gimbal-files --portal" "$out/bin/.gimbal-files-portal"
    runHook postInstall
  '';
}
