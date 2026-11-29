{ config, pkgs, ... }:
{
  programs.noctalia.enable = true;

  services.displayManager.noctalia-greeter = {
    enable = true;
    settings = {
      session.default = "mango";
      user.default = "kyle";
      keyboard = {
        inherit (config.services.xserver.xkb) layout variant;
        numlock = false;
      };
    };
  };

  environment.systemPackages = [ pkgs.adw-gtk3 ];
  systemd.tmpfiles.rules = [
    "d /home/kyle/.config/noctalia 0755 kyle users -"
    "C /home/kyle/.config/noctalia/gimbal.toml 0644 kyle users - ${./noctalia/gimbal.toml}"
  ];
}
