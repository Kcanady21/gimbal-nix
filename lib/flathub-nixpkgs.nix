# Flathub apps that nixpkgs also has (gimbal-manager-prompts/
# P5b-flatpaks-and-search.md, F12): the Flatpak app id (the id in its
# app/ID/ARCH/BRANCH ref) -> the nixpkgs attribute and the app's name. Gimbal
# Manager's search shows each of these once, with both kinds, NixOS first
# (D13). Apps not listed here are matched only when their homepage and name
# both agree (F12's automatic rule, in Gimbal Manager).
#
# One list for every app, including ones lib/deb-nixpkgs.nix and
# lib/appimage-nixpkgs.nix also name: the Flathub id is the key here.
# `pname` is given where it differs from the attribute (allowUnfreePredicate
# sees it); `unfree` lists other unfree packages the app pulls in. Checked
# against nixpkgs 8ce6465 and Flathub's catalog on
# 2026-12-04; apps that need system setup through a NixOS module (Steam,
# Proton VPN, …) are left out, as in deb-nixpkgs.nix.
{
  # Media and creative
  "org.videolan.VLC" = { attr = "vlc"; name = "VLC"; };
  "io.mpv.Mpv" = { attr = "mpv"; name = "mpv"; pname = "mpv-with-scripts"; };
  "org.gimp.GIMP" = { attr = "gimp"; name = "GIMP"; };
  "org.inkscape.Inkscape" = { attr = "inkscape"; name = "Inkscape"; };
  "org.kde.krita" = { attr = "krita"; name = "Krita"; };
  "org.kde.kdenlive" = { attr = "kdePackages.kdenlive"; name = "Kdenlive"; pname = "kdenlive"; };
  "com.obsproject.Studio" = { attr = "obs-studio"; name = "OBS Studio"; };
  "org.blender.Blender" = { attr = "blender"; name = "Blender"; };
  "org.audacityteam.Audacity" = { attr = "audacity"; name = "Audacity"; };
  "fr.handbrake.ghb" = { attr = "handbrake"; name = "HandBrake"; };
  "org.shotcut.Shotcut" = { attr = "shotcut"; name = "Shotcut"; };
  "org.darktable.Darktable" = { attr = "darktable"; name = "darktable"; };
  "org.musescore.MuseScore" = { attr = "musescore"; name = "MuseScore"; };
  "com.spotify.Client" = { attr = "spotify"; name = "Spotify"; };

  # Office, notes, study
  "org.libreoffice.LibreOffice" = { attr = "libreoffice"; name = "LibreOffice"; };
  "org.onlyoffice.desktopeditors" = { attr = "onlyoffice-desktopeditors"; name = "ONLYOFFICE"; };
  "org.mozilla.thunderbird" = { attr = "thunderbird"; name = "Thunderbird"; };
  "md.obsidian.Obsidian" = { attr = "obsidian"; name = "Obsidian"; };
  "net.cozic.joplin_desktop" = { attr = "joplin-desktop"; name = "Joplin"; };
  "com.calibre_ebook.calibre" = { attr = "calibre"; name = "calibre"; };
  # Not Zotero: nixpkgs 8ce6465's bundles a Firefox ESR marked insecure, so
  # it can't be installed (Kyle's desktop, Dec 9); Flathub's is the one.
  "net.ankiweb.Anki" = { attr = "anki"; name = "Anki"; };
  "com.github.xournalpp.xournalpp" = { attr = "xournalpp"; name = "Xournal++"; };
  "org.kde.okular" = { attr = "kdePackages.okular"; name = "Okular"; pname = "okular"; };
  "org.freecad.FreeCAD" = { attr = "freecad"; name = "FreeCAD"; };
  "org.kicad.KiCad" = { attr = "kicad"; name = "KiCad"; };

  # Chat and calls
  "org.telegram.desktop" = { attr = "telegram-desktop"; name = "Telegram"; };
  "im.riot.Riot" = { attr = "element-desktop"; name = "Element"; };
  "org.signal.Signal" = { attr = "signal-desktop"; name = "Signal"; };
  "com.discordapp.Discord" = { attr = "discord"; name = "Discord"; };
  "us.zoom.Zoom" = { attr = "zoom-us"; name = "Zoom"; pname = "zoom"; };
  "com.slack.Slack" = { attr = "slack"; name = "Slack"; };
  "com.mattermost.Desktop" = { attr = "mattermost-desktop"; name = "Mattermost"; };
  "com.github.IsmaelMartinez.teams_for_linux" = { attr = "teams-for-linux"; name = "Teams for Linux"; };

  # Browsers
  "org.mozilla.firefox" = { attr = "firefox"; name = "Firefox"; };
  "com.google.Chrome" = { attr = "google-chrome"; name = "Google Chrome"; };
  "com.brave.Browser" = { attr = "brave"; name = "Brave"; };
  "com.vivaldi.Vivaldi" = { attr = "vivaldi"; name = "Vivaldi"; };
  "com.microsoft.Edge" = { attr = "microsoft-edge"; name = "Microsoft Edge"; };
  "org.chromium.Chromium" = { attr = "chromium"; name = "Chromium"; };
  "io.github.ungoogled_software.ungoogled_chromium" = { attr = "ungoogled-chromium"; name = "Ungoogled Chromium"; };
  "net.mullvad.MullvadBrowser" = { attr = "mullvad-browser"; name = "Mullvad Browser"; };

  # Games
  "com.moonlight_stream.Moonlight" = { attr = "moonlight-qt"; name = "Moonlight"; };
  "com.heroicgameslauncher.hgl" = { attr = "heroic"; name = "Heroic Games Launcher"; };
  # Lutris brings Steam's runtime (unfree).
  "net.lutris.Lutris" = { attr = "lutris"; name = "Lutris"; unfree = [ "steam" ]; };
  "org.prismlauncher.PrismLauncher" = { attr = "prismlauncher"; name = "Prism Launcher"; };
  "com.usebottles.bottles" = { attr = "bottles"; name = "Bottles"; };

  # Tools
  "com.visualstudio.code" = { attr = "vscode"; name = "Visual Studio Code"; };
  "com.sublimehq.SublimeText" = { attr = "sublime4"; name = "Sublime Text"; pname = "sublimetext4"; };
  "dev.zed.Zed" = { attr = "zed-editor"; name = "Zed"; };
  "com.bitwarden.desktop" = { attr = "bitwarden-desktop"; name = "Bitwarden"; };
  "org.keepassxc.KeePassXC" = { attr = "keepassxc"; name = "KeePassXC"; };
  "org.qbittorrent.qBittorrent" = { attr = "qbittorrent"; name = "qBittorrent"; };
  "org.localsend.localsend_app" = { attr = "localsend"; name = "LocalSend"; };
  "com.rustdesk.RustDesk" = { attr = "rustdesk"; name = "RustDesk"; unfree = [ "libsciter" ]; };
}
