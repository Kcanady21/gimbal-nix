# Gimbal's fonts (gimbal-manager-prompts/M20-appearance.md, AP4). GSettings'
# defaults ask for Adwaita Sans and Adwaita Mono (font-name 'Adwaita Sans 11',
# document 12, monospace 'Adwaita Mono 11'), but nothing installed them, so
# every GTK app fell back to whatever fontconfig matched: DejaVu Sans on the
# laptop, Noto Sans CJK KR in the build VM (m20-logs). Install them, and put
# them first in fontconfig's defaults so apps that ask fontconfig (Zen,
# Electron, Qt) look the same. Settings → Appearance changes the GSettings
# fonts per person; serif stays DejaVu Serif.
#
# GTK apps draw letters as they are, without fitting them to the pixels
# ("hinting"; Kyle, Dec 25, 2026). GTK 4 makes room for a letter by its size
# without hinting and then draws it hinted, which is up to a pixel taller: the
# top row was cut off, so T, E and F had no bar and 0 was open at the top, in
# both fonts and at almost every size (gitlab.gnome.org/GNOME/gtk, issues 8535
# and 8340; not fixed in 4.24.2). checks/default-terminal.nix looks at that. Zen
# and Electron apps don't change. A person's own choice wins, as for the cursor.
{ pkgs, ... }:
{
  programs.dconf.profiles.user.databases = [
    {
      settings."org/gnome/desktop/interface" = {
        # GTK 4 only looks at font-hinting when this says "manual".
        font-rendering = "manual";
        font-hinting = "none";
      };
    }
  ];
  # With "manual", GTK 4 also rounds the width of each letter to whole pixels:
  # text got wider, with uneven gaps. Only this file can turn that off.
  environment.etc."xdg/gtk-4.0/settings.ini".text = ''
    [Settings]
    gtk-hint-font-metrics=false
  '';

  fonts.packages = [ pkgs.adwaita-fonts ];
  fonts.fontconfig.defaultFonts = {
    sansSerif = [ "Adwaita Sans" "DejaVu Sans" ];
    monospace = [ "Adwaita Mono" "DejaVu Sans Mono" ];
  };
}
