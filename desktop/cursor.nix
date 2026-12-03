# The default cursor is Bibata Modern Ice (Kyle, 2026-12-02), on installed
# systems and the live USB. Each place that picks a cursor is told:
# - Mango (cursor_theme in desktop/mango/config.conf, the same name);
# - Wayland and X11 apps through XCURSOR_THEME and XCURSOR_SIZE;
# - GTK apps through GSettings' org.gnome.desktop.interface (dconf defaults,
#   so a user's own choice still wins);
# - the Noctalia greeter (its cursorTheme option).
{ lib, pkgs, ... }:
let
  theme = "Bibata-Modern-Ice";
  size = 24;
in
{
  environment.systemPackages = [ pkgs.bibata-cursors ];
  environment.sessionVariables = {
    XCURSOR_THEME = theme;
    XCURSOR_SIZE = toString size;
  };
  programs.dconf.profiles.user.databases = [
    {
      settings."org/gnome/desktop/interface" = {
        cursor-theme = theme;
        cursor-size = lib.gvariant.mkInt32 size;
      };
    }
  ];
  services.displayManager.noctalia-greeter.cursorTheme = {
    package = pkgs.bibata-cursors;
    name = theme;
  };
}
