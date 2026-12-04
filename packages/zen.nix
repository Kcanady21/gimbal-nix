{ appimageTools, fetchurl, ffmpeg_8-headless, libva }:
let
  version = "1.24.3b";
  src = fetchurl {
    url = "https://github.com/zen-browser/desktop/releases/download/${version}/zen-x86_64.AppImage";
    sha256 = "4fdbf6a99911b240062366c0ecb0b4c683346a9041fe317069d767053563fa15";
  };
  contents = appimageTools.extract { pname = "zen"; inherit version src; };

  # Video: Firefox-based browsers decode H.264 and AAC with the system's
  # FFmpeg, loaded at run time by soname (libavcodec.so.NN). Without it only
  # their own VP8/VP9/AV1 decoders work, and most sites' MP4 video fails with
  # "The media could not be loaded…" (the laptop, Dec 4). Zen 1.24.3b knows
  # libavcodec 53-62, so FFmpeg 8 (62); FFmpeg 9 needs Firefox 153.1 or
  # later, as nixpkgs' own Firefox wrapper says. libva is for hardware
  # decoding through VA-API.
  ffmpeg = ffmpeg_8-headless;
  avcodec = "libavcodec.so.62";
in appimageTools.wrapType2 {
  pname = "zen";
  inherit version src;
  extraPkgs = _: [ ffmpeg libva ];
  extraInstallCommands = ''
    # A Zen update that stops loading this FFmpeg fails here, not on video.
    grep -aq '${avcodec}' ${contents}/libxul.so || {
      echo "zen ${version} doesn't load ${avcodec}: pick the FFmpeg it does (packages/zen.nix)" >&2
      exit 1
    }
    [ -e ${ffmpeg.lib}/lib/${avcodec} ] || {
      echo "${ffmpeg.name} has no ${avcodec}" >&2
      exit 1
    }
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
