# AppImages that nixpkgs also has (gimbal-manager-prompts/P5a-appimages.md,
# B7): the AppImage's desktop id, or its app name lowercased -> the nixpkgs
# attribute and the app's name. When Gimbal Manager opens one of these
# AppImages it offers the NixOS version first, as for .debs (A10). apps.nix
# adds versions from Gimbal's own nixpkgs and leaves out anything missing.
#
# Checked against nixpkgs 8ce6465 (gimbal-nix's pin) on 2026-12-04.
# Keys are names, not desktop ids, where a vendor's AppImage desktop file
# name isn't certain (Gimbal Manager tries the id, then the lowercased name).
{
  obsidian = { attr = "obsidian"; name = "Obsidian"; };
  localsend = { attr = "localsend"; name = "LocalSend"; };
  kdenlive = { attr = "kdePackages.kdenlive"; name = "Kdenlive"; pname = "kdenlive"; };
  "org.kde.kdenlive" = { attr = "kdePackages.kdenlive"; name = "Kdenlive"; pname = "kdenlive"; };
  krita = { attr = "krita"; name = "Krita"; };
  "org.kde.krita" = { attr = "krita"; name = "Krita"; };
  freecad = { attr = "freecad"; name = "FreeCAD"; };
  "ultimaker cura" = { attr = "cura-appimage"; name = "UltiMaker Cura"; pname = "cura-appimage"; };
  bitwarden = { attr = "bitwarden-desktop"; name = "Bitwarden"; pname = "bitwarden-desktop"; };
  joplin = { attr = "joplin-desktop"; name = "Joplin"; pname = "joplin-desktop"; };
  logseq = { attr = "logseq"; name = "Logseq"; pname = "logseq-og"; };
  inkscape = { attr = "inkscape"; name = "Inkscape"; };
  audacity = { attr = "audacity"; name = "Audacity"; };
  shotcut = { attr = "shotcut"; name = "Shotcut"; };
  "standard notes" = { attr = "standardnotes"; name = "Standard Notes"; pname = "standardnotes"; };
  "ente auth" = { attr = "ente-auth"; name = "Ente Auth"; };
  "beeper" = { attr = "beeper"; name = "Beeper"; };
}
