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
    trusted-public-keys = [ "gimbal-cache-1:Cv6bhaw0wigQQqO3dXMwYGQBtMh85MQkjiawevjOkmU=" ];
  };
}
