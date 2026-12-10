{ config, pkgs, ... }:
let
  # Placeholder wallpaper shared with the boot menu (base.nix).
  wallpaper = import ./wallpaper.nix { inherit pkgs; };
  # Gimbal's own Noctalia plugins (Gimbal Displays, Gimbal Layouts, Gimbal
  # Exit Node, M35: turned on from Gimbal Manager, not by default). The
  # Mango Displays and Mango Layouts forks left in Handoff 14: Gimbal
  # Manager's Displays and Windows settings replaced them.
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
in
{
  programs.noctalia.enable = true;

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
