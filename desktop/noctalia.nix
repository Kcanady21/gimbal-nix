{ config, lib, pkgs, ... }:
let
  # Placeholder wallpaper shared with the boot menu (base.nix).
  wallpaper = import ./wallpaper.nix { inherit pkgs; };
  # Gimbal's own Noctalia plugins (Gimbal Displays, Gimbal Layouts, Gimbal
  # Exit Node, M35: turned on from Gimbal Manager, not by default). The
  # Mango Displays and Mango Layouts forks left in Handoff 14: Gimbal
  # Manager's Displays and Windows settings replaced them. Each folder is
  # named after its id's second half (gimbal/workspaces: workspaces):
  # Noctalia looks there when a plugin is turned on.
  plugins = builtins.path { path = ./noctalia/plugins; name = "gimbal-noctalia-plugins"; };
  # The installer USB's live desktop (gimbal.live) never locks or suspends
  # on its own: someone may be reading or waiting for an install.
  idleSettings = text:
    if !config.gimbal.live then text
    else builtins.replaceStrings
      (map (b: "[idle.behavior.${b}]\naction = \"${actionOf b}\"\nenabled = true") behaviors)
      (map (b: "[idle.behavior.${b}]\naction = \"${actionOf b}\"\nenabled = false") behaviors)
      text;
  behaviors = [ "lock" "screen-off" "lock-and-suspend" ];
  # The live USB's dock starts with "Install Gimbal OS".
  liveDock = text:
    if !config.gimbal.live then text
    else builtins.replaceStrings [ "pinned = [\"zen\"" ]
      [ "pinned = [\"io.github.kcanady21.GimbalInstaller\", \"zen\"" ] text;
  actionOf = b: { lock = "lock"; screen-off = "screen_off"; lock-and-suspend = "lock_and_suspend"; }.${b};
  # HANDOFF-23: after a crash while the screen is locked, Mango keeps the
  # session locked (black, no window contents) and accepts a new lock, but
  # a fresh Noctalia doesn't know the session was locked and would leave
  # the person on a black screen with no password prompt. Noctalia tells
  # logind when it locks (LockedHint) and nothing clears that when it
  # dies, so: if the hint says locked, ask the new Noctalia to lock as soon
  # as it answers (its IPC starts after its outputs and lock screen are
  # ready). Never fails the unit: at worst the screen stays locked.
  relock = pkgs.writeShellApplication {
    name = "noctalia-relock";
    runtimeInputs = [ pkgs.coreutils pkgs.systemd config.programs.noctalia.package ];
    text = ''
      id=''${XDG_SESSION_ID:-}
      [ -n "$id" ] || exit 0
      [ "$(loginctl show-session "$id" -p LockedHint --value 2>/dev/null)" = yes ] || exit 0
      for _ in $(seq 100); do
        if noctalia msg session lock >/dev/null 2>&1; then
          echo "the session was locked: the restarted Noctalia locked it again"
          exit 0
        fi
        sleep 0.2
      done
      echo "the session is locked but the restarted Noctalia didn't answer" >&2
    '';
  };
in
{
  programs.noctalia.enable = true;

  # HANDOFF-23 (Kyle, Dec 13): "It's a core to the DE if it crashes it
  # should be restarted." NixOS's own user service for Noctalia, started by
  # graphical-session.target (gimbal-session starts that only after it has
  # put the session's environment, Mango's socket included, into the user
  # manager) and stopped with it at logout. Mango's config no longer starts
  # it, so exactly one copy runs.
  programs.noctalia.systemd.enable = true;
  systemd.user.services.noctalia = {
    # Restart=on-failure (the module's): a crash or an error exit restarts
    # it; a clean exit or a stop (logout) doesn't. Back in about a second.
    # At most 5 starts a minute: a few crashes in a row still recover, a
    # release that crashes at every start stops trying instead of looping
    # (the next login tries again).
    unitConfig = {
      StartLimitIntervalSec = 60;
      StartLimitBurst = 5;
    };
    # Mango sets this for everything it starts (main.c); the apps
    # Noctalia's launcher and dock start inherit Noctalia's environment.
    # Java's toolkit draws blank grey windows on Xwayland without it.
    environment._JAVA_AWT_WM_NONREPARENTING = "1";
    serviceConfig = {
      RestartSec = 1;
      ExecStartPost = "-${lib.getExe relock}";
    };
  };

  # The login screen and an automatic login start only after udev has
  # finished setting up the devices found at boot (at most 30 s). On a
  # computer with several graphics cards, some were still loading when
  # greetd started: Mango found no card it could use and quit, so the live
  # USB's automatic login ended at the login screen (Kyle's desktop, three
  # AMD GPUs, Dec 9, 2026; the cards were all ready a second later).
  systemd.services.greetd.serviceConfig.ExecStartPre = [
    "-${pkgs.systemd}/bin/udevadm settle --timeout=30"
  ];

  services.displayManager.noctalia-greeter = {
    enable = true;
    settings = {
      session.default = "gimbal";
      user.default = config.gimbal.user;
      keyboard = {
        inherit (config.services.xserver.xkb) layout variant;
        numlock = false;
      };
    };
  };

  environment.systemPackages = [
    pkgs.adw-gtk3
    # Handoff 04 P1 / Handoff 05 N8: the VM had only hicolor and locolor, so
    # GTK apps showed broken-icon placeholders. Ship Adwaita icons too.
    pkgs.adwaita-icon-theme
    # `gsettings`, which Noctalia's GTK template (templates/gtk/apply.sh)
    # uses to set adw-gtk3 or adw-gtk3-dark. Without it, or `dconf`, the
    # script only writes noctalia.css and logs "No gsettings or dconf found".
    pkgs.glib.bin
    # External monitors' brightness: Noctalia runs `ddcutil` when
    # [brightness] enable_ddcutil is on (gimbal.toml); base.nix gives the
    # user /dev/i2c-* (hardware.i2c). Kyle's desktop, Dec 9.
    pkgs.ddcutil
  ];

  # Noctalia's GTK theming on by default (Kyle, Dec 2). The [theme.templates]
  # gtk3/gtk4 ids in gimbal.toml write ~/.config/gtk-{3,4}.0/noctalia.css, the
  # colours GTK apps (Gimbal Files, Gimbal Text, Gimage...) follow live. The
  # light/dark preference and the GTK 3 theme name live in GSettings, so:
  # dconf stores them (and supplies the GIO module), and the interface schema
  # lets `gsettings` and the GTK portal read org.gnome.desktop.interface,
  # which libadwaita apps follow through the portal's color-scheme.
  programs.dconf.enable = true;
  environment.sessionVariables.XDG_DATA_DIRS = [
    "${pkgs.gsettings-desktop-schemas}/share/gsettings-schemas/${pkgs.gsettings-desktop-schemas.name}"
  ];
  # Every person's desktop, not only the installer's user: each person in
  # users.json gets a home-manager user (users.nix, M11), and these modules
  # apply to every home-manager user.
  home-manager.sharedModules = [ ({ config, ... }: {
    # No gtk.iconTheme needed: GTK finds Adwaita through XDG_DATA_DIRS once
    # the package is in systemPackages (home-manager's gtk module is disabled
    # here, so gtk.iconTheme would be inert without gtk.enable = true).
    xdg.configFile."noctalia/gimbal.toml".text = liveDock (idleSettings (builtins.readFile ./noctalia/gimbal.toml)) + ''

      # Listing any source replaces Noctalia's built-in list (config_service.cpp
      # keeps defaultPluginSources() only when no [[plugins.source]] is set), so
      # name its official and community sources too, or the plugin store shows
      # only Gimbal's own. Later sources win when two offer the same plugin.
      [[plugins.source]]
      name = "official"
      kind = "git"
      location = "https://github.com/noctalia-dev/official-plugins"

      [[plugins.source]]
      name = "community"
      kind = "git"
      location = "https://github.com/noctalia-dev/community-plugins"

      [[plugins.source]]
      name = "gimbal"
      kind = "path"
      location = "${plugins}"

      [wallpaper.default]
      path = "${wallpaper}"
    '';

    home.file."${config.xdg.stateHome}/noctalia/.setup-complete".text = "";
  }) ];
}
