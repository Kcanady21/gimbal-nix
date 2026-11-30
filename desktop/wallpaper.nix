# Placeholder wallpaper: a solid #643B9F image generated at build time.
#
# The previous wallpaper was third-party artwork without a redistribution
# licence, so it cannot ship in this repository. This placeholder stays until
# Kyle picks a licensed wallpaper; replace it in one place and both the Limine
# menu (base.nix) and the Noctalia desktop (desktop/noctalia.nix) follow.
{ pkgs }:
pkgs.runCommand "gimbal-wallpaper.png" {
  nativeBuildInputs = [ pkgs.imagemagick ];
} ''
  magick -size 3840x2160 xc:'#643B9F' "$out"
''
