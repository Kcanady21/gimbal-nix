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
