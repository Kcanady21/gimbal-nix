{ config, pkgs, ... }:
let
  # Placeholder wallpaper shared with the boot menu (base.nix).
  wallpaper = import ./wallpaper.nix { inherit pkgs; };
  plugins = pkgs.applyPatches {
    name = "gimbal-noctalia-plugins";
    src = ./noctalia/plugins;
    patches = [ ./noctalia/mango-displays-monitor-identity.patch ];
  };
in
{
  programs.noctalia.enable = true;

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
  home-manager.users.${config.gimbal.user} = { config, ... }: {
    # No gtk.iconTheme needed: GTK finds Adwaita through XDG_DATA_DIRS once
    # the package is in systemPackages (home-manager's gtk module is disabled
    # here, so gtk.iconTheme would be inert without gtk.enable = true).
    xdg.configFile."noctalia/gimbal.toml".text = builtins.readFile ./noctalia/gimbal.toml + ''

      [[plugins.source]]
      name = "gimbal"
      kind = "path"
      location = "${plugins}"

      [wallpaper.default]
      path = "${wallpaper}"
    '';

    home.file."${config.xdg.stateHome}/noctalia/.setup-complete".text = "";
  };
}
