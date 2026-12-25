# Video for apps that use the system's media stack (Kyle, 2026-12-04, after
# the laptop's video report). Gimbal's own players don't need this: Celluloid
# (mpv) and Zen (packages/zen.nix) carry their own FFmpeg, and nixpkgs apps
# wrap their own GStreamer plugins. It's for everything else: .deb apps
# (lib/deb-app.nix, both modes), AppImages and other unwrapped programs.
#
# - GStreamer: the base, good, bad, ugly and libav plugin sets system-wide,
#   so H.264/H.265/AAC (libav), VP8/VP9/AV1 and the `va` plugin (hardware
#   decode and encode through VA-API, AV1 too where the GPU has it: AMD
#   RDNA3 such as the laptop's Radeon 760M, Intel Arc and newer) are there.
#   Encoders include svtav1enc and av1enc (bad) and x264enc (ugly).
#   NixOS doesn't point GStreamer at the system profile by itself, so
#   GST_PLUGIN_SYSTEM_PATH_1_0 is set for every profile. Wrapped nixpkgs
#   apps put their own plugins first.
# - VA-API on Intel: Mesa covers AMD (radeonsi), but Intel's driver is its own
#   package. Framework's Intel profiles already add it; other Intel PCs had
#   no hardware video. iHD (intel-media-driver) for Broadwell and newer, i965
#   (intel-vaapi-driver) for older chips. Both from Mesa's copy of
#   nixos-unstable (flake.nix, `rollingFor.mesa`), so new Intel GPUs are known
#   and the weekly update moves or holds back all the drivers together.
{ rollingPkgs }:
{ pkgs, ... }:
{
  environment.systemPackages = with pkgs.gst_all_1; [
    gstreamer # gst-launch-1.0 and gst-inspect-1.0 (its bin output)
    gstreamer.out # the core elements (filesrc, typefind, queue...)
    gst-plugins-base
    gst-plugins-good
    gst-plugins-bad
    gst-plugins-ugly
    gst-libav
  ];
  environment.profileRelativeSessionVariables.GST_PLUGIN_SYSTEM_PATH_1_0 = [ "/lib/gstreamer-1.0" ];

  hardware.graphics.extraPackages = [
    rollingPkgs.intel-media-driver
    rollingPkgs.intel-vaapi-driver
  ];
}
