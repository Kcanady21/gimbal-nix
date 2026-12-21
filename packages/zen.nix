# Zen, from the Linux tarball Zen publishes with each release (Kyle,
# 2026-12-10: "it offers a tar file. Use it."), set up the way nixpkgs sets
# up Firefox's own binary (firefox-bin): the tarball's programs are patched
# to find their libraries in the Nix store, and nixpkgs' Firefox wrapper
# (wrapFirefox) adds the libraries Zen opens at run time, the desktop entry,
# the icons and the environment (Wayland, MOZ_LEGACY_PROFILES so a new Zen
# keeps using the same profile). It replaces the AppImage, which ran Zen in
# a container of its own and named the AppImage's version in its paths.
#
# Zen can't update itself here (the Nix store is read-only), so its own
# updater is off: a new Zen comes with a Gimbal OS update.
{ lib, stdenv, fetchurl, wrapGAppsHook3, autoPatchelfHook, patchelfUnstable
, alsa-lib, curl, dbus-glib, gtk3, libxtst, libva, pciutils, pipewire
, adwaita-icon-theme, wrapFirefox, makeDesktopItem, ffmpeg_9-headless }:
let
  version = "1.27.1b";

  # Video: Firefox-based browsers decode H.264 and AAC with the system's
  # FFmpeg, loaded at run time by soname (libavcodec.so.NN). nixpkgs'
  # wrapper picks the FFmpeg from the Firefox version number, and Zen's own
  # (1.x) reads to it as an old Firefox, so it would get FFmpeg 8. Zen 1.26b
  # is Firefox 162, which loads libavcodec 53-63, so it gets FFmpeg 9 (63)
  # here instead. libva is for hardware decoding through VA-API.
  ffmpeg = ffmpeg_9-headless;
  avcodec = "libavcodec.so.63";

  unwrapped = stdenv.mkDerivation {
    pname = "zen-unwrapped";
    inherit version;

    src = fetchurl {
      url = "https://github.com/zen-browser/desktop/releases/download/${version}/zen.linux-x86_64.tar.xz";
      hash = "sha256-UZHmEHuL1Hat3MHgmXo19OuQkqEGdhV4wy91ufWKJak=";
    };

    nativeBuildInputs = [ wrapGAppsHook3 autoPatchelfHook patchelfUnstable ];
    buildInputs = [ gtk3 adwaita-icon-theme alsa-lib dbus-glib libxtst ];
    runtimeDependencies = [ curl pciutils libva.out ];
    appendRunpaths = [ "${pipewire}/lib" ];
    # Firefox processes some relocations itself from a fixed offset
    # ("relrhack"), so patchelf must leave the old sections in place.
    patchelfFlags = [ "--no-clobber-old-sections" ];

    installPhase = ''
      runHook preInstall
      # A Zen update that stops loading this FFmpeg fails here, not on video.
      grep -aq '${avcodec}' libxul.so || {
        echo "zen ${version} doesn't load ${avcodec}: pick the FFmpeg it does (packages/zen.nix)" >&2
        exit 1
      }
      mkdir -p "$out/lib/zen-bin-${version}" "$out/bin"
      cp -r * "$out/lib/zen-bin-${version}"
      ln -s "$out/lib/zen-bin-${version}/zen" "$out/bin/zen"
      runHook postInstall
    '';

    passthru = {
      applicationName = "Zen Browser";
      binaryName = "zen";
      libName = "zen-bin-${version}";
      # The FFmpeg is added below, not by the wrapper (see above).
      withFFmpeg = false;
      withGSSAPI = true;
      inherit gtk3;
    };

    meta = {
      description = "Zen Browser, a Firefox-based web browser (Zen's own Linux build)";
      homepage = "https://zen-browser.app";
      license = lib.licenses.mpl20;
      sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
      platforms = [ "x86_64-linux" ];
      mainProgram = "zen";
    };
  };
in
(wrapFirefox unwrapped {
  pname = "zen";
  # The app ID and icon name Mango, Noctalia and the desktop entry use.
  wmClass = "zen";
  icon = "zen";
  extraPolicies.DisableAppUpdate = true;
}).overrideAttrs (old: {
  libs = old.libs + ":" + lib.makeLibraryPath [ ffmpeg ];
  # Zen's own desktop entry (as its AppImage had it), not the wrapper's
  # Firefox one: it claims PDF (Gimbal's default PDF viewer, desktop/
  # files.nix), images, feeds and mailto too, and has Zen's actions.
  desktopItem = makeDesktopItem {
    name = "zen";
    desktopName = "Zen Browser";
    genericName = "Web Browser";
    comment = "A fast, private and secure web browser built to improve your day-to-day experience.";
    exec = "zen --name zen %U";
    icon = "zen";
    startupNotify = true;
    startupWMClass = "zen";
    terminal = false;
    categories = [ "Network" "WebBrowser" ];
    keywords = [ "Internet" "WWW" "Browser" "Web" "Explorer" ];
    mimeTypes = [
      "application/json" "application/pdf" "application/rdf+xml"
      "application/rss+xml" "application/x-xpinstall" "application/xhtml+xml"
      "application/xml" "audio/flac" "audio/ogg" "audio/webm" "image/avif"
      "image/gif" "image/jpeg" "image/png" "image/svg+xml" "image/webp"
      "text/html" "text/xml" "video/ogg" "video/webm"
      "x-scheme-handler/chrome" "x-scheme-handler/http"
      "x-scheme-handler/https" "x-scheme-handler/mailto"
    ];
    actions = {
      new-window = { name = "New Window"; exec = "zen --new-window %U"; };
      new-blank-window = { name = "New Blank Window"; exec = "zen --blank-window %U"; };
      new-private-window = { name = "New Private Window"; exec = "zen --private-window %U"; };
      profilemanager = { name = "Open Profile Manager"; exec = "zen --ProfileManager"; };
    };
  };
  # The ISO carries the tarball (installer/iso.nix).
  passthru = old.passthru // { inherit (unwrapped) src; };
})
