# What's new in Gimbal OS

Gimbal OS's releases in plain words, newest first. Settings → About's What's
new and the welcome show this file; each release adds its own section.

## Dec 30, 2026 · Gimbal Text gives its memory back (Gimbal Text 0.1.6)

- **Closed means gone.** Rendered Markdown pages, windows, menus and Settings stayed in
  memory after you closed them. A day with Markdown files could take more than a
  gigabyte of graphics memory. Now it's given back at once.
- **Pages you don't see rest.** A rendered page or a preview in a tab you've left for a
  minute gives its memory back, too. It returns at the same line when you go back.
- **A crash is fixed.** If you typed in one of two panes that show the same file and then
  closed that pane, typing on in the other one could end the app.
- **It always asks about unsaved text.** After Ctrl+W with Settings open, a window could
  close later without asking. Ctrl+W on the only tab now closes the window and Settings
  together, and text you type while Save All is still running is asked about.
- **Every changed file is kept for after a crash,** even after a single change.
- Also: a preview alone in its tab can be closed, help while you point at a name opens
  over the right file, and language servers stop when nothing needs them.

## Dec 29, 2026 · Games keep their direct way with two screens, too (Mango)

Gimbal OS 742ad9c.

- **A click on the other screen no longer gets in a game's way.** If you clicked a
  window at the edge of one screen just as a notification came there, the desktop
  could go back to drawing every picture of the game on the screen next to it, until
  the next notification. That was rare, and it is fixed.
- **Takes effect after you log out and back in.**

## Dec 29, 2026 · Weekly updates

Gimbal OS 02a772a.

- **Bug and security fixes** for the whole system from NixOS.

## Dec 29, 2026 · Games keep their direct way to the screen (Mango 0.19.23)

Gimbal OS d565dd2.

- **A notification no longer slows a fullscreen game's way to the screen.** Whenever
  a notification or the volume display appeared over a fullscreen game, the desktop
  went on drawing every picture of the game itself, until you clicked into the game.
  With a controller that lasted for the whole session. On a busy graphics card some of
  those pictures came too late. Now the game has the screen to itself again as soon as
  the notification is gone.
- **Moving wallpapers rest** while a window covers the screen.
- **Menus open in the right place** after you move the window of an older (X11) app, such
  as Steam. Some games that didn't take the keyboard now do.
- **Three crashes fixed:** when a screen goes to sleep, when part of a window on a scaled
  screen closes, and when a window closes just as it gets the focus.
- Mango, the desktop's window manager, is now version 0.19.23 (was 0.19.18).
- **Takes effect after you log out and back in.**

## Dec 29, 2026 · Weekly updates

Gimbal OS 54557c4.

- **NixOS 26.11.3810** (was 26.11.3468): the latest bug and security fixes
  for the whole system.
- New versions: **Docker 29.10.2** (was 29.10.1), **Mesa 26.3.3** (was
  26.3.2), **Tailscale 1.106.6** (was 1.106.5).
- Docker restarts during this update, which stops running containers:
  start them again afterwards (containers set to restart come back by
  themselves).

## Dec 29, 2026 · Letters are whole

Gimbal OS d8730fd.

- **Letters aren't cut off at the top any more.** In Gimbal Text, Gimbal Files, Gimbal
  Manager and other apps built with GTK, many letters had lost their top line: T, E and F
  had no bar, and 0 was open. It was easiest to see at 100% size. Letters look a little
  softer now, and nothing moves.
- Web browsers and apps made like web pages don't change. Gimbal Terminal already drew
  its letters this way.
- **Takes effect after you log out and back in.**

## Dec 25, 2026 · A new terminal to try: Gimbal Terminal (0.1.0)

Gimbal OS 2474431.

- **Gimbal Terminal is the default terminal.** Alt+T opens it, it's in the app
  launcher, and programs that need a terminal use it. **Ghostty stays:** it's still in
  the launcher and on the dock.
- **Write commands the way you write text,** with the mouse, several lines and undo.
  Shift+Enter makes a new line, and Enter runs them one after the other.
- **Every command has a block of its own,** with its result and how long it took. Copy
  it, run it again or fold it.
- **Help while you type.** Tab completes, the end of the line says what a command does,
  F1 shows examples for it, and Ctrl+R finds your snippets, your history and more.
- **Tabs, groups and panes work as in Gimbal Text,** and come back after a restart.
  Ctrl+Shift+F finds text in all of them, and Ctrl+click opens an address or a file.
- **To have Ghostty back as the default,** run
  `echo com.mitchellh.ghostty.desktop > ~/.config/xdg-terminals.list`. It counts right
  away. Delete that file to return to Gimbal Terminal.
- In Settings → Keyboard shortcuts, "Open a terminal" is the default one, and Ghostty has
  an entry of its own (Gimbal Manager 0.79.2).
- **A new tab doesn't start with "ttttt" any more.** When a shortcut led to another text
  field, "Hold a key for accents" could miss that the key had come up, and it went on
  typing.
- **Takes full effect after you log out and back in.** Alt+T works right away.

## Dec 25, 2026 · Your panes come back as you left them (Gimbal Text 0.1.5)

Gimbal OS 4a0758b.

- **Groups stay together after a restart.** If you gave two tabs a second pane
  each, both were called Group 1, and the next start took them apart into single
  tabs. Every group has its own number now, and windows saved like that come back
  whole.
- **Panes keep their places.** After you closed one pane, the next start could
  mix up the others.
- **A Markdown preview stays with its file,** through every restart and when you
  rename the file or save it under another name.
- **The + button opens a tab** while a split shows, and so do Ctrl+T and New Tab.
  They used to add an empty pane.
- **Menus give the keyboard back.** After you closed a tab's menu with Escape,
  the next space closed that tab.
- Also: Add to Group moves the tab you clicked, Settings no longer hides the
  window behind it, and the keyboard reaches a Markdown preview.

## Dec 25, 2026 · Drags that leave a window

Gimbal OS 0a732bb.

- **Select text past the edge of a window and it scrolls right away.** Hold the
  mouse button and move just below the window. Before, many apps only started
  once the pointer was well outside.
- **Your selection doesn't jump at the edge.** When the pointer left a window
  while you held the button, the app was told the wrong place: a line or two off
  with a title bar showing, and much more for menus. Pens on drawing tablets had
  the same problem.
- Also fixes a rare memory fault when a window hides itself while you're holding
  a mouse button on it.
- **Takes effect after you log out and back in.**

## Dec 25, 2026 · Clearer names for Gimbal's bar widgets (Gimbal Manager 0.79.1)

Gimbal OS c5a76cf.

- **Gimbal's own bar widgets say gimbal.** In the bar's settings, Gimbal
  Workspaces, Layouts, Displays and Exit Node now read like
  `gimbal/workspaces:bar`, not `kyle/gimbal-workspaces:bar`.
- **If you've changed your bar,** these widgets leave it with this update. To
  bring them back where they were, run this once in a terminal:
  `sed -i 's#kyle/gimbal-#gimbal/#g' ~/.local/state/noctalia/settings.toml`.
  If they don't show up right away, log out and back in.

## Dec 25, 2026 · Every file arrives, and Undo you can trust (Gimbal Files 0.5.2)

Gimbal OS 1f5a6ec.

- **Pasting a big selection brings every file.** Above roughly 650 files, some
  were left out without a word.
- **Many files at once are much quicker.** Copying, moving or deleting 500 files
  you picked one by one took about 15 seconds; now it takes a moment. A copy on
  the same drive is made at once and takes no extra space.
- **Cancel stops a move between drives** and keeps every original. **Stop and
  Close** keeps your place in a big file, and **Resume** remembers where you
  chose Replace or Keep Both.
- **A file you save while a move is finishing is safe.** Only what was compared
  with its copy is removed from the old place.
- **Undo after Replace puts every file back.** When two files with one name went
  to the same folder, Undo mixed them up. The question also says now when two
  files you picked have the same name, and which one Replace keeps.
- **Copied folders keep their permissions and dates,** and a file that can't be
  copied no longer stops the rest: it's named at the end.
- **More places work.** Folders opened through a link, Extract and Compress on
  USB sticks formatted as FAT or exFAT, and zips from Windows with accents in
  their file names.
- **A crash leaves less behind.** The next start clears a half-copied file that
  was on its way to the Trash, and **Clean Up** never touches a finished copy.

## Dec 24, 2026 · Read Markdown files rendered (Gimbal Text 0.1.4)

Gimbal OS 5b34268.

- **See a Markdown file as a page, in the same place.** The eye button shows it
  with its headings, tables and pictures, and the pencil brings the text back.
  Ctrl+Shift+V does the same. In a split, each file has its own button.
- **You keep your place** both ways, and files you left rendered open that way
  again next time.
- **Links and the Outline work while you read.** A link to another Markdown file
  opens it rendered, and a click on a heading goes there.

## Dec 24, 2026 · Mark a system as known good (Gimbal Manager 0.79.0)

Gimbal OS b4714fd.

- **Keep a system you know works.** Settings → History → Earlier systems has a
  star on every system. One with a star stays there and in the boot menu, however
  old it gets, until you take the star away. You can have three.
- **Update now asks first** whether to mark the system you have, so there's a way
  back to one you trust.
- **The boot menu lists them first**, under "Known good systems".
- **In a terminal,** `gimbal good` marks the system you have now, and `gimbal back
  --good` goes back to it, also from a text console when the desktop doesn't
  start.

## Dec 24, 2026 · Graphics drivers are tried before you get them

Gimbal OS b4714fd.

- **A new graphics driver comes only after it passed Gimbal OS's checks:** it
  has to load in this release's programs, in 64-bit and in 32-bit ones like
  Steam's, and the desktop has to start, lock and unlock with it. One that
  doesn't pass is held back by itself, and everything else still updates, as it
  already works for the login screen, Noctalia, Tailscale and Docker.

## Dec 24, 2026 · Imported apps keep to their own place, and quicker installs

Gimbal OS efe1201.

- **An app you import can't change Gimbal OS itself.** A .deb, AppImage, tar or
  an app from a project's own recipe adds its programs, menu entries, icons and
  file types, and nothing else. Before, one could bring along rules that Gimbal
  OS follows as administrator, or take the place of one of its own programs.
- **An app whose program is called like one of Gimbal OS's** still starts from
  its own menu entry.
- **Installing an app and changing a setting are about half a minute quicker.**
  Each one waited while Gimbal OS measured your snapshots. It does that once a
  day now; `gimbal snapshots` says when, and `gimbal snapshots measure` does it
  at once. The warning about a drive that's nearly full still comes within the
  hour.

## Dec 24, 2026 · Updates that don't get stuck, and safer files (Gimbal Manager 0.78.0)

Gimbal OS 9193121.

- **One app can't hold up "Update now" any more.** With an update waiting for
  an app from a project's own recipe, or after going back to an earlier system,
  every try ended with "The update for … is missing". An app whose update can't
  be found is left out and named now, and everything else updates.
- **An app update that doesn't build is left out of the nightly preparation**,
  as it always should have been, instead of stopping it.
- **Removing a person never deletes what's on their drives.** With a drive
  mounted in their home folder, deleting their files deleted the drive's too.
  Gimbal stops now and asks you to take the drive off first.
- **A file saved from an app in a room isn't lost.** If your home folder already
  had something with that name, the app's file was deleted when it closed. It
  gets a free name now, like "Untitled (2).txt", and a notice tells you.
- **A room that's On closes more.** Its app can't change Gimbal Manager's
  downloads, or the settings of the terminal and the sound system.
- **What you checked is what installs.** Gimbal copies a .deb, AppImage or tar
  file when you open it, so nothing can swap it while you read about it.
- **"Update automatically" can be turned off for Flatpak apps.** It always
  failed with "Flatpak isn't installed".
- **After going back to an earlier system, installing works again** when an app
  had been held at an older version there.
- **Export & restore brings apps from a project's own recipe along.** One whose
  project is gone, or no longer builds, is left out and named.

## Dec 24, 2026 · Dialogs open in front

Gimbal OS 4accf5e.

- **Windows opened by another window now appear on top.** A passkey prompt, a
  file picker or another dialog could open behind everything else, so it looked
  like nothing had happened. This was in the traditional layout.
- **They stay in front of the window they belong to**, also when you click that
  window or point at something in it that shows a tooltip.
- **A new window no longer opens hidden behind a fullscreen app.**
- A tooltip on a partly covered window no longer pulls that window to the
  front. Clicking the window still does.
- **Takes effect after you log out and back in.**

## Dec 24, 2026 · Weekly updates

Gimbal OS 6c59946.

- **NixOS 26.11.3468** (was 26.11.3221): the latest bug and security fixes
  for the whole system.
- New versions: **Linux 7.4** (was 7.3.10), **Zen 1.28b** (was 1.27.1b).

## Dec 24, 2026 · Safer rooms, and Maya updates again (Gimbal Manager 0.77.0)

Gimbal OS 8771750.

- **Apps in a room are kept out of your other windows.** An app whose room is
  On can't type or click in other windows, see the screen or read the
  clipboard in the background. You can allow each of these for an app on its
  page. Log out and back in after this update for it to start.
- **Copy and paste work as before**, in both directions, with nothing to allow.
- **Updating Project Maya from the Library works again.** Since Maya 1.2.35,
  every try ended with "the update version changed since confirmation; check
  for updates again", and checking again didn't help. The weekly automatic
  update failed the same way.
- **You can copy the Library's messages.** The reason something failed, what's
  being installed and the Gimbal OS lines can now be selected and copied.

## Dec 23, 2026 · Room app support in Mango (S1)

Gimbal OS af13cb1.

- **Mango can tell room apps apart from ordinary apps.** Once Gimbal Manager
  tags apps started in a room, Mango blocks apps in an On room from typing
  into other windows, capturing the screen, listing other windows or reading
  the clipboard in the background unless you allow it.
- **Ordinary copy and paste keep working.** Copying always works, and pasting
  works whenever the app's window is in front, with nothing to allow.
- **Takes effect after you log out and back in.** Released on its own, this
  changes nothing for rooms until the matching Gimbal Manager update arrives.

## Dec 23, 2026 · Updates for apps with their own updater (Gimbal Manager 0.76.0)

Gimbal OS 3e00096.

- **More .deb apps get their updates.** Gimbal can now check apps that bring
  their own updater, such as Mistral Vibe. Their updates show in the Library
  like any other.
- **Those apps' own Update button works.** It opens the new version in Gimbal
  Manager, where you check it and install it. The app may also say it couldn't
  install the update; use Gimbal Manager's window.
- **"Check for updates" says what it couldn't check.** Apps Gimbal has no
  update address for used to count as up to date. Now they're named.
- **Mistral Vibe stays signed in.** It asked you to sign in at every start.
  Sign in once more after this update.
- **Apps that open at login start their newest version**, not the one that was
  installed when you turned that on.

## Dec 23, 2026 · Weekly updates

Gimbal OS 15f6481.

- **Bug and security fixes** for the whole system from NixOS.

## Dec 22, 2026 · Safer moves, saves and installs (Gimbal Manager 0.75.0, Gimbal Files 0.5.1, Gimbal Text 0.1.3)

Gimbal OS 1daf176.

- **Resuming a move between drives keeps your edits.** If a move was
  interrupted and you changed the file before choosing **Resume**, Gimbal
  Files could finish the old version and remove yours. Now it starts that
  file over, or stops and leaves both.
- **Undo of a move with Replace** brings the replaced file back too, and
  files with very long names now copy between drives.
- **Gimbal Text asks before saving over another program's change.** Choose
  **Reload** or **Keep Mine**. This works after a crash as well, for the tabs
  it brings back.
- **What you type during a save stays marked as unsaved**, for example while
  the administrator password is asked for. **Reopen with Encoding** keeps
  Windows line endings in UTF-16 files.
- **Trying an app before you install it is sealed better.** An app or
  installer being tried could reach programs outside its sandbox, and this
  computer's own services. Now it can't, and connections to your own network
  show in the review.
- **Rooms that are on hold tighter.** An app can no longer swap the folders
  around a protected place, or ask Gimbal or Flatpak to install something
  without your password. You may see a few new empty folders, such as
  `~/.config/fish`: they keep an app from making its own there.
- **The assistant keeps your edits.** If you change a file while it waits for
  your yes, it reads the file again instead of writing over it.

## Dec 22, 2026 · Install apps from a tar file (Gimbal Manager 0.74.0, Gimbal Files 0.5.0)

Gimbal OS 4e729bb.

- **Apps downloaded as a tar file install like a .deb or an AppImage.** Click
  **Install a tar file…** in Gimbal Manager, right-click a tar archive in
  Gimbal Files and choose **Install with Gimbal Manager…**, or run
  `gimbal install FILE.tar.gz`. Double-clicking a tar file still opens it as
  a folder in Gimbal Files.
- **Gimbal checks if it already knows the app** (such as Antigravity,
  JetBrains Toolbox, Syncthing, or Zen Browser) and offers that version first,
  showing both versions so you can tell when a tar file is newer.
- **Ready-made x86-64 apps only.** Source code, cursor/icon themes, font
  packs, libraries, programs for another processor, and archives with an
  `install.sh` script are each turned away with a plain explanation.
- **The app's own name, version and icon** are read from the file, so apps
  like Antigravity look right in the menu. If Gimbal can't tell which program
  starts the app, it asks you.
- **Checked and kept in a room** like AppImages, with Remove, rollback, and
  export & restore carrying the stored archive. Tar apps check GitHub releases
  for newer versions when linked from GitHub (or after setting a link with
  **Set where to check…**), and never install updates on their own.
  **Update** keeps the name, program and menu entry you chose.
- **Safe to open.** Reading a tar never runs anything from it, and archives
  made to fill up the memory or the disk are refused.
- **Fewer false warnings for .deb files.** Many apps built with Electron ship
  the same sandbox helper, and Gimbal called it a warning sign. It now
  recognises the ones Electron published.

## Dec 21, 2026 · File windows open in apps from a project's own recipe

Gimbal OS a8863b4.

- **Buttons that pick a file or folder work again** in apps built from their
  project's own recipe, such as PengVIn. Some of these recipes forget a
  library the file window needs, and the button did nothing. Gimbal OS now
  adds it when the app looks for it. You don't need to reinstall the app.

## Dec 21, 2026 · Rooms for the apps you download (Gimbal Manager 0.73.0)

Gimbal OS c14412b.

- **Apps you download now run in a room.** That covers .deb files, AppImages
  and apps from a project's own recipe, the ones you already have too. At
  first a room only records: nothing is blocked, and the app's page shows
  what it opened. After two weeks Gimbal offers to turn it on.
- **With a room on**, the app can't reach your SSH keys, saved passwords or
  browser logins. Gimbal tells you when it tried, and you can allow it.
- **Nothing starts by itself without asking.** If an app with its room on
  sets itself to start when you log in, or changes your terminal's start-up
  files, Gimbal holds the change and asks you.
- **Apps from an install command get a folder of their own** instead of
  being copied into your home folder. Remove deletes all of it. Ones you
  installed before stay as they are.
- **Editors, terminals and Claude Desktop start with their room off**,
  because `sudo` can't work inside one. You can turn it on for each.
- **Settings → Privacy → Rooms** lists your choices and can pause every app
  in a room at once.

## Dec 21, 2026 · See what an app does before you install it (Gimbal Manager 0.72.0, Gimbal Files 0.4.0)

Gimbal OS 679038a.

- **Every install is tried first.** Install commands, .deb files, AppImages
  and apps from a project's own recipe run for a minute on a hidden screen,
  in a sandbox. The review then shows what the app connected to and a
  picture of what it showed.
- **A label at the top of the review:** Known publisher, Not yet known to
  Gimbal, or Warning signs found, with each reason and what showed it, such
  as looking for your SSH keys or setting itself to start when you log in.
  With warning signs, Install asks a second time.
- **You can turn the trial off** in the Library under "When you install an
  app", or press Skip for one app.
- **Projects you cloned yourself get the same check.** Right-click the
  folder in Gimbal Files and choose Install with Gimbal Manager…, or run
  `gimbal install FOLDER` in a terminal.
- **Updates that look worse are held.** A weekly .deb or AppImage update
  whose check comes out worse than the version you have isn't installed by
  itself; the Library says why.

## Dec 21, 2026 · Weekly updates

Gimbal OS 7d0d576.

- **Bug and security fixes** for the whole system from NixOS.

## Dec 21, 2026 · Weekly updates

Gimbal OS 79a5483.

- **NixOS 26.11.3221** (was 26.11.2936): the latest bug and security fixes
  for the whole system.
- New versions: **Linux 7.3.10** (was 7.3.9), **Zen 1.27.1b** (was 1.27b).

## Dec 21, 2026 · Snapping to the top of the screen works under the bar again

Gimbal OS ec69c03.

- **Dragging a window to the top edge or a top corner snaps it again.** In
  the traditional layout, the top edge, the top corners and the top middle
  sit under the bar. Since Dec 19 a window let go there went back where it
  started, unless the pointer happened to be in a gap of the bar. Now the
  bar only takes a window when a workspace number in Gimbal Workspaces is
  under the pointer; anywhere else the window snaps as usual. Takes effect
  after logging out and in.

## Dec 20, 2026 · Old build files are cleared every day

Gimbal OS b3a25ba.

- **Rust build folders keep only the latest build.** Each time you build a
  project, Cargo keeps the old copies too, and they can grow to hundreds of
  gigabytes. The daily snapshot check now clears them, keeping what your
  latest builds (and clippy) still use, so the next build doesn't start over.
  A folder with a build running, or a program running from it, is left
  alone until the next day.
- **Clear them yourself any time.** `gimbal snapshots trim-caches` clears
  them now; add `--dry-run` to see how much it would free first, or name one
  project folder. `gimbal snapshots` shows how much the last check cleared.
  To turn the daily clearing off, set `gimbal.snapshots.trimCaches = false`.

## Dec 19, 2026 · An update icon in the bar (Gimbal Manager 0.71.0)

Gimbal OS decaa47.

- **An icon in the bar while updates wait.** When Gimbal OS, an app or
  firmware has an update, an icon sits in the bar's tray until it's
  installed. Click it to open Library; its menu also has Remind me
  tomorrow. It checks for a new Gimbal OS every hour, so a new version shows
  the same day instead of after the night. Turn it off in Library with
  "Show an icon in the bar when updates are ready".
- **Library says why an update wasn't prepared.** If the computer was on
  battery or a metered connection overnight, Library and the icon say so,
  and that it tries again tonight.

## Dec 19, 2026 · An IPsec VPN stays connected while Gimbal OS updates

Gimbal OS cbd1af8.

- **An IPsec VPN that's on stays connected while Gimbal OS updates.**
  Before, an update that changed the IPsec settings cut it off while the
  panel still said Connected. New IPsec settings now apply as soon as no
  IPsec VPN is on: right away, or when you switch yours off.

## Dec 19, 2026 · VPNs typed in with a gateway name connect on every network

Gimbal OS fe74b26.

- **IPsec VPNs typed in with a gateway name** (like `vpn.school.edu`)
  connect on every network. Before, they failed on networks whose DNS
  doesn't support DNSSEC, such as many home routers, and only the
  gateway's IP address worked.
- If an IPsec VPN is on while you update, it stops carrying traffic but
  still shows Connected. Switch it off and on again after updating.

## Dec 19, 2026 · Apps installed from a command keep their own name (Gimbal Manager 0.70.0)

Gimbal OS b8427d3.

- **Named after the project.** An app installed from an install command is
  now listed under the project's name (Radicle, not "git-remote-rad"),
  taken from its menu entry or its download link.
- **Pick the name yourself.** The install review has a Name in the Library
  field, filled in for you. Change it before you press Install.
- **Rename in the Library.** Apps under "Installed by command" have a
  Rename button and say which site they came from. Remove still deletes
  exactly what was installed.
- **Installing again updates the same entry.** Running the same install
  command again updates its Library entry instead of adding a second one.

## Dec 19, 2026 · Mango 0.19.18

Gimbal OS 17b93a5.

- **Mango 0.19.18.** The window manager moves up to Mango 0.19.18. Typing
  tools such as input methods keep the cursor in the right place in apps
  like kitty, and the window overview opens a little quicker (it now has
  its own animation setting, `animation_duration_overview`).
- Everything Gimbal adds works as before, including today's workspace
  features.
- Log out and back in after updating: Mango only changes at login.

## Dec 19, 2026 · Workspaces you can drag to, from the bar and the overview (Mango 0.19.17)

Gimbal OS a805786.

- **Mango 0.19.17.** The window manager moves up to Mango 0.19.17:
  smoother resize animations, a crash fix, and full-screen windows in
  tiling layouts can be dragged. Everything Gimbal adds works as before;
  for example, opening a window still leaves a maximized one maximized.
- **Workspace overview on every monitor.** Super+Tab now opens the
  workspace overview on all your monitors at once and closes them
  together. The monitor you click on decides where you land; the others go
  back to what they showed.
- **Every window of a group.** Tabbed windows show side by side in the
  workspace overview, each under its tab. Click one to bring it to the
  front; drag any of them to move the group.
- **Drag a window to another workspace.** While you move a window, press
  Super+Tab (just Tab if you're holding Super): drop the window on any
  workspace. Press Super+Tab again to go back to a normal drag.
- **Workspaces in the bar.** The new Gimbal Workspaces widget looks like
  Noctalia's own and adds two things: drop a window you're moving on a
  number to send it to that workspace (you stay where you are), and rest
  the pointer on a number to see a picture of that workspace. New installs
  have it on the bar; on your own bar, enable Gimbal Workspaces in
  Noctalia's Settings → Plugins and put it in place of Workspaces under
  Settings → Bar.
- Log out and back in after updating: Mango only changes at login.

## Dec 19, 2026 · Installers that check first, and apps from a project's own recipe (Gimbal Manager 0.69.0)

Gimbal OS 7f9ef2a.

- **Installers that check for tools and stop.** Some install scripts look
  for a tool, say "please install X" and quit. Gimbal Manager now reads
  that, shows what the script said, finds the Gimbal OS package for each
  tool and offers Try again with them. The packages it needed are kept
  with the app.
- **Any command can be checked.** Install commands without a web link,
  such as ones that clone a project first, can now run in the safe trial
  too.
- **Apps from a project's own recipe.** When a project ships its own Nix
  recipe (a flake), Gimbal Manager offers to build it as you, with
  progress and Stop, before asking for your password. The review shows
  where it comes from, how big it is, and that NixOS hasn't checked it.
  Nothing changes if the build fails or you stop it.
- **These apps update too.** The weekly check builds a newer version of
  the project, and it's installed with your next Update now. The app's
  page has Update and Follow branch….

## Dec 18, 2026 · Weekly updates

Gimbal OS 094f370.

- **NixOS 26.11.2936** (was 26.11.2553): the latest bug and security fixes
  for the whole system.
- New versions: **Linux 7.3.9** (was 7.3.8), **Login screen 1.7.3** (was
  1.7.2), **Noctalia 5.8.0** (was 5.7.0), **Tailscale 1.106.5** (was
  1.106.4), **Zen 1.27b** (was 1.26b).

## Dec 18, 2026 · Speech for apps that use Local AI (Gimbal Manager 0.68.0)

Gimbal OS 9218146.

- **Speech, off until you turn it on.** Local AI has a new Speech section
  with two switches: Speech to text and Read text aloud. Nothing is
  installed or running until you turn one on.
- **Speech to text.** Apps that use Local AI, such as Open WebUI, can send
  a recording and get the words back. Turning it on installs whisper.cpp
  and downloads a Whisper model sized for your computer. On a graphics
  card a 30-second recording takes about half a second.
- **Read text aloud.** Apps can send text and get natural-sounding speech
  back, with Kokoro's voices (Piper's on slower computers).
- **Test it.** Once a switch is ready, Record five seconds to see the
  words, or type a sentence and hear it.
- Speech models show under their own Speech heading in Models, where
  Remove deletes them. Nothing is sent off this computer.

## Dec 18, 2026 · The Library keeps up with installs from the terminal (Gimbal Manager 0.67.0)

Gimbal OS 4c00867.

- **The Library follows apps installed elsewhere.** Apps you install or
  remove with `gimbal install` and `gimbal remove` in a terminal, or from
  another Gimbal Manager window, now show in the open Library about a
  second after they finish. There's no need to reopen the window. An
  install that fails never shows.
- The Store's results follow too: an app installed elsewhere says
  Installed.
- Pins and holds set in another window show on the Library's rows and
  aren't undone by this one.

## Dec 18, 2026 · The recommended Maya model in one click (Gimbal Manager 0.66.0)

Gimbal OS 0eefb9a.

- **One click for Project Maya's model.** On a computer with a big
  graphics card, Local AI recommends Qwen4 35B-A3B on Project Maya. Install
  now asks only where Maya keeps its models. Maya picks the version that
  fits your computer and starts downloading it, with no setup window or
  questions.
- **Maya's setup shows in Downloads.** You see Maya's latest step, a
  progress bar while it downloads, and Pause, Resume and Stop. It keeps
  going with the window closed, and also when the AI service restarts.
  Stop keeps what Maya downloaded, so installing again carries on.
- If Maya is already running, Install asks you to stop it first, because
  Maya's setup rebuilds the engine it runs on.
- Right after Install, the recommendation says Downloading straight away
  (it used to show Install again until the download finished).
- After updating, restart the AI service once:
  `systemctl --user restart gimbal-ai`.

## Dec 17, 2026 · A model picked for your computer, and Install a model (Gimbal Manager 0.65.0)

Gimbal OS dbeed79.

- **A model picked for this computer.** Local AI shows Recommended for this
  computer: the model that suits your memory and graphics cards, how big the
  download is, what to expect, and what Gimbal read of your computer. One
  button installs it, on the drive you choose. Hide it if you don't want it;
  Advanced has Show the suggestion again.
- **Install any model from Hugging Face.** Install a model… takes a link or
  a name like `owner/model`, lists each version with its size and whether it
  fits your graphics card, and picks the best one that runs well here. For
  models that need a sign-in, paste a read token once; it stays in your
  keyring.
- **Downloads keep going with the window closed.** Downloads shows progress,
  speed and time left, with Pause, Resume and Cancel. When a model finishes
  it appears in Models, and Gimbal finds a context size that fits.
- Resume starts the file that was in progress again; files already finished
  are kept.
- After updating, restart the AI service once:
  `systemctl --user restart gimbal-ai`.

## Dec 17, 2026 · Use Local AI from other apps and devices (Gimbal Manager 0.64.0)

Gimbal OS 34b2114.

- **Connect your apps without editing files.** Local AI → Use from other apps and
  devices has Connect… for OpenCode, Claude Code and Hermes. Gimbal shows
  exactly what it will add, keeps a dated copy of the app's settings first,
  and Disconnect takes it back out. OpenCode then lists every Local AI model
  under "Local AI (Gimbal)", and the apps get Gimbal's tools too.
- **Update when your models change.** When you add or remove a model, the
  app's row says its list is out of date and offers Update….
- **Use this computer's models from your phone or laptop.** Turn on Use from
  my other devices: it works through Tailscale, only for devices signed in to
  your own Tailscale account, never the internet. Copy the address or show it
  as a QR code. It needs HTTPS certificates turned on for your tailnet.
- **Let others in with a key, if you want.** Also let others use it with a
  key lets anyone in your tailnet with the key use it, as well as your own
  devices. New key stops the old one working.
- **Choose which tools other devices get.** Share tools found on this
  computer is on by default; turn it off to give other devices only Gimbal's
  own web tools.
- After updating, restart the AI service once:
  `systemctl --user restart gimbal-ai`.

## Dec 17, 2026 · Fixes for the assistant and Local AI (Gimbal Manager 0.63.0)

Gimbal OS 126e185.

- **Ask shows with a Local AI model.** Picking a Local AI model as the
  assistant now brings up the Ask page straight away, and each provider
  keeps its own model when you switch between them.
- **Pick your server's models from a list.** For a local or other server,
  type its address and press Connect: its models fill a drop-down. Claude
  and ChatGPT list theirs once their key is saved.
- **Load and Unload answer at once.** The button shows it's working the
  moment you click, with how long it has been and what it's waiting for.
  After Unload, the model no longer says Loaded.
- **Deleting a Project Maya model says everything that goes**: the model,
  Maya's prepared copy, the picture reader, its log and its settings.
  Files Maya downloaded that no model uses can be deleted from the Maya
  row.
- **Engines can be removed.** Local AI → Engines has Remove… for engines
  Gimbal installed. Your models stay unless you choose to delete Maya's.
- After updating, restart the AI service once:
  `systemctl --user restart gimbal-ai`.

## Dec 17, 2026 · Ask Gimbal's assistant (Gimbal Manager 0.62.0)

Gimbal OS aa5dad8.

- **The AI tab has an Ask page.** Type a question about your computer and
  get an answer, with a short line for each thing the assistant did, like
  reading a settings file or searching the web. Stop ends it any time.
- **It asks before it changes a file.** You see the exact change and answer
  Once, Always, Not now or Never; Always and Never can cover a whole folder.
  Every change keeps the old file, and the assistant's log in AI & Agents →
  Assistant has Undo.
- **You choose what it can read.** Folders you allow, folders it never
  reads, or all your files. Passwords, keys and other secrets are never
  read, whatever you choose.
- **It can run on this computer.** Pick one of your Local AI models as the
  assistant, and nothing you ask leaves this computer. Claude, ChatGPT,
  Claude Code and OpenCode still work too, and each of the assistant's
  tools has its own switch.
- **Turned off, it's gone.** With the assistant switched off in AI & Agents,
  the Ask page doesn't show.
- After updating, restart the AI service once:
  `systemctl --user restart gimbal-ai`.

## Dec 16, 2026 · Custom screen resolutions (Gimbal Manager 0.61.0)

Gimbal OS 0cb8132.

- **Settings → Displays can add a resolution your screen doesn't list.**
  Open More options → Custom resolutions → Add…, type the width, height
  and refresh rate, then pick it under Resolution and Apply. Handy for
  matching another computer's screen, like a laptop you stream to.
- **It's only for that screen on this computer.** Each screen keeps its own
  list, and you can remove one any time.
- **Safe to try.** If the screen can't show it, it goes back to the
  previous settings after 15 seconds, as with any display change.

## Dec 16, 2026 · Read web pages on this computer with Firecrawl (Gimbal Manager 0.60.0)

Gimbal OS 5d135ea.

- **AI & Agents → Tools has Firecrawl on this computer.** On computers with
  32 GB of memory or more, Install sets it up: it reads web pages into clean
  text for your agents, on this computer, with no account and no limit. It
  uses about 2 GB of memory while AI is on.
- **It browses like a normal visitor.** Firecrawl uses Camoufox, the same
  browser as Camofox, so sites that turn away automated browsers let more
  pages through. Gimbal never solves "are you a robot?" puzzles.
- **Only you can use it.** It runs in Docker as you, reachable only through a
  private connection on this computer, and it can't open pages on this
  computer or your home network.
- **Docker comes with it.** If Docker isn't set up yet, Install sets it up and
  says so; sign out and back in once afterwards so Firecrawl can start.
- **Already run Firecrawl somewhere else?** Use my own… takes its address,
  such as a home server, and its key if it has one.
- **Your online Firecrawl key stays with Firecrawl's own service.** It's no
  longer sent to a Firecrawl running somewhere else.

## Dec 15, 2026 · Add your own tools for agents (Gimbal Manager 0.59.0)

Gimbal OS 5a70c0d.

- **AI & Agents → Tools has Add a tool….** Search the public list of tool
  servers, or paste the install command, address or settings from a tool's
  page. Gimbal shows what it will install and run before anything happens.
- **Each tool is installed once, at a fixed version.** It doesn't change
  until you choose Check for a newer version on its row. Remove takes it
  away with its folder.
- **Tools run in a sandbox.** A tool gets its own folder and the internet,
  but not your files, your passwords and keys, other programs on this
  computer or your home network. If a tool tries to reach one of those,
  its row and the agent both say it was blocked and where to allow it.
- **You choose what a tool may reach.** Settings and access… gives it
  folders (read-only or with changes), the desktop, or the home network.
  Your passwords and key files stay hidden even inside a folder you give
  it. Running a tool without the sandbox asks for the administrator's
  password and holds only for the version you approved.
- **Docker tools work too,** run by Gimbal with a fixed image and no extra
  rights.

## Dec 15, 2026 · Pin any app at its version (Gimbal Manager 0.58.0)

Gimbal OS 28543b8.

- **Every app in the Library has an Update automatically switch.** This
  includes apps from NixOS, Gimbal's recipes (Docker, Tailscale, Steam, R
  and others) and the packages an install command added, not only
  Flatpaks, .deb files and AppImages. Gimbal OS's own pieces (the desktop,
  the login screen, the kernel and drivers) still update with the system.
- **Turning the switch off pins the app.** It stays at its current version
  through the weekly updates, Update all, Check for updates and Gimbal OS
  updates. Its row says so: "Pinned at 2.4.2. It won't get updates,
  including security fixes, until you update it."
- **A pinned app has its own Check for update.** It tells you whether a
  newer version exists without installing it. If there is one, **Update**
  installs just that app, and it stays pinned at the new version.
- **Pinning changes nothing right away.** Nothing is rebuilt or downloaded,
  and no password is asked. Turning the switch back on lets the app update
  again from the next update.
- **Turning off Update apps automatically pins every app,** after asking
  you once.

## Dec 15, 2026 · Weekly updates

Gimbal OS f7d345e.

- **NixOS 26.11.2553** (was 26.11.1731): the latest bug and security fixes
  for the whole system.
- New versions: **Login screen 1.7.2** (was 1.7.1), **Mesa 26.3.2** (was
  26.3.1), **Noctalia 5.7.0** (was 5.6.0), **Tailscale 1.106.4** (was
  1.106.3).

## Dec 15, 2026 · Check for updates looks for new versions right away (Gimbal Manager 0.57.0)

Gimbal OS e9e18f0.

- **Check for updates checks everything at that moment.** On a computer
  that builds and tests Gimbal OS's updates, the click also starts that
  check, instead of waiting for the weekly run. Every other computer checks
  what's been published, as before.
- **The Library shows what the check is doing.** The Gimbal OS row says
  "Checking NixOS for new versions…", then "Nothing new" within seconds
  when nothing changed, or what's being tested and what was published.
- **An update that fails Gimbal's checks is held back, and the row says
  so.** It's tried again only when a newer version comes out, so clicking
  twice doesn't repeat the same tests.
- **The weekly run stays.** If nobody clicks, Gimbal OS still checks once
  a week and tells you when an update is ready.

## Dec 14, 2026 · The desktop shell comes back by itself

Gimbal OS b0e2770.

- **Noctalia restarts after a crash.** If the bar, dock and notifications
  ever vanish because Noctalia crashed, they come back on their own within
  a few seconds. Your open apps stay open.
- **A crash while the screen is locked keeps it locked.** The screen stays
  covered, and the password box comes back by itself.
- **Workspaces and apps you start from the dock behave as before.**
  Noctalia still finds Mango's workspaces, and apps installed in
  ~/.local/bin start from the launcher.

Log out and back in once after this update.

## Dec 13, 2026 · Tools for your agents (Gimbal Manager 0.56.0)

Gimbal OS 5df734d.

- **One tools address for every agent app.** AI & Agents → Tools gives
  OpenCode, Claude Code, Hermes and other apps one address on this
  computer for web search, reading pages and a private browser. Each app
  has How to add it, and Choose tools… picks what it may use.
- **Search and page reading on this computer first.** Install SearXNG
  (search) and Camofox (a private browser that reads pages) from the Tools
  section; Test checks each one. Tavily, Brave, Exa and Firecrawl work too,
  with your own keys, kept in the keyring.
- **Tools other apps already set up can be shared.** Tool servers found in
  your apps' settings (ArtCraft's, for one) show under Found on this
  computer, with Share with all apps.
- **Pages on this computer and your home network stay closed to tools.**
  A switch opens them, and asks for the administrator's password every
  time.
- **Fixed: Settings search no longer jumps back.** Opening one result and
  then another on the same page right after could scroll back to the
  first.
- **Fixed: an installer's menu is closed even when it's drawn in two
  pieces.** On a busy computer, a menu waiting for a key could be missed,
  and the install sat until the time limit.

## Dec 13, 2026 · Install reviews in plain words (Gimbal Manager 0.55.0)

Gimbal OS 126c228.

- **The install review says what each terminal setting does.** When an
  installer adds lines to your terminal's start-up files, each file says
  what it's for ("Each terminal window you open", "When you log in"), what
  the lines do ("Lets you type deno in a terminal"), and what you'd lose
  without them. The lines themselves are still there to read.
- **Lines Gimbal OS doesn't need aren't added.** Hermes Agent's installer,
  for one, adds a folder every Gimbal OS terminal already uses: the review
  says so in one sentence, and nothing is added.
- **Lines that are needed start ticked**, even if you don't have that file
  yet: Gimbal makes it with only its own lines, and Remove takes it away
  again.
- **"Tell the script this is" explains itself.** Gimbal OS shows the
  installer this computer as it is; Ubuntu lets Gimbal translate an
  installer that only supports Ubuntu. The review says when to pick
  Ubuntu, and the button reads "Run again as Ubuntu". When an installer
  itself says it doesn't support this system, the review quotes it and
  offers the Store's own version.
- **`gimbal install` with a script link opens the Store again** when Gimbal
  Manager wasn't already open.

## Dec 13, 2026 · Installers that build things (Gimbal Manager 0.54.0)

Gimbal OS ef092aa.

- **Store installers that build part of their app now work.** Some apps'
  installers compile a piece of themselves while installing (Hermes
  Agent's desktop app does). The Store's sandbox now has the building
  tools they need. They're there only for installers, not added to your
  own terminal.
- **When an installer fails, you can see why.** Gimbal keeps the
  installer's own log files beside its record of the run, and the "didn't
  finish" window shows the line where it went wrong.
- **The assistant can help with a failed install.** With Help with
  install scripts on (AI & Agents), the same window has **Ask the
  assistant**. It reads the end of the log and suggests one thing: another
  way to install the app, software to add for one more try (Gimbal checks
  each one), or that Gimbal can't fix it. Nothing installs until you review
  the new run.
- **Hold-for-accents no longer gets confused by test windows.** It, Gimbal
  Manager and screen mirroring now always talk to the desktop you're using.

## Dec 13, 2026 · The largest context that fits (Gimbal Manager 0.53.0)

Gimbal OS 584f487.

- **Local AI can measure the largest context a model fits on this
  computer.** In a model's row, **Find the largest size that fits…** loads
  it at bigger and bigger sizes and measures the memory each takes: the
  largest with the whole model on the graphics cards (full speed), and the
  largest at all (part of it in RAM, slower). **Thorough** also fills the
  context with text and checks answers still come back, with the speed at
  each length.
- **Your work comes first.** It runs only while no app is using a local
  model, stops at once when one is, and carries on after a quiet minute.
  It never runs on battery, and it keeps room free for your screens.
- **Nothing changes until you press Use this size.** Results are kept, and
  marked out of date when the engine, the graphics cards, the memory or the
  model changes.
- **Ollama models' context size can be set again.** It's set on the model
  in Ollama, so every app that uses it gets the same size, and **Use
  Ollama's own size** puts the original back.

## Dec 13, 2026 · One address for your local models (Gimbal Manager 0.52.0)

Gimbal OS bf35cb6.

- **Apps can use every model on this computer through one address**,
  `http://127.0.0.1:13300/v1`. Each model keeps a name that doesn't
  change, and the right program loads it when an app asks for it. One big
  model is loaded at a time, and switching waits for the answer in
  progress to finish.
- **Before a model loads, Gimbal checks it fits in memory**, keeping room
  free on the card that drives your screens. If it doesn't look like it
  fits, Gimbal says so with the numbers, and Local AI can load it anyway.
- **Local AI shows what's loaded** and how much memory it uses, with Load
  now, a default model, the context size per model, and Advanced settings:
  unload after a while unused, the room kept for the screens, and letting
  it slow down when the computer is busy.
- **It runs only while "Use AI and agents" is on** and there's at least one
  model. With it off, nothing of it runs.

## Dec 13, 2026 · The newest apps, or the steadiest (Gimbal Manager 0.51.0)

Gimbal OS f921da6.

- **Apps from the Store can be the most up-to-date version or the stable
  one.** Library's **When you install an app** says which you get:
  **I want the most up to date** (new versions within a week or so) or
  **I prefer stable releases** (only fixes until Gimbal OS's next big
  update). An app's page lets you pick for that app, and switch later.
- **The apps you already have stay as they are.** If newer versions are
  out, Library offers to switch them all at once; they update with your
  next Gimbal OS update.
- **An app whose newer version doesn't build keeps the one it has** for
  the week, and Library says so. The rest of the update goes ahead.
- **In a terminal**, `gimbal install NAME --latest` or `--stable` picks
  the version, and `gimbal list` shows which one each app follows.

## Dec 13, 2026 · Every model in one place (Gimbal Manager 0.50.0)

Gimbal OS 1eb0946.

- **AI & Agents is now a tab of its own**, after the Library. With it
  switched off, the tab shows only its switch and nothing else.
- **Local AI lists every model on every drive**: the ones Project
  Maya, Ollama, LM Studio, Strata, llama.cpp and vLLM know, and model
  files in any folder you add. Each row says the model's size, its drive,
  which programs can run it and whether one has it loaded now. Models on
  a drive that isn't plugged in stay listed, greyed out.
- **Remove…** shows every file it will delete, the drive and the space
  you get back before anything goes. Maya's models are removed by Maya
  itself, and Maya is stopped first only if it's running that model and
  not answering anything.
- **Programs that run models install from the same page**: Ollama and
  Maya, LM Studio, Strata from its developer's download, and the right
  llama.cpp for your graphics card.
- **Choosing a drive for models works the same everywhere.** Gimbal asks
  for the drive first, then the folder, and new folders are called
  Models. Your existing Maya folder is kept where it is.

## Dec 12, 2026 · Apps update themselves once a week (Gimbal Manager 0.49.0)

Gimbal OS a77c9a4.

- **Your apps update by themselves once a week.** From early Saturday,
  while the computer is plugged in and not in use, Flatpak apps install
  their updates on their own, with no password.
- **.deb and AppImage apps are downloaded and made ready.** Their updates
  are built overnight into your next Gimbal OS update, and **Update now**
  installs them together, with one password. When Gimbal OS itself has
  nothing new, Update now shows up just for them. One that doesn't build
  is left out and tried again the next week.
- **A switch next to each app in the Library** turns this off for that
  app, and **Update apps automatically** above the list turns it on or
  off for all of them. An app switched off is still checked, and its
  Update button still works.
- **Project Maya** keeps updating by itself on a computer where it was
  already set up. A new setup starts with its switch off, since its
  updates build new code from its developer.
- **Saturday's notification says what was updated**, what couldn't be
  and why (also on the app's row in the Library), and what's ready to
  install.
- Searching Settings for "automatic updates" opens the Library.

## Dec 12, 2026 · Noctalia, the login screen, Tailscale and Docker stay current

Gimbal OS 3637004.

- **Noctalia and the login screen get their new releases every week.** They
  draw the bar, the lock screen and the password dialogs, and the login screen
  takes your password, so their fixes matter. They now come from NixOS's
  newest builds instead of waiting for NixOS 26.11 to take them. Before each
  week's update, Gimbal checks that the login screen still logs you in, the
  lock screen still unlocks with your password (and not with a wrong one),
  the password dialog still works and Gimbal's bar tiles still load. A new
  release that fails waits until one passes.
- **Tailscale and Docker too**, if you turned them on in the Library: their
  security fixes no longer wait for NixOS 26.11.
- **Docker 29.10.1** (was 29.9.3). Docker restarts during this update, which
  stops running containers: start them again afterwards (containers set to
  restart come back by themselves).

## Dec 12, 2026 · Project Maya follows its latest release (Gimbal Manager 0.48.0)

Gimbal OS aa62a62.

- **Maya is no longer held at v1.2.11.** It follows its developer's
  published releases: a new setup gets the latest one, and `gimbal-maya
  update` brings it to the latest (only forward, never back to an older one).
- **A running Maya updates itself.** `gimbal-maya update` asks Maya to finish
  the answer it's writing, update, and start again on the new release. Gimbal
  never stops Maya to update it. A stopped Maya is updated in place and
  rebuilds its engine the next time it starts (a few minutes).
- Maya's own Update button in its dashboard keeps working; it and Gimbal now
  agree on the same latest release.
- `gimbal-maya status` says which release is installed and which is the
  latest; `gimbal-maya latest` prints the latest.
- **Maya's updates show in the Library.** Its row says "1.2.11 → 1.2.14"
  with the release's summary and an Update button, and Update all includes
  it.
- **If you don't press Update, the weekly quiet window installs it** (the
  same Saturday window as the other update checks), but only while Maya
  isn't answering anything. If it's busy, the window tries again later that
  week. The weekly notification tells you when Maya was updated.

## Dec 12, 2026 · Squeezed windows grow back

Gimbal OS 0be647e.

- **A window that got squeezed takes its space back.** If a half-screen
  window was pushed into a quarter by a window you snapped beside it, it
  grows back to the full half when that window closes, minimizes or moves
  away. Windows the auto-fill put into a quarter do the same.
- **A maximized window that shrank to make room maximizes again** once the
  windows beside it are gone.
- Quarters you snap yourself stay quarters, and while you're dragging a
  window nothing moves until you let go.
- Log out and back in after updating.

## Dec 12, 2026 · Gimbal Files 0.3.4

Gimbal OS a3914fc.

- **Logging out no longer counts as a crash.** If Gimbal Files was open when
  you logged out, the next time you opened it, it said it had closed
  unexpectedly and saved a crash record, even though nothing went wrong. Now
  it notes the logout in its log and starts normally. Real crashes are still
  recorded.

## Dec 12, 2026 · Maximized windows make room every time

Gimbal OS 5841836.

- **A maximized app now always shrinks into the free space when you snap
  another window beside it.** If you had snapped the app to one side before
  maximizing it, it used to stay maximized, with the new window simply snapped
  on top.
- Log out and back in after updating.

## Dec 12, 2026 · Snapped windows share the screen

Gimbal OS 1e13cef.

- **Snap a window and the others fill the rest of the screen.** In the
  traditional layout, when you drag a window into a half or a quarter, the
  other windows on that screen move into the space that's left: one other
  window takes the other half, two share it top and bottom. A maximized
  window shrinks into the free space too.
- **If there's no room left, a maximized window steps aside.** It goes to
  the dock and comes back by itself as soon as a spot frees up. Click it in
  the dock to bring it back maximized straight away.
- Dialogs and small fixed-size windows never move. To turn this off, add
  `traditional_auto_fill=0` to your Mango config.
- Log out and back in after updating.

## Dec 12, 2026 · Mango 0.19.14

Gimbal OS f7a058d.

- **The desktop's window manager moves to Mango 0.19.14,** the latest
  release, with your title bars, snapping and other Gimbal changes carried
  over. Mango's own fixes in this release include dragged windows always
  showing above everything while you drag, and a new option for windows that
  should always open maximized.
- **Gimbal's version of Mango now has its own name and page:
  [Gimbal Mango](https://github.com/Kcanady21/gimbal-mango).** It says plainly
  that it's a fork of Mango, what it changes, and that it couldn't exist
  without Mango.
- Log out and back in after updating.

## Dec 12, 2026 · Windows stay where you put them

Gimbal OS 6775ada.

- **Moving the mouse no longer pulls windows to the front.** On the way to
  a window you picked from the dock, the mouse can cross other windows.
  When the dock's label or any menu closed, the window you happened to be
  over jumped in front. Now windows only come forward when you click them,
  open them or switch to them.
- **A maximized window stays maximized when you open or pick another
  app.** The new or picked window simply comes to the front. In the tiling
  layouts a maximized window still steps aside if it would otherwise hide
  the window you picked.
- Log out and back in after updating.

## Dec 12, 2026 · A new window keeps focus

Gimbal OS 3ba01cd.

- **An app you just opened no longer loses focus to the window behind it.**
  If the mouse was resting on another window, such as a maximized browser,
  the slightest nudge used to hand focus back to that window and could
  bring it to the front. Now a window you open, switch to with the
  keyboard, or that asks for attention keeps focus until the pointer
  actually moves onto another window. Closing a window and nudging the
  mouse still focuses the window under the pointer, as before. Log out
  and back in after updating.

## Dec 12, 2026 · A smoother desktop, and Bluetooth audio that stays on

Gimbal OS 7ad82f1.

- **The desktop now draws ahead of heavy GPU work such as local AI
  models.** While a model read a long prompt on the graphics card your
  screens use, the desktop and videos could stutter. The desktop now gets
  the card first. Log out and back in after updating.
- **Bluetooth speakers and headphones now stay connected for 10 minutes of
  silence.** A paused video was enough for some speakers to go quiet until
  you reconnected them. Now a silent Bluetooth speaker or headset is left
  alone for 10 minutes before it rests.

## Dec 11, 2026 · Gimbal Manager 0.47.0

Gimbal OS 29e080a.

- **Install from the terminal: `gimbal install NAME`.** Any app or tool
  from NixOS's packages (uv, ripgrep, GIMP…), Gimbal's set-ups or Flathub,
  installed the same way the Store does it: it shows in the Library,
  updates with Gimbal OS and can be undone in History. It asks first;
  `-y` says yes. It also takes a .deb or an AppImage you downloaded, or
  its link.
- **`gimbal remove`, `gimbal search` and `gimbal list`** do what the
  Store and the Library do, from the terminal.
- **Try something without installing it: `gimbal try NAME`.** You get a
  terminal where it works until you type `exit`, and nothing is
  installed. `gimbal try NAME -- ARGS` runs it once.

## Dec 11, 2026 · Gimbal Manager 0.46.1

Gimbal OS e28e923.

- **A game controller no longer stops overnight updates.** Gimbal gets the
  next update ready at night only when the computer is plugged in. A
  connected controller, mouse or headset with its own battery made a
  desktop look like a laptop on battery, so it skipped. Now only the
  computer's own battery counts.

## Dec 10, 2026 · Gimbal Manager 0.46.0

Gimbal OS 2dfba4f.

- **Hermes Agent installs without getting stuck.** Its installer used to
  wait at the end for an answer you couldn't see. Now it finishes on its
  own, and Hermes asks its setup questions the first time you open it.
- **Hermes's desktop app, or just the terminal.** In the welcome's apps,
  Hermes has a choice: **Desktop app** (the default, opened from your apps
  like any other) or **Terminal only** (the `hermes` command). Building the
  desktop app takes a few minutes.
- **Stopping an installer is clear.** Stop asks first, and an install that
  didn't finish says "Nothing on your computer has changed." with just two
  buttons: **Don't install** or **Try again**. The welcome says the same.
- **Installer logs say where it stopped.** The saved log now keeps the
  questions the installer asked and your answers, and for a stopped
  install, what was still running.
- **Shorter install summaries.** The summary lists only the commands you'd
  type, with one line for the rest of the program's own helpers.

## Dec 10, 2026 · Gimbal Manager 0.45.0

Gimbal OS 1f87a90.

- **Updates check they'll fit first.** Before getting the next Gimbal OS
  ready overnight, or when you press Update now, Gimbal works out how much
  room this update needs and checks your drive has it. Before, it asked
  for a fixed 10 GB, which some updates outgrow.
- **Not enough room? Library says so** in plain words: how much the update
  needs and how much you have, with **Free up space…**, which opens
  Settings → Storage. The message goes away as soon as there's room. The
  Saturday reminder says so too.

## Dec 10, 2026 · Fingerprint first

Gimbal OS 6ba37e6.

- **Your fingerprint comes first** for `sudo` and when an app asks for
  your password: touch the reader and it's done. With no finger, the
  password prompt follows. Before, the password came first and you had to
  press Enter on an empty password to use your finger. The lock screen
  already took either one, and the login screen still needs your password
  (it unlocks your keyring).

## Dec 10, 2026 · Weekly updates

Gimbal OS 550b4e3.

- **NixOS 26.11.1731** (was 26.11 beta 392): the latest bug and security
  fixes for the whole system.
- New versions: **Linux 7.3.8** (was 7.3.6), **PipeWire 1.6.12** (was
  1.6.11).

## Dec 10, 2026 · Project Maya, Zen 1.26b and Gimbal Manager 0.44.0

Gimbal OS c146597.

- **Project Maya** is in the welcome and the Store. It runs very large
  language models on your own AMD graphics cards, with its own dashboard.
- **You choose where Maya's models go.** Before anything installs, Gimbal
  asks which drive should hold them. It lists each drive's speed and free
  space, and greys out drives that are too slow or too full. Maya's own
  setup then opens in a terminal with that folder filled in.
- **Move models…** on Maya's page in the Store moves the models to
  another drive later and updates Maya to match.
- **Zen 1.26b.** Zen was held at 1.24.3b. New spaces now stay when the
  tabs are on the right; before, a new space vanished the first time you
  switched away from it. Zen now comes from Zen's own Linux download and
  plays H.264 and AAC video with FFmpeg 9. Your profile, tabs and spaces
  carry over.

## Dec 10, 2026 · Gimbal OS

Gimbal OS 2816091.

- **Claude Desktop restarts into its new version.** After Claude updated,
  restarting it from inside the app (its Restart button, or the restart an
  update or setting asks for) brought back the old version, which then
  said an update was available again. A restart now opens the version
  that's installed. This works from the first restart after Claude has
  been opened fresh once on this update.

## Dec 10, 2026 · R that just works, and Gimbal Manager 0.43.0

Gimbal OS 7404ea0.

- **R installs packages as on any computer.** Tick R in the welcome or the
  Store. Then `install.packages()`, `pacman::p_load()`, remotes, devtools
  and renv work as written, and your scripts don't change between Gimbal
  OS, Ubuntu, macOS and Windows.
- **Ready-built when it can be, compiled when it must.** A package Gimbal
  has ready-built installs in seconds. Anything else is compiled, and the
  system libraries it needs (GDAL for sf, libxml2, Rust…) are added for
  you first: one question with the download size, no password. Scripts run
  with Rscript add them without asking.
- **When CRAN has a newer version** than the ready-built one, R asks which
  you want, once per package, and can remember "always the ready-built
  one" or "always the newest".
- **RStudio sets up R too.** Ticking RStudio ticks R. Gimbal asks where
  your R projects go (~/R-projects to start), and RStudio opens there.
- **RStudio uses Gimbal's R** after this update, even if you installed it
  before, so packages that need compiling install from RStudio too.
- **renv projects** get the libraries their packages need, and a package
  you add to a project also goes into your everyday R.
- **Plain R again:** `gimbalr::bridge_settings(bridge = FALSE)` in R makes
  `install.packages()` work exactly as R's own.

## Dec 10, 2026 · Gimbal Manager 0.42.0

Gimbal OS 6045444.

- **You choose remote desktop's sign-in.** Turning on remote desktop
  (Settings → Sharing, or the welcome) asks you to create a user name and
  password just for remote desktop. It isn't your login password. Gimbal
  no longer picks one for you, and never keeps a password in a file.
- **Changing it needs the admin password.** Settings → Sharing → Remote
  desktop sign-in → Change… asks for the admin password, then for the new
  user name and password. If Gimbal doesn't know the old one, remote
  desktop restarts and a device streaming at that moment is disconnected.
  Paired devices stay paired.
- **Pairing asks for the remote desktop password** when Gimbal doesn't
  know it. Tick "Remember in my keyring" to keep it there (it starts off).
- **If Gimbal picked your sign-in before,** Settings → Sharing says so.
  Click Choose… to make your own.

## Dec 10, 2026 · The exit-node icon

Gimbal OS e008d91.

- **Choose the exit-node icon.** The exit node's icon on the top bar can
  be changed in Noctalia's settings for that icon: one for while an exit
  node is on and one for while it's off (a ghost, for example).
- **On is coloured, off is grey.** The icon takes your theme's accent
  colour while an exit node is on, and turns grey while none is.

## Dec 10, 2026 · Gimbal Manager 0.41.0

Gimbal OS 3f81ae2.

- **Pick an exit node by country.** Settings → Network → Tailscale → Exit
  node now lists Mullvad's servers by region and country. Click a country
  and Gimbal times a few of its servers and uses the fastest one for you.
  You can still choose a single city.
- **The USA by state.** The USA opens its states instead of connecting
  straight away: pick a state for its fastest server, or "Fastest anywhere
  in the USA".
- **When the servers can't be timed,** Gimbal uses the city nearest you,
  judged from how quickly Tailscale's own relays answer. It never uses
  location services.
- **Your exit node on the top bar.** Turn on "Show on the top bar" under
  Tailscale for a globe on the bar: crossed out while no exit node is on.
  Click it to pick a country or state, or to turn the exit node off.

## Dec 10, 2026 · Gimbal Files 0.3.3

Gimbal OS 16464e2.

- **The administrator password prompt says what it's for.** When Gimbal
  Files needs your password to delete, take over or copy files that belong
  to another user, the prompt now says so in plain words instead of showing
  a long program path.

## Dec 10, 2026 · Gimbal Files 0.3.2

Gimbal OS b5205cd.

- **Administrator jobs ask for your password once.** Delete as Administrator,
  Make Mine and Copy as Administrator (offered when a big job hits files you
  aren't allowed to change) now ask once per job, instead of again every
  five minutes while they run.
- **…and finish in seconds.** A folder of 100,000 files is deleted, made
  yours or copied in about a second, where it could sit at "0 of 0" for many
  minutes before. Copies made as administrator belong to you.
- **You can see it counting.** While a big folder is being counted the bar
  says "Counting… 12,345 items", then shows the percentage, instead of
  "0 of 0".
- **Big folder jobs use more of the processor.** Looking through, deleting
  and changing the owner of large folders now uses up to half of the
  computer's cores. Copies still go one file at a time, which is what the
  drive is fastest at.

## Dec 10, 2026 · Gimbal Text 0.1.2

Gimbal OS 412865d.

- **Closing a document no longer crashes Gimbal Text.** With more than one
  document open, closing one with the ✕ on its title bar, Ctrl+W or Close in
  its menu made the whole app quit and left the document open. Now it just
  closes that document.

## Dec 10, 2026 · ArtCraft Launcher's agents setting

Gimbal OS 465151d.

- **ArtCraft Launcher shows its agents setting.** With ArtCraft Launcher
  installed, its Settings now include the page that lets apps such as Claude
  reach Wordcraft and the other Craft apps. ArtCraft ships that page hidden;
  Gimbal shows it. Its switch stays off until you turn it on.

## Dec 10, 2026 · Gimbal Files 0.3.1

Gimbal OS 89e54f4.

- **Word documents open in their app.** Double-clicking a .docx (or an
  .xlsx, .odt, .epub and similar) opened it like a folder full of odd files.
  Now it opens in its app, such as Wordcraft. To look inside one on purpose,
  right-click it and choose Browse Contents.
- **A percentage beside the progress bar.** Copies, moves, deletes and the
  rest show how far along they are, next to the bar.
- **Drive bars keep up.** The space bars in the sidebar update while a copy
  or move runs, when it finishes, and every 30 seconds, instead of only after
  reopening Gimbal Files.
- **Files you aren't allowed to touch are found first.** A big delete, move
  or copy now checks for files that belong to another user (such as root)
  before it starts, instead of failing partway through. Gimbal Files says
  which files and offers a way on: make them yours, copy or delete them as
  administrator (your password is asked for), or skip them. Nothing changes
  until you choose.
- **Errors name the file.** When something can't be read, the message says
  which file and who it belongs to, and it stays on the status line until you
  click it.

## Dec 10, 2026 · Gimbal Manager 0.40.5

Gimbal OS abb4b36.

- **Gimbal Manager's ✕ always closes it.** After closing Gimbal Manager
  and opening it again, the ✕ in its corner sometimes did nothing, and the
  window wouldn't close at all. Now it closes every time.
- **Opening Gimbal Manager opens Gimbal Manager.** While the welcome was
  running from login, opening Gimbal Manager could bring the welcome back
  instead. Now you get Gimbal Manager's own window.

## Dec 10, 2026 · Faster updates again

Gimbal OS 77d4fe7.

- **Gimbal's own apps download ready-made again.** Since early December,
  every update built Gimbal Files, Gimbal Text, Gimage, the session and the
  Mango desktop on your computer, which is slow, especially on a laptop.
  After this update they download like everything else. This update itself
  still builds them once.

## Dec 10, 2026 · Gimbal Files 0.3.0

Gimbal OS f810947.

- **Split view tiles have their own title bar.** Each tile is one outlined
  frame with its folder's name and a small ✕ along its top, like Gimbal
  Text, so tiles get a little more room. Middle-click a title bar to close
  that tab.
- **As many columns as you like.** Use the + beside a split, or Add Column
  on a tile's or a group's right-click menu. When the columns would get
  narrower than three files across, the split scrolls sideways instead.
- **Move tiles between columns** from a tile's right-click menu or with
  Ctrl+Alt+Shift and the arrow keys. Dropping a tile in the gap between two
  columns, or past the last one, makes a new column. Ctrl+Alt+Page Up and
  Page Down move between tiles.
- **Resize columns by dragging the line between them**; the columns after
  it move along. Double-click the line to make them equal again.
- **Choose the gap between tiles** in ☰ → View → Pane gap, from none to
  48 px. At 0 the tiles share one line. The new default is a little
  tighter than before.

## Dec 10, 2026 · Gimbal Manager 0.40.4

Gimbal OS 9b9318f.

- **One set of window buttons.** Opening a drive in Settings → Drives, or
  an earlier system in Settings → History, showed a second row of
  minimize, maximize and close buttons under the window's own. Now there's
  just the one row at the top.

## Dec 10, 2026 · Gimbal Manager 0.40.3

Gimbal OS f18147d.

- **Typing keeps up again with hold for accents on.** Letters like a, e
  and o used to appear only when you let go of the key, so typing felt a
  little behind. Now every letter appears as soon as you press it. Hold a
  key for its accents as before: the popup opens with the letter already
  typed, and picking an accent swaps it in.

## Dec 10, 2026 · Gimbal Manager 0.40.2

Gimbal OS 0effe2e.

- **Arranging screens is steadier.** In Settings → Displays, dragging a
  screen no longer makes the whole picture grow and shrink, and the screen
  snaps to the edges of your other screens as you move it, so it lands
  exactly where you see it.

## Dec 10, 2026 · Gimbal Manager 0.40.1

Gimbal OS df5c6b5.

- **Signing in to Tailscale works as expected.** In Settings → Network,
  Sign in… now brings your browser forward with Tailscale's sign-in page.
  Before, the page could open as a tab in a browser window you couldn't
  see, so the button seemed to do nothing.
- **The Tailscale switch says why it's off** while you're signed out:
  "Sign in to turn it on".

## Dec 10, 2026 · Gimbal OS

Gimbal OS 4d0f0c2.

- **Copying from the terminal works.** Terminal programs can now put text on
  the clipboard and read it back. For example, `gh auth login` copies its
  sign-in code for you, and Neovim's copy and paste reach other apps.
- **An app you update opens as the new version right away.** Apps installed
  from a .deb file, like Claude Desktop, sometimes reopened as the old
  version after an update until you logged out, and then said an update was
  available again. Now they always open the version that's installed.

## Dec 9, 2026 · Mango 0.19.13

Gimbal OS e4cc823.

- **Mango, the window manager, is updated** to its newest version, with all of
  Gimbal's own changes kept: title bars, window groups, the window menu, snap
  zones and the rest work as before.
- **Dragging a tiled window shows a live picture of it** under the pointer,
  so you can see what you're moving.
- **A window pulled out of a group no longer keeps an empty band** where the
  group's tabs were.
- **A window maximized by dragging it to the top of the screen** comes back
  fully on screen when you un-maximize it.

## Dec 9, 2026 · Gimbal Manager 0.40.0

Gimbal OS 6b4ae1c.

- **Search Settings.** A search box above the Settings list finds pages and
  the settings on them, in your own words too: "dark mode", "wallpaper",
  "resolution", "hostname". Pick a result and Gimbal Manager opens the page
  right at that setting and highlights it. Press Ctrl+F to start searching.
- **Settings your computer doesn't have aren't offered**, like battery
  settings on a desktop.

## Dec 9, 2026 · Gimbal Manager 0.39.2

Gimbal OS c934afe.

- **The Library shows apps while they install**, from the welcome and the
  Store, and keeps any that didn't install with the reason.
- **Starter apps in the Store**: "Pick apps to install" opens the welcome's
  list again any time. Search also finds the apps Gimbal installs its own
  way, like Hermes Agent and RStudio.
- **RStudio finds R** on its own now.
- **Install commands say which app they're for**, and every sandbox run
  keeps its output in a log file, so a failed install can be looked into.
- **Installed apps show their own icons** in the Library.

## Dec 9, 2026 · Gimbal Files 0.2.2

Gimbal OS 0047d11.

- **Copies survive the computer shutting off.** Gimbal Files writes each
  file under a hidden name and makes sure it's on the disk before it
  removes any original, in a move to another drive or a delete from one.
- **Resume after an interruption.** If Gimbal Files is closed by force or
  the computer shuts off during a copy, move or delete, it asks next time:
  Resume continues where it stopped, Clean Up removes the unfinished copies
  (never your originals).
- **Closing during a copy asks**, and Keep Running finishes it in the
  background with a notification. A normal shutdown waits for it briefly.
- **Full drives are explained**: a copy that won't fit asks first, and a
  drive that fills up is named. Delete on a trash folder explains what it
  is instead of failing.

## Dec 9, 2026 · Gimbal Manager 0.39.1

Gimbal OS 4c22e59.

- **Installing several apps at once is fixed.** When one app couldn't be
  installed, the apps tried after it were wrongly kept as installed, and
  every install after that failed. Now only the apps that really went in
  are kept, and the message names the one that didn't and why.
- **When an install stops**, Gimbal says what stopped it (for example an
  app that's no longer allowed or doesn't build), also when it's an app you
  already have.
- **Discord, Lutris, Dropbox, Exodus and RustDesk** install as NixOS apps
  (they needed extra parts allowed).
- **RStudio** now comes from Posit's own `.deb`, and **Zotero** from
  Flathub: this Gimbal OS version's NixOS builds of both are broken.
- **One Trash.** In Gimbal Files, Delete on any drive puts things in
  the Trash on your main drive, so deleting on a second drive frees its
  space. If the main drive hasn't room, Gimbal Files asks before deleting
  permanently. Moving files to another drive no longer leaves a copy in the
  Trash. Delete also works in your `.cache` folder again.
- **Monitor brightness works again** on desktop monitors: the brightness
  keys and the Control Center's slider set it over the monitor's own
  connection (DDC/CI). It starts working after you log out and back in.

## Dec 8, 2026 · Gimbal Manager 0.39.0

Gimbal OS 5a0ed30.

- **ArtCraft Launcher works as it does on Ubuntu.** Its Install, Update and
  Uninstall buttons, and its own updates, go through Gimbal: one password,
  one system rebuild each, and History says "ArtCraft Launcher installed
  PhotoCraft 0.24.3". Its AI agents setting connects Claude, Cursor and
  other AI apps to the Craft apps as usual.
- **The Library** marks the apps ArtCraft Launcher looks after ("Updated by
  ArtCraft Launcher"). Gimbal still offers their updates there, in case the
  launcher isn't running, but leaves them out of the weekly notification.
- **Plasticity** and the Craft apps get Gimbal's own update check for
  `.deb` apps.

## Dec 8, 2026 · Gimbal Manager 0.38.0

Gimbal OS 60974c3.

- **A welcome at every login**, until you turn off "Show at every login" at
  its bottom. The first time, it walks you through getting online, bringing
  files from another computer, a few choices, some apps and a short tour.
  After that it opens on a page with a button for each part.
- **Starter apps:** tick the apps you want and they install together, with
  one password and one system rebuild. That includes Steam, Discord,
  ONLYOFFICE, Claude, OpenCode, Tailscale, Moonlight, Syncthing and about 50
  more.
- **What's new** (this page) is in Settings → About, beside the Gimbal OS
  version.
- New setups for **LACT** (graphics card control) and **Syncthing** (its
  ports open on home networks only).

## Dec 8, 2026 · Gimbal Manager 0.37.2

Gimbal OS 20817bf.

- **Gimbal Layouts** on the bar replaces Mango Layouts. It shows this
  workspace's layout, switches it with Gimbal Manager's names, and "Change
  the default layout…" (or a right click) opens Settings → Appearance →
  Windows.
- **Fewer extra launchers:** Htop, Disk Usage Analyzer and Manage Printing
  are gone from the app list (the programs are still there), and the second
  "Displays" and Print Settings are gone too.
- The old Mango Displays plugin is removed; Settings → Displays does its
  job.

## Dec 8, 2026 · Gimbal Manager 0.37.1

Gimbal OS 6965842.

- A change whose switch hiccupped after it was already in place is kept,
  with a note, instead of being undone.
- Two rare "already making a change" and "Text file busy" errors are fixed.

## Dec 8, 2026 · Gimbal Manager 0.37.0

Gimbal OS 10091eb.

- **Settings → Graphics & gaming:** each graphics card with live readings
  (busy, memory, temperature, power, fan), its drivers and what its hardware
  video can play and record.
- **Switch cards…** moves the desktop to the card your screens are plugged
  into, without restarting the computer or logging out (your apps close).
- Switches for **GameMode**, the **MangoHud** overlay in Steam,
  **GE-Proton**, **Gamescope** and **Steam at the login screen**.

## Dec 8, 2026 · Gimbal Manager 0.36.0

Gimbal OS 08a5bda.

- The boot menu names earlier systems by when and what changed ("Dec 8
  08:25 · Set up Mullvad VPN") instead of "Generation 343".

## Dec 8, 2026 · Gimbal Manager 0.35.0

Gimbal OS 4bab494.

- **Settings → Firewall:** what's open on this network, ports you open
  yourself, presets for KDE Connect, LocalSend, Syncthing and more, and
  **home networks** where more can be open than elsewhere.
- Gimbal OS moves to firewalld.

## Dec 8, 2026 · Gimbal Manager 0.34.0

Gimbal OS d665b85.

- Flatpak apps follow your Noctalia colours, light and dark (a switch in
  Settings → Appearance).
- An app asking to run in the background isn't asked about while its window
  is open.

## Dec 7, 2026 · Gimbal Manager 0.33.0

Gimbal OS e174fc2.

- **Settings → Export & restore:** export your files, settings and apps to a
  drive (with an optional password), and restore them here, or from another
  computer's home folder.

## Dec 7, 2026 · Gimbal Manager 0.32.0

Gimbal OS 2a0134b.

- Apps that ask to keep running in the background get a notification with
  **Let it run** or **Stop it**.

## Dec 7, 2026 · Gimbal Manager 0.31.0

Gimbal OS 86bf04f.

- **Windows** in Settings → Appearance: borders, rounded corners, gaps
  (each side, if you like), see-through windows and the default layout,
  with a live preview.

## Dec 7, 2026 · Gimbal Manager 0.30.0

Gimbal OS d493580.

- **Settings → Sharing:** remote login, shared folders, and remote desktop
  with Sunshine and its pairing PINs.

## Dec 7, 2026 · Gimbal Manager 0.29.0

Gimbal OS 9800dbd.

- **Settings → Appearance:** fonts (and adding your own), the pointer and
  the title-bar buttons. Adwaita Sans and Mono are the default fonts.

## Dec 7, 2026 · Gimbal Manager 0.28.0

Gimbal OS dc4c38c.

- **Settings → Startup apps:** what starts when you log in, with switches
  and "Start later".

## Dec 7, 2026 · Gimbal Manager 0.27.0

Gimbal OS 0b24c15.

- **Settings → Privacy:** sandboxed apps' permissions, recent-files
  history, the Trash cleanup and location.

## Dec 7, 2026 · Gimbal Manager 0.26.0

Gimbal OS 3d216e9.

- **Settings → Accessibility:** text size, high contrast, pointer size,
  less animation, and **shake to find** the pointer.

## Dec 7, 2026 · Gimbal Manager 0.25.0

Gimbal OS 485f81b.

- **Settings → Storage:** what fills the drive, and freeing space from
  earlier systems, caches, the Trash, downloads and snapshots.

## Dec 7, 2026 · Gimbal Manager 0.24.0

Gimbal OS 5aecc11.

- **Settings → About:** this computer in plain words, Copy details, and
  firmware updates.

## Dec 7, 2026 · Gimbal Manager 0.23.0

Gimbal OS 0561fd2.

- **Settings → Default apps:** which app opens web pages, email, PDFs,
  pictures, music, video and more.

## Dec 6, 2026 · Gimbal Manager 0.22.0

Gimbal OS ecc213d.

- **Settings → Printers:** printers, ink, the queue, a test page and adding
  a printer; USB printers work like network ones.

## Dec 6, 2026 · Gimbal Manager 0.21.0

Gimbal OS df9d657.

- **Settings → Time & language:** time zone (automatic or picked),
  language and formats, and the computer's name.

## Dec 6, 2026 · Gimbal Manager 0.20.0

Gimbal OS bb22fa6.

- **Settings → Users:** your name, picture, password and fingerprints, and
  other people on this computer.

## Dec 6, 2026 · Gimbal Manager 0.19.0

Gimbal OS 2f5c7a9.

- **Settings → Network:** wired connections, VPNs (WireGuard, OpenVPN,
  IPsec, OpenConnect), IP settings and Tailscale's exit nodes.

## Dec 6, 2026 · Gimbal Manager 0.18.0

Gimbal OS 3fa7f4f.

- **Settings → Power:** power modes, the battery's charge limit, and what
  the lid and power button do.

## Dec 6, 2026 · Gimbal Manager 0.17.0

Gimbal OS 5448fb0.

- **Settings → Mouse & touchpad**, with each mouse's own settings, swipes
  and Try it.

## Dec 6, 2026 · Gimbal Manager 0.16.0

Gimbal OS 0bbc7e6.

- **Settings → Keyboard:** layouts, key repeat and special keys.
- **Keyboard shortcuts:** every shortcut in words, easy to change (Super+/
  opens them).
- **Hold a key for accents** (é, ñ, ü…).

## Dec 6, 2026 · Gimbal Manager 0.15.0

Gimbal OS d07cda2.

- **Settings → Bluetooth:** pairing, devices and their batteries.

## Dec 6, 2026 · Gimbal Manager 0.14.0

Gimbal OS 5e699d6.

- **Settings → Sound:** outputs, inputs with a level meter, each app's
  volume, and louder than 100 % if you want it.

## Dec 6, 2026 · Gimbal Manager 0.13.0

Gimbal OS df196ac.

- **Settings → Drives:** other drives mounted at start, encrypted ones
  included.

## Dec 6, 2026 · Gimbal Manager 0.12.0

Gimbal OS 5784ef6.

- **Settings → History:** go back to any earlier system, and see what
  changed and when.

## Dec 5, 2026 · Gimbal Manager 0.11.0

Gimbal OS ff35c13.

- **Settings → Displays:** arrange screens, resolution, refresh rate,
  scale and mirroring, with a Displays button on the bar.

## Dec 5, 2026 · Gimbal Manager 0.10.0

Gimbal OS 1ae60e5.

- Install commands that ask questions or run `sudo bash` work through
  Gimbal; Ollama gets its own setup.

## Dec 5, 2026 · Gimbal Manager 0.9.0 and 0.9.1

Gimbal OS 444727c.

- Gimbal remembers your answers for install-script lines it had to ask
  about, and handles more real install scripts.

## Dec 5, 2026 · Gimbal Manager 0.8.0

Gimbal OS 357bc5a.

- Smarter `.deb` imports, and setups for Mullvad VPN, TeamViewer and Proton
  VPN.

## Dec 5, 2026 · Gimbal Manager 0.7.0

Gimbal OS a93e702.

- **Settings → AI & Agents:** every AI helper in one place, all off unless
  you turn them on.

## Dec 5, 2026 · Gimbal Manager 0.6.0

Gimbal OS 807e6c4.

- System updates through Gimbal Manager, prepared at night, with a
  Saturday notification. The **Store** and **Library** tabs.

## Dec 5, 2026 · Gimbal Manager 0.5.0 and 0.5.1

Gimbal OS 922da51.

- One page per app, and update checks for apps installed from `.deb`
  files.

## Dec 4, 2026 · Gimbal Manager 0.4.0 and 0.4.1

Gimbal OS 8934347.

- Flatpaks in the same search as everything else, and Steam set up the
  NixOS way.

## Dec 4, 2026 · Gimbal Manager 0.3.1 and 0.3.2

Gimbal OS 0e9444b.

- AppImages install like any other app. Home snapshots that survive a bad
  day. Minimize, maximize and close on every window.

## Dec 3, 2026 · Gimbal Manager 0.1.0 to 0.3.0

Gimbal OS 25f522b.

- **Gimbal Manager** arrives: Settings with Wi-Fi (and school eduroam),
  the Apps tab, `.deb` files and install commands, and a short `gimbal`
  command for updates.

## Dec 2, 2026 · The first Gimbal OS

Gimbal OS 4e96434.

- The desktop: Mango, Noctalia, Gimbal Files, Gimbal Text, Gimage and the
  everyday GNOME tools, a live USB with the graphical installer, and quiet
  boots.
