# .deb packages that nixpkgs also has (gimbal-manager-prompts/SCOPE-APPS.md,
# A10): the vendor's .deb `Package:` name -> the nixpkgs attribute and the
# app's name. When Gimbal Manager opens one of these .debs it offers the
# NixOS version too. apps.nix turns this list into the index Gimbal Manager
# reads (with versions from Gimbal's own nixpkgs), and only these
# attributes can be installed that way.
#
# `pname` is given where the package's name differs from the attribute; it
# is what allows exactly the chosen unfree packages (allowUnfreePredicate).
# `unfree` lists other unfree packages the app pulls in; `<name>-unwrapped`
# is always allowed with it (apps.nix).
#
# Kept to apps that run as a plain package. Apps that also need system
# setup through their NixOS module (Steam, TeamViewer, VirtualBox, VMware,
# Sunshine, Proton VPN) are left out until Gimbal Manager can turn those on.
# Checked against nixpkgs 8ce6465 (gimbal-nix's pin) on 2026-12-03.
{
  # Browsers
  google-chrome-stable = { attr = "google-chrome"; name = "Google Chrome"; };
  microsoft-edge-stable = { attr = "microsoft-edge"; name = "Microsoft Edge"; };
  brave-browser = { attr = "brave"; name = "Brave"; };
  brave-origin = { attr = "brave-origin"; name = "Brave Origin"; };
  vivaldi-stable = { attr = "vivaldi"; name = "Vivaldi"; };

  # Chat and calls
  slack-desktop = { attr = "slack"; name = "Slack"; };
  discord = { attr = "discord"; name = "Discord"; };
  zoom = { attr = "zoom-us"; name = "Zoom"; pname = "zoom"; };
  signal-desktop = { attr = "signal-desktop"; name = "Signal"; };
  element-desktop = { attr = "element-desktop"; name = "Element"; };
  wire-desktop = { attr = "wire-desktop"; name = "Wire"; };
  teams-for-linux = { attr = "teams-for-linux"; name = "Teams for Linux"; };
  webex = { attr = "webex"; name = "Webex"; };
  session-desktop = { attr = "session-desktop"; name = "Session"; };
  ferdium = { attr = "ferdium"; name = "Ferdium"; };
  franz = { attr = "franz"; name = "Franz"; };
  rambox = { attr = "rambox"; name = "Rambox"; };
  caprine = { attr = "caprine"; name = "Caprine"; };

  # Code and tools
  code = { attr = "vscode"; name = "Visual Studio Code"; };
  cursor = { attr = "code-cursor"; name = "Cursor"; pname = "cursor"; };
  # nixpkgs renamed Windsurf to devin-desktop; the .deb is still `windsurf`.
  windsurf = { attr = "devin-desktop"; name = "Windsurf"; };
  sublime-text = { attr = "sublime4"; name = "Sublime Text"; pname = "sublimetext4"; };
  sublime-merge = { attr = "sublime-merge"; name = "Sublime Merge"; };
  github-desktop = { attr = "github-desktop"; name = "GitHub Desktop"; };
  gitkraken = { attr = "gitkraken"; name = "GitKraken"; };
  warp-terminal = { attr = "warp-terminal"; name = "Warp"; };
  insomnia = { attr = "insomnia"; name = "Insomnia"; };
  bruno = { attr = "bruno"; name = "Bruno"; };
  beekeeper-studio = { attr = "beekeeper-studio"; name = "Beekeeper Studio"; };
  dbeaver-ce = { attr = "dbeaver-bin"; name = "DBeaver"; };
  mongodb-compass = { attr = "mongodb-compass"; name = "MongoDB Compass"; };
  lens = { attr = "lens"; name = "Lens"; pname = "lens-desktop"; };
  rpi-imager = { attr = "rpi-imager"; name = "Raspberry Pi Imager"; };
  moonlight-qt = { attr = "moonlight-qt"; name = "Moonlight"; };

  # Notes, office and media
  obsidian = { attr = "obsidian"; name = "Obsidian"; };
  typora = { attr = "typora"; name = "Typora"; };
  trilium = { attr = "trilium-desktop"; name = "Trilium Notes"; };
  drawio = { attr = "drawio"; name = "draw.io"; };
  figma-linux = { attr = "figma-linux"; name = "Figma (unofficial)"; };
  onlyoffice-desktopeditors = { attr = "onlyoffice-desktopeditors"; name = "ONLYOFFICE"; };
  mailspring = { attr = "mailspring"; name = "Mailspring"; };
  spotify-client = { attr = "spotify"; name = "Spotify"; };
  youtube-music-desktop-app = { attr = "ytmdesktop"; name = "YouTube Music Desktop"; };
  heroic = { attr = "heroic"; name = "Heroic Games Launcher"; };

  # Files, passwords and remote access
  # Dropbox's sign-in window is Firefox's (unfree build).
  dropbox = { attr = "dropbox"; name = "Dropbox"; unfree = [ "firefox-bin" ]; };
  "1password" = { attr = "_1password-gui"; name = "1Password"; pname = "1password"; };
  bitwarden = { attr = "bitwarden-desktop"; name = "Bitwarden"; };
  enpass = { attr = "enpass"; name = "Enpass"; };
  proton-pass = { attr = "proton-pass"; name = "Proton Pass"; };
  proton-mail = { attr = "protonmail-desktop"; name = "Proton Mail"; };
  exodus = { attr = "exodus"; name = "Exodus"; unfree = [ "exodus-linux-x64" ]; };
  anydesk = { attr = "anydesk"; name = "AnyDesk"; };
}
