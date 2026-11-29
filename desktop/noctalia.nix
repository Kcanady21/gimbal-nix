{ config, pkgs, ... }:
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
  ];
  home-manager.users.${config.gimbal.user} = { config, ... }: {
    # Pin the icon theme as well, so GTK does not depend on XDG_DATA_DIRS
    # ordering to find it.
    gtk.iconTheme = {
      package = pkgs.adwaita-icon-theme;
      name = "Adwaita";
    };

    xdg.configFile."noctalia/gimbal.toml".text = builtins.readFile ./noctalia/gimbal.toml + ''

      [wallpaper.default]
      path = "${./noctalia/wallhaven-9oe8yd.jpg}"
    '';

    home.file."${config.xdg.stateHome}/noctalia/.setup-complete".text = "";
  };
}
