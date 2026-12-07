# Gimbal's fonts (gimbal-manager-prompts/M20-appearance.md, AP4). GSettings'
# defaults ask for Adwaita Sans and Adwaita Mono (font-name 'Adwaita Sans 11',
# document 12, monospace 'Adwaita Mono 11'), but nothing installed them, so
# every GTK app fell back to whatever fontconfig matched: DejaVu Sans on the
# laptop, Noto Sans CJK KR in the build VM (m20-logs). Install them, and put
# them first in fontconfig's defaults so apps that ask fontconfig (Zen,
# Electron, Qt) look the same. Settings → Appearance changes the GSettings
# fonts per person; serif stays DejaVu Serif.
{ pkgs, ... }:
{
  fonts.packages = [ pkgs.adwaita-fonts ];
  fonts.fontconfig.defaultFonts = {
    sansSerif = [ "Adwaita Sans" "DejaVu Sans" ];
    monospace = [ "Adwaita Mono" "DejaVu Sans Mono" ];
  };
}
