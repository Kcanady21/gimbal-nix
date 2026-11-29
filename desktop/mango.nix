{ config, pkgs, ... }:
let
  mangoPackage = config.programs.mango.package;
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
    mission-center
    python3
  ];

  home-manager.users.${config.gimbal.user} = { config, lib, ... }: {
    wayland.windowManager.mango = {
      enable = true;
      package = mangoPackage;
      systemd.enable = false;
      extraConfig = builtins.readFile ./mango/config.conf;
    };

    xdg.configFile."mango/scripts/switch-layout.sh" = {
      source = ./mango/scripts/switch-layout.sh;
      executable = true;
    };

    # Give the first session a palette. Noctalia owns the writable copy thereafter.
    home.activation.seedMangoPalette = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
      palette="${config.xdg.configHome}/mango/noctalia.conf"
      if [[ ! -e "$palette" && ! -L "$palette" ]]; then
        run ${pkgs.coreutils}/bin/install -m 0644 ${./mango/noctalia.conf} "$palette"
      fi
    '';
  };
}
