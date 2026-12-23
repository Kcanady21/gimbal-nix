# Where imported .deb apps are checked for updates
# (gimbal-manager-prompts/P5d-deb-updates.md, U2): the vendor's `Package:`
# name -> one source. apps.nix puts this in the index Gimbal Manager reads
# (share/gimbal/nixpkgs-apps.json, `debUpdates`), as data: nothing here is
# fetched at build time.
#
# Kinds:
# - apt = { repo; dist; component; }: the vendor's apt repository. An empty
#   component is a flat repository (REPO/DIST/Packages).
# - github = { repo = "owner/name"; asset = "name_*_amd64.deb"; }: the newest
#   release that isn't a prerelease, asset matched with its version as *.
# - vscode = "linux-deb-x64": VS Code's update API.
# - latest = URL: a link whose redirect names the version.
# - fixed = URL: a link that never names the version. Gimbal Manager
#   downloads it once a week, in the off hours, and keeps it only if newer.
# - electron = URL: electron-updater's feed, a latest-linux.yml that names the
#   version and each file with its SHA-512 (M54). An app whose own
#   resources/app-update.yml gives a feed Gimbal can read needs no entry here.
#
# From the 29-app vendor test set (gimbal-nix-prompts/deb-test-set/
# manifest.json); each entry was checked against the live source in the build
# VM on 2026-12-05 (gimbal-nix-prompts/p5d-logs/hand-list-check.txt). Left
# out: Dropbox (its apt repository is stuck at 2020 while its site has 2026)
# and Proton VPN (its .deb only adds an apt source).
{
  # Their apt repositories.
  slack-desktop.apt = { repo = "https://packagecloud.io/slacktechnologies/slack/debian"; dist = "jessie"; component = "main"; };
  google-chrome-stable.apt = { repo = "https://dl.google.com/linux/chrome/deb"; dist = "stable"; component = "main"; };
  claude-desktop.apt = { repo = "https://downloads.claude.ai/claude-desktop/apt/stable"; dist = "stable"; component = "main"; };
  microsoft-edge-stable.apt = { repo = "https://packages.microsoft.com/repos/edge"; dist = "stable"; component = "main"; };
  vivaldi-stable.apt = { repo = "https://repo.vivaldi.com/archive/deb"; dist = "stable"; component = "main"; };
  "1password".apt = { repo = "https://downloads.1password.com/linux/debian/amd64"; dist = "stable"; component = "main"; };
  mullvad-vpn.apt = { repo = "https://repository.mullvad.net/deb/stable"; dist = "stable"; component = "main"; };
  steam-launcher.apt = { repo = "https://repo.steampowered.com/steam"; dist = "stable"; component = "steam"; };
  teamviewer.apt = { repo = "https://linux.teamviewer.com/deb"; dist = "stable"; component = "main"; };
  warp-terminal.apt = { repo = "https://releases.warp.dev/linux/deb"; dist = "stable"; component = "main"; };
  onlyoffice-desktopeditors.apt = { repo = "https://download.onlyoffice.com/repo/debian"; dist = "squeeze"; component = "main"; };
  sublime-text.apt = { repo = "https://download.sublimetext.com"; dist = "apt/stable"; component = ""; };

  # GitHub releases.
  obsidian.github = { repo = "obsidianmd/obsidian-releases"; asset = "obsidian_*_amd64.deb"; };
  brave-browser.github = { repo = "brave/brave-browser"; asset = "brave-browser_*_amd64.deb"; };
  brave-origin.github = { repo = "brave/brave-browser"; asset = "brave-origin_*_amd64.deb"; };
  teams-for-linux.github = { repo = "IsmaelMartinez/teams-for-linux"; asset = "teams-for-linux_*_amd64.deb"; };
  bitwarden.github = { repo = "bitwarden/clients"; asset = "bit-Bitwarden-*-amd64.deb"; };
  heroic.github = { repo = "Heroic-Games-Launcher/HeroicGamesLauncher"; asset = "Heroic-*-linux-amd64.deb"; };
  rustdesk.github = { repo = "rustdesk/rustdesk"; asset = "rustdesk-*-x86_64.deb"; };
  # Plasticity ships only a .deb (M30 step 0: no install scripts, so it
  # needs no bridge; nixpkgs' plasticity lags the release).
  plasticity.github = { repo = "nkallen/plasticity"; asset = "plasticity_*_amd64.deb"; };
  # ArtCraft: the launcher updates itself and its apps through Gimbal's apt
  # bridge (lib/apt-bridge.nix, M30). These are the fallback Update button
  # in Gimbal Manager; apps the launcher manages aren't in the weekly
  # notification. Checked Dec 8, 2026.
  artcraft-launcher.github = { repo = "storytold/craft-launcher"; asset = "artcraft-launcher-*-linux-x86_64.deb"; };
  photocraft.github = { repo = "storytold/photocraft"; asset = "photocraft-*-linux-x86_64.deb"; };
  wordcraft.github = { repo = "storytold/wordcraft"; asset = "wordcraft-*-linux-x86_64.deb"; };
  gridcraft.github = { repo = "storytold/gridcraft"; asset = "gridcraft-*-linux-x86_64.deb"; };
  vectorcraft.github = { repo = "storytold/vectorcraft"; asset = "vectorcraft-*-linux-x86_64.deb"; };

  # VS Code's update service.
  code.vscode = "linux-deb-x64";

  # Links whose redirect names the version.
  zoom.latest = "https://zoom.us/client/latest/zoom_amd64.deb";
  # Posit's RStudio (the welcome's source since nixpkgs 8ce6465's doesn't
  # build); its file name gives the version without the build number.
  rstudio.latest = "https://rstudio.org/download/latest/stable/desktop/jammy/rstudio-latest-amd64.deb";
  discord.latest = "https://discord.com/api/download?platform=linux&format=deb";
  cursor.latest = "https://api2.cursor.sh/updates/download/golden/linux-x64-deb/cursor/latest";

  # Update feeds of Electron apps (M54).
  # Vibe (Mistral): the feed in the app and the download link in Mistral's
  # docs are both behind a Cloudflare check that refuses anything but a
  # browser. This is the bucket that feed sends the download to. Mistral
  # doesn't document it, so it may move: the check then says it didn't work.
  # Checked Dec 23, 2026.
  vibe.electron = "https://storage.googleapis.com/mistralai-ci-desktop-app/latest-linux.yml";

  # Links that never name the version: weekly, by downloading.
  proton-pass.fixed = "https://proton.me/download/PassDesktop/linux/x64/ProtonPass.deb";
  proton-mail.fixed = "https://proton.me/download/mail/linux/ProtonMail-desktop-beta.deb";
  minecraft-launcher.fixed = "https://launcher.mojang.com/download/Minecraft.deb";
  webex.fixed = "https://binaries.webex.com/WebexDesktop-Ubuntu-Official-Package/Webex.deb";
}
