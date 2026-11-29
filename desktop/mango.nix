{ config, lib, pkgs, ... }:
let
  mango = lib.getExe config.programs.mango.package;
in
{
  programs.mango.enable = true;
  # The fork module supplies the GTK and wlr portals, with wlr selected for ScreenCast.
  services.pipewire = {
    enable = true;
    wireplumber.enable = true;
  };

  environment.systemPackages = with pkgs; [
    ghostty
    libnotify
    python3
  ];

  # Seed writable guest defaults so Mango and Noctalia can update their config.
  systemd.tmpfiles.rules = [
    "d /home/kyle/.config 0700 kyle users -"
    "d /home/kyle/.config/mango 0755 kyle users -"
    "d /home/kyle/.config/mango/scripts 0755 kyle users -"
    "C /home/kyle/.config/mango/config.conf 0644 kyle users - ${./mango/config.conf}"
    "C /home/kyle/.config/mango/monitors.conf 0644 kyle users - ${./mango/monitors.conf}"
    "C /home/kyle/.config/mango/noctalia.conf 0644 kyle users - ${./mango/noctalia.conf}"
    "C /home/kyle/.config/mango/scripts/switch-layout.sh 0755 kyle users - ${./mango/scripts/switch-layout.sh}"
  ];

  # Start the VM desktop directly for the compositor bring-up in H1.
  services.greetd = {
    enable = true;
    useTextGreeter = true;
    settings = {
      initial_session = {
        command = mango;
        user = "kyle";
      };
      default_session.command = "${pkgs.greetd}/bin/agreety --cmd ${mango}";
    };
  };
}
