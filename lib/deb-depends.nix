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
  gstCore = [ gst_all_1.gstreamer gst_all_1.gst-plugins-base ];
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
  libgcc1 = [ stdenv.cc.cc.lib ];
  libatomic1 = [ stdenv.cc.cc.lib ];
  libstdcxx6 = [ stdenv.cc.cc.lib ];
  "libstdc++6" = [ stdenv.cc.cc.lib ];
  zlib1g = [ zlib ];
  libuuid1 = [ libuuid ];
  libffi8 = [ libffi ];
  # The library version the Debian name promises (libicuuc.so.72, .74);
  # plain `icu` is 78. Found by the install-script test set (P6c4).
  libicu72 = [ icu72 ];
  libicu74 = [ icu74 ];
  liblzma5 = [ xz ];
  libzstd1 = [ zstd ];
  libbz2-1 = [ bzip2 ];
  "libbz2-1.0" = [ bzip2 ];
  libbrotli1 = [ brotli ];
  libsqlite3-0 = [ sqlite ];
  libssl3 = [ openssl ];
  # Posit's RStudio .deb names the -dev packages it needs at run time.
  libssl-dev = [ openssl ];
  libclang-dev = [ llvmPackages.libclang.lib ];
  libacl1 = [ acl ];
  libssl3t64 = [ openssl ];
  # libcurl3 is the old name of the package with libcurl.so.4 (Sublime
  # Text and the Minecraft launcher still ask for `libcurl3 | libcurl4`).
  libcurl3 = [ curl ];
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
  "libpango1.0-0" = [ pango ];
  "libpangocairo-1.0-0" = [ pango ];
  libcairo2 = [ cairo ];
  "libgdk-pixbuf-2.0-0" = [ gdk-pixbuf ];
  libgdk-pixbuf2-0-0 = [ gdk-pixbuf ];
  "libgdk-pixbuf2.0-0" = [ gdk-pixbuf ];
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
  # Debian's libxml2 is libxml2.so.2; nixpkgs' libxml2 2.15 is .so.16 (P6c4).
  libxml2 = [ libxml2_13 ];
  "libxslt1.1" = [ libxslt ];
  libpcre2-8-0 = [ pcre2 ];
  libpcre2-16-0 = [ pcre2 ];
  libpolkit-agent-1-0 = [ polkit ];
  libpolkit-gobject-1-0 = [ polkit ];
  libfontconfig1 = [ fontconfig ];
  libfreetype6 = [ freetype ];
  libharfbuzz0b = [ harfbuzz ];
  libpng16-16 = [ libpng ];
  libpng16-16t64 = [ libpng ];
  # libjpeg.so.8; plain libjpeg(-turbo) is libjpeg.so.62 (P6c4).
  libjpeg8 = [ libjpeg8 ];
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
  libopengl0 = [ libglvnd ];
  libglx0 = [ libglvnd ];
  # The Mesa driver itself comes from the system (/run/opengl-driver).
  libglx-mesa0 = [ ];
  libegl1 = [ libGL ];
  libgles2 = [ libGL ];
  libglu1-mesa = [ libGLU ];
  libvulkan1 = [ vulkan-loader ];
  libva2 = [ libva ];
  libva-drm2 = [ libva ];
  libva-x11-2 = [ libva ];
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
  # The XCB extension libraries Qt's xcb platform plugin links (Zoom,
  # TeamViewer, Webex, ONLYOFFICE): nixpkgs keeps the core protocol ones in
  # libxcb and the xcb-util ones in their own packages.
  libxcb-cursor0 = [ libxcb-cursor ];
  libxcb-image0 = [ libxcb-image ];
  libxcb-keysyms1 = [ libxcb-keysyms ];
  libxcb-icccm4 = [ libxcb-wm ];
  libxcb-ewmh2 = [ libxcb-wm ];
  libxcb-render-util0 = [ libxcb-render-util ];
  libxcb-util1 = [ libxcb-util ];
  libxkbcommon-x11-0 = [ libxkbcommon ];
  libxcb-dri2-0 = [ libxcb ];
  libxcb-dri3-0 = [ libxcb ];
  libxcb-glx0 = [ libxcb ];
  libxcb-present0 = [ libxcb ];
  libxcb-randr0 = [ libxcb ];
  libxcb-render0 = [ libxcb ];
  libxcb-shape0 = [ libxcb ];
  libxcb-shm0 = [ libxcb ];
  libxcb-sync1 = [ libxcb ];
  libxcb-xfixes0 = [ libxcb ];
  libxcb-xinerama0 = [ libxcb ];
  libxcb-xinput0 = [ libxcb ];
  libxcb-xkb1 = [ libxcb ];
  libxcb-xtest0 = [ libxcb ];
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

  # GStreamer: the libraries an app links against. The plugin sets are on
  # every Gimbal OS system-wide (desktop/video.nix), but an app asking for
  # them uses GStreamer itself, often without naming its libraries
  # (ONLYOFFICE's Qt media plugins link libgstreamer, libgstvideo, libgstapp
  # and libgstpbutils and its Depends: only lists gstreamer1.0-libav and
  # -plugins-ugly), so those names bring the core libraries.
  "libgstreamer1.0-0" = [ gst_all_1.gstreamer ];
  "libgstreamer-plugins-base1.0-0" = [ gst_all_1.gst-plugins-base ];
  "libgstreamer-gl1.0-0" = [ gst_all_1.gst-plugins-base ];
  "libgstreamer-plugins-bad1.0-0" = [ gst_all_1.gst-plugins-bad ];
  "gstreamer1.0-plugins-base" = gstCore;
  "gstreamer1.0-plugins-good" = gstCore;
  "gstreamer1.0-plugins-bad" = gstCore;
  "gstreamer1.0-plugins-ugly" = gstCore;
  "gstreamer1.0-libav" = gstCore;
  "gstreamer1.0-vaapi" = gstCore;
  "gstreamer1.0-pipewire" = gstCore;

  # Tools some apps call at run time; deb-app.nix puts these on PATH.
  xdg-utils = [ xdg-utils ];

  # The development packages CRAN's R packages ask for (HANDOFF-16): the
  # names in Posit's system-requirements database (the one pak uses) for
  # Ubuntu, Dec 10, 2026. Gimbal's R adds these to a person's R profile
  # when a package needs them (headers, libraries, pkg-config files).
  # Not here: nvidia-cuda-dev (unfree), libgtk2.0-dev and libgtkmm-2.4-dev
  # (GTK 2 is broken in nixpkgs), libqgis-dev.
  coinor-libclp-dev = [ clp ];
  coinor-libsymphony-dev = [ symphony ];
  libabsl-dev = [ abseil-cpp ];
  libapparmor-dev = [ libapparmor ];
  libarchive-dev = [ libarchive ];
  "libatk1.0-dev" = [ atk ];
  libavfilter-dev = [ ffmpeg ];
  libavif-dev = [ libavif ];
  libblosc-dev = [ c-blosc ];
  libboost-all-dev = [ boost ];
  libbsd-dev = [ libbsd ];
  libbz2-dev = [ bzip2 ];
  libcairo2-dev = [ cairo ];
  libcln-dev = [ cln ];
  libcurl4-openssl-dev = [ curl ];
  libdb-dev = [ db ];
  libeigen3-dev = [ eigen ];
  libfftw3-dev = [ fftw ];
  libflint-dev = [ flint ];
  libfluidsynth-dev = [ fluidsynth ];
  libfontconfig1-dev = [ fontconfig ];
  libfreetype6-dev = [ freetype ];
  libfribidi-dev = [ fribidi ];
  libgdal-dev = [ gdal ];
  libgeos-dev = [ geos ];
  libginac-dev = [ ginac ];
  libgit2-dev = [ libgit2 ];
  libgl1-mesa-dev = [ libGL ];
  "libglib2.0-dev" = [ glib ];
  libglpk-dev = [ glpk ];
  libglu1-mesa-dev = [ libGLU ];
  libgmp3-dev = [ gmp ];
  libgpgme11-dev = [ gpgme ];
  "libgrpc++-dev" = [ grpc ];
  libgsl0-dev = [ gsl ];
  libharfbuzz-dev = [ harfbuzz ];
  libhdf5-dev = [ hdf5 ];
  libhiredis-dev = [ hiredis ];
  libicu-dev = [ icu ];
  libjpeg-dev = [ libjpeg ];
  libjq-dev = [ jq ];
  libleptonica-dev = [ leptonica ];
  liblzma-dev = [ xz ];
  libmagic-dev = [ file ];
  "libmagick++-dev" = [ imagemagick ];
  libmecab-dev = [ mecab ];
  libmpfr-dev = [ mpfr ];
  libmysqlclient-dev = [ libmysqlclient ];
  libncurses-dev = [ ncurses ];
  libnetcdf-dev = [ netcdf ];
  libnode-dev = [ nodejs ];
  libopenbabel-dev = [ openbabel ];
  libopencv-dev = [ opencv ];
  libopenmpi-dev = [ mpi ];
  libopenmpt-dev = [ libopenmpt ];
  "libpango1.0-dev" = [ pango ];
  libpng-dev = [ libpng ];
  libpoppler-cpp-dev = [ poppler ];
  libpoppler-glib-dev = [ poppler ];
  libpq-dev = [ libpq ];
  libproj-dev = [ proj ];
  libprotobuf-dev = [ protobuf ];
  libprotoc-dev = [ protobuf ];
  libquantlib0-dev = [ quantlib ];
  librdf0-dev = [ redland ];
  librsvg2-dev = [ librsvg ];
  libsasl2-dev = [ cyrus_sasl ];
  libsdl2-dev = [ SDL2 ];
  libsecret-1-dev = [ libsecret ];
  libsndfile1-dev = [ libsndfile ];
  libsodium-dev = [ libsodium ];
  libsqlite3-dev = [ sqlite ];
  libssh-dev = [ libssh ];
  libssh2-1-dev = [ libssh2 ];
  libsuitesparse-dev = [ suitesparse ];
  libtesseract-dev = [ tesseract ];
  libtiff-dev = [ libtiff ];
  libudunits2-dev = [ udunits ];
  libuv1-dev = [ libuv ];
  libwebp-dev = [ libwebp ];
  libx11-dev = [ libx11 ];
  libxft-dev = [ libxft ];
  libxml2-dev = [ libxml2 ];
  libxslt-dev = [ libxslt ];
  libz3-dev = [ z3 ];
  libzmq3-dev = [ zeromq ];
  libzstd-dev = [ zstd ];
  ocl-icd-opencl-dev = [ ocl-icd opencl-headers ];
  portaudio19-dev = [ portaudio ];
  tk-dev = [ tk ];
  unixodbc-dev = [ unixODBC ];
  zlib1g-dev = [ zlib ];
}
