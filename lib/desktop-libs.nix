# The broad desktop library set imported apps are built against
# (gimbal-manager-prompts/P5a-appimages.md, B4): lib/deb-app.nix patches a
# .deb's programs against it, and lib/appimage-app.nix adds it to an
# AppImage's FHS environment. The list is packages/claude-desktop.nix's plus
# common extras.
pkgs:
let
  inherit (pkgs) stdenv;
in
{
  libs = with pkgs; [
    stdenv.cc.cc.lib alsa-lib at-spi2-core cairo cups dbus expat glib gtk3
    gdk-pixbuf pango fontconfig freetype libdrm libgbm libGL libglvnd
    libnotify libsecret libuuid libx11 libxcb libxcomposite libxdamage
    libxext libxfixes libxkbcommon libxrandr libxrender libxtst libxi
    libxcursor libxscrnsaver libxshmfence libxkbfile nspr nss pipewire
    libpulseaudio systemdLibs zlib vulkan-loader wayland libva libseccomp
    libcap_ng libcap libappindicator-gtk3 libayatana-appindicator
  ];

  # Loaded with dlopen at run time, so autoPatchelf can't see them.
  runtimeLibs = with pkgs; [
    libGL libglvnd libnotify libsecret pipewire libpulseaudio systemdLibs
    vulkan-loader wayland libva libappindicator-gtk3 libayatana-appindicator
  ];
}
