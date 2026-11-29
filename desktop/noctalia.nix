{ config, pkgs, ... }:
{
  programs.noctalia.enable = true;

  services.displayManager.noctalia-greeter = {
    enable = true;
    settings = {
      session.default = "mango";
      user.default = config.gimbal.user;
      keyboard = {
        inherit (config.services.xserver.xkb) layout variant;
        numlock = false;
      };
    };
  };

  environment.systemPackages = [ pkgs.adw-gtk3 ];
  home-manager.users.${config.gimbal.user} = { config, ... }: {
    xdg.configFile."noctalia/gimbal.toml".text = builtins.readFile ./noctalia/gimbal.toml + ''

      [wallpaper.default]
      path = "${./noctalia/wallhaven-9oe8yd.jpg}"
    '';

    home.file."${config.xdg.stateHome}/noctalia/.setup-complete".text = "";
  };
}
