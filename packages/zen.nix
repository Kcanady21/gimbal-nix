{ appimageTools, fetchurl }:
let
  version = "1.24.3b";
  src = fetchurl {
    url = "https://github.com/zen-browser/desktop/releases/download/${version}/zen-x86_64.AppImage";
    sha256 = "4fdbf6a99911b240062366c0ecb0b4c683346a9041fe317069d767053563fa15";
  };
  contents = appimageTools.extract { pname = "zen"; inherit version src; };
in appimageTools.wrapType2 {
  pname = "zen";
  inherit version src;
  extraInstallCommands = ''
    mkdir -p "$out/share/applications"
    cp ${contents}/*.desktop "$out/share/applications/"
    chmod u+w "$out"/share/applications/*.desktop
    sed -i -E 's|^(Exec=)[^ ]+|\1zen|' "$out"/share/applications/*.desktop
    if [ -d ${contents}/usr/share/icons ]; then
      cp -a ${contents}/usr/share/icons "$out/share/"
    elif [ -f ${contents}/.DirIcon ]; then
      mkdir -p "$out/share/pixmaps"
      cp -L ${contents}/.DirIcon "$out/share/pixmaps/zen.png"
    fi
  '';
}
