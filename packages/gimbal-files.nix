{ stdenv, fetchurl, dpkg, autoPatchelfHook, wrapGAppsHook4
, gtk4, libadwaita, libglvnd, glib, wayland, cairo, gdk-pixbuf, graphene, pango }:
stdenv.mkDerivation {
  pname = "gimbal-files";
  version = "0.1.7";
  src = fetchurl {
    url = "https://kcanady21.github.io/gimbal-files/apt/pool/main/g/gimbal-files/gimbal-files_0.1.7_amd64.deb";
    sha256 = "1d7b9ecf3f7b4b3bda8815d79ea1ff9bc31fe433df36f07fc13efa45cbb59c24";
  };
  nativeBuildInputs = [ dpkg autoPatchelfHook wrapGAppsHook4 ];
  buildInputs = [ stdenv.cc.cc.lib gtk4 libadwaita libglvnd glib wayland cairo gdk-pixbuf graphene pango ];
  unpackPhase = "dpkg-deb -x $src .";
  installPhase = ''
    runHook preInstall
    mkdir -p "$out"
    cp -a usr/bin usr/share "$out/"
    substituteInPlace "$out"/share/dbus-1/services/*.service \
      --replace-quiet /usr/bin/ "$out/bin/"
    runHook postInstall
  '';
}
