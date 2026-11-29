{ stdenv, fetchurl, dpkg, autoPatchelfHook, makeWrapper
, libxkbcommon, wayland, libx11, libxcb, libxcursor, libxi, libxrandr
, vulkan-loader, libglvnd, libudev-zero }:
stdenv.mkDerivation {
  pname = "artcraft-launcher";
  version = "0.20.3";
  src = fetchurl {
    url = "https://github.com/storytold/craft-launcher/releases/download/v0.20.3/artcraft-launcher-0.20.3-linux-x86_64.deb";
    sha256 = "9eff43c8b2fb02d32ae6c64ac5cd49748df5d55c97b78f850bbefce685b186ed";
  };
  nativeBuildInputs = [ dpkg autoPatchelfHook makeWrapper ];
  buildInputs = [ stdenv.cc.cc.lib libxkbcommon wayland libx11 libxcb libxcursor libxi libxrandr vulkan-loader libglvnd libudev-zero ];
  runtimeDependencies = [ libxkbcommon wayland libx11 libxcursor libxi libxrandr vulkan-loader libglvnd ];
  unpackPhase = "dpkg-deb -x $src .";
  installPhase = ''
    runHook preInstall
    mkdir -p "$out"
    cp -a usr/bin usr/share "$out/"
    runHook postInstall
  '';
}
