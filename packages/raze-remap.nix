{ lib, rustPlatform, pkg-config, makeWrapper, udev, libxkbcommon, wayland
, libx11, libxcursor, libxi, libxrandr, src }:
rustPlatform.buildRustPackage {
  pname = "raze-remap";
  version = "0.1.0";
  inherit src;
  cargoLock.lockFile = src + "/Cargo.lock";
  cargoBuildFlags = [ "-p" "raze-remap-gui" ];
  nativeBuildInputs = [ pkg-config makeWrapper ];
  buildInputs = [ udev ];
  postInstall = ''
    install -Dm644 dist/desktop/raze-remap.desktop "$out/share/applications/raze-remap.desktop"
    install -Dm644 dist/udev/70-naga-v2-hyperspeed.rules "$out/lib/udev/rules.d/70-naga-v2-hyperspeed.rules"
    wrapProgram "$out/bin/raze-remap-gui" \
      --prefix LD_LIBRARY_PATH : "${lib.makeLibraryPath [ libxkbcommon wayland libx11 libxcursor libxi libxrandr ]}"
  '';
}
