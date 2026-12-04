# Minimize, maximize and close on every window that draws its own title bar
# (Kyle, 2026-12-04). GTK 3/4 and libadwaita apps (Gimbal Files, Gimbal
# Manager, Gimbal Text), Zen and Electron apps take their buttons from
# GSettings' org.gnome.desktop.wm.preferences button-layout, read directly
# or through the GTK portal. Its built-in default is "appmenu:close", so
# until now those apps showed only Close (seen on the laptop). Mango's own
# title bar already has all three (group_bar_buttons_enable, on by default).
#
# A dconf default like the cursor's (desktop/cursor.nix): a user's own
# choice, in Gimbal Files' settings or with gsettings, still wins.
{ ... }:
{
  programs.dconf.profiles.user.databases = [
    {
      settings."org/gnome/desktop/wm/preferences" = {
        button-layout = "appmenu:minimize,maximize,close";
      };
    }
  ];
}
