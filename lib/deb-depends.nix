# Debian package names (a .deb's Depends:) -> the nixpkgs packages with the
# same libraries, for lib/deb-app.nix. Only libraries matter here: tools a
# .deb depends on (bash, coreutils...) are already on Gimbal OS. Names not
# listed are skipped; the broad library set in deb-app.nix covers most of
# them, and anything still missing makes gimbald retry as an FHS
# environment (gimbal-manager-prompts/SCOPE-APPS.md, A6).
pkgs:
with pkgs;
let
  # FFmpeg's libraries, by the Debian package name, from the nixpkgs FFmpeg
  # with the same sonames: Ubuntu 22.04 has FFmpeg 4.4 (libavcodec58),
  # 24.04 6.1 (60), Debian 13 7.1 (61), newer ones 8 (62). nixpkgs has no
  # FFmpeg 5 (59), so those names fall through to the FHS retry.
  ffmpegNames = ffmpeg: names: lib.genAttrs names (_: [ ffmpeg.lib ]);
in
ffmpegNames ffmpeg_4 [
  "libavcodec58" "libavformat58" "libavutil56" "libavfilter7" "libavdevice58"
  "libswscale5" "libswresample3" "libpostproc55"
]
// ffmpegNames ffmpeg_6 [
  "libavcodec60" "libavformat60" "libavutil58" "libavfilter9" "libavdevice60"
  "libswscale7" "libswresample4" "libpostproc57"
]
// ffmpegNames ffmpeg_7 [
  "libavcodec61" "libavformat61" "libavutil59" "libavfilter10" "libavdevice61"
  "libswscale8" "libswresample5" "libpostproc58"
]
// ffmpegNames ffmpeg_8 [
  "libavcodec62" "libavformat62" "libavutil60" "libavfilter11" "libavdevice62"
  "libswscale9" "libswresample6"
]
// {
  # C and C++ runtime
  libc6 = [ ];
  libgcc-s1 = [ stdenv.cc.cc.lib ];
  libstdcxx6 = [ stdenv.cc.cc.lib ];
  "libstdc++6" = [ stdenv.cc.cc.lib ];
  zlib1g = [ zlib ];
  libuuid1 = [ libuuid ];
  libffi8 = [ libffi ];
  libicu72 = [ icu ];
  libicu74 = [ icu ];
  liblzma5 = [ xz ];
  libzstd1 = [ zstd ];
  libbz2-1 = [ bzip2 ];
  libbrotli1 = [ brotli ];
  libsqlite3-0 = [ sqlite ];
  libssl3 = [ openssl ];
  libssl3t64 = [ openssl ];
  libcurl4 = [ curl ];
  libcurl4t64 = [ curl ];
  libkrb5-3 = [ krb5 ];
  libgssapi-krb5-2 = [ krb5 ];
  libcap2 = [ libcap ];
  libseccomp2 = [ libseccomp ];
  libudev1 = [ systemdLibs ];
  libsystemd0 = [ systemdLibs ];
  libusb-1-0-0 = [ libusb1 ];
  libpci3 = [ pciutils ];
  # FUSE 3: nixpkgs' fuse 3.18 provides libfuse3.so.4, so only Debian's
  # libfuse3-4 matches (libfuse3-3 wants .so.3). FUSE 2 (libfuse2) is
  # end-of-life and gone from nixpkgs, so neither is translated (AppImages
  # run through programs.appimage instead).
  libfuse3-4 = [ fuse3 ];

  # GTK and friends
  libgtk-3-0 = [ gtk3 ];
  libgtk-3-0t64 = [ gtk3 ];
  libgtk-4-1 = [ gtk4 ];
  libglib2-0-0 = [ glib ];
  "libglib2.0-0" = [ glib ];
  "libglib2.0-0t64" = [ glib ];
  libpango-1-0-0 = [ pango ];
  "libpango-1.0-0" = [ pango ];
  libcairo2 = [ cairo ];
  "libgdk-pixbuf-2.0-0" = [ gdk-pixbuf ];
  libgdk-pixbuf2-0-0 = [ gdk-pixbuf ];
  "libatk1.0-0" = [ at-spi2-core ];
  "libatk1.0-0t64" = [ at-spi2-core ];
  "libatk-bridge2.0-0" = [ at-spi2-core ];
  "libatk-bridge2.0-0t64" = [ at-spi2-core ];
  "libatspi2.0-0" = [ at-spi2-core ];
  "libatspi2.0-0t64" = [ at-spi2-core ];
  libnotify4 = [ libnotify ];
  libnotify-bin = [ libnotify ];
  libsecret-1-0 = [ libsecret ];
  libappindicator3-1 = [ libappindicator-gtk3 ];
  libayatana-appindicator3-1 = [ libayatana-appindicator ];
  libdbusmenu-gtk3-4 = [ libdbusmenu-gtk3 ];
  "libwebkit2gtk-4.1-0" = [ webkitgtk_4_1 ];
  "libsoup-3.0-0" = [ libsoup_3 ];
  libxml2 = [ libxml2 ];
  libfontconfig1 = [ fontconfig ];
  libfreetype6 = [ freetype ];
  libharfbuzz0b = [ harfbuzz ];
  libpng16-16 = [ libpng ];
  libpng16-16t64 = [ libpng ];
  libjpeg8 = [ libjpeg ];
  libjpeg62-turbo = [ libjpeg ];
  libtiff6 = [ libtiff ];
  libwebp7 = [ libwebp ];
  libexpat1 = [ expat ];
  libdbus-1-3 = [ dbus ];
  libcups2 = [ cups ];
  libcups2t64 = [ cups ];

  # Graphics and sound
  libgbm1 = [ libgbm ];
  libdrm2 = [ libdrm ];
  libgl1 = [ libGL ];
  libegl1 = [ libGL ];
  libgles2 = [ libGL ];
  libglu1-mesa = [ libGLU ];
  libvulkan1 = [ vulkan-loader ];
  libva2 = [ libva ];
  libwayland-client0 = [ wayland ];
  libwayland-egl1 = [ wayland ];
  libasound2 = [ alsa-lib ];
  libasound2t64 = [ alsa-lib ];
  libpulse0 = [ libpulseaudio ];
  libpipewire-0-3-0 = [ pipewire ];
  "libpipewire-0.3-0" = [ pipewire ];
  "libpipewire-0.3-0t64" = [ pipewire ];

  # X11
  libx11-6 = [ libx11 ];
  libx11-xcb1 = [ libx11 ];
  libxcb1 = [ libxcb ];
  libxcomposite1 = [ libxcomposite ];
  libxdamage1 = [ libxdamage ];
  libxext6 = [ libxext ];
  libxfixes3 = [ libxfixes ];
  libxrandr2 = [ libxrandr ];
  libxrender1 = [ libxrender ];
  libxtst6 = [ libxtst ];
  libxi6 = [ libxi ];
  libxcursor1 = [ libxcursor ];
  libxss1 = [ libxscrnsaver ];
  libxshmfence1 = [ libxshmfence ];
  libxkbcommon0 = [ libxkbcommon ];
  libxkbfile1 = [ libxkbfile ];
  libxinerama1 = [ libxinerama ];
  libsm6 = [ libsm ];
  libice6 = [ libice ];
  libxt6 = [ libxt ];
  libxxf86vm1 = [ libxxf86vm ];

  # NSS (Chromium and Electron)
  libnss3 = [ nss ];
  libnspr4 = [ nspr ];

  # GStreamer: the libraries an app links against, and the plugin sets,
  # which every Gimbal OS has system-wide (desktop/video.nix).
  "libgstreamer1.0-0" = [ gst_all_1.gstreamer ];
  "libgstreamer-plugins-base1.0-0" = [ gst_all_1.gst-plugins-base ];
  "libgstreamer-gl1.0-0" = [ gst_all_1.gst-plugins-base ];
  "libgstreamer-plugins-bad1.0-0" = [ gst_all_1.gst-plugins-bad ];
  "gstreamer1.0-plugins-base" = [ ];
  "gstreamer1.0-plugins-good" = [ ];
  "gstreamer1.0-plugins-bad" = [ ];
  "gstreamer1.0-plugins-ugly" = [ ];
  "gstreamer1.0-libav" = [ ];
  "gstreamer1.0-vaapi" = [ ];
  "gstreamer1.0-pipewire" = [ ];

  # Tools some apps call at run time; deb-app.nix puts these on PATH.
  xdg-utils = [ xdg-utils ];
}
