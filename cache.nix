# The Gimbal package cache (Kyle, 2026-12-02): signed prebuilt copies of the
# Gimbal apps, which cache.nixos.org doesn't have because they aren't in
# nixpkgs. Without it every install and update compiles Gimbal Files, Text,
# Gimage and Session (and Mango, and Xwayland) from source. cache/build-cache.sh fills it; it is
# published from Kcanady21/gimbal-cache through GitHub Pages.
#
# NixOS adds cache.nixos.org itself (nix.settings.substituters = mkAfter
# [ "https://cache.nixos.org/" ] in nixos/modules/config/nix.nix), so this
# list adds to it. cache.nixos.org (priority 40) is asked first; this cache
# says priority 41 in its nix-cache-info.
{
  nix.settings = {
    substituters = [ "https://kcanady21.github.io/gimbal-cache" ];
    # gimbal-cache-2 since Dec 10, 2026: gimbal-cache-1's secret half was
    # lost with the old Ubuntu install, so nothing could be signed with it.
    # The secret half lives in ~/.local/share/gimbal-cache/ on Kyle's desktop.
    trusted-public-keys = [ "gimbal-cache-2:tq6X24WIMabShSYOVR7Bj9f+w2kDiVwRuMbEssrH0lk=" ];
  };
}
