{ config, pkgs, lib, ... }:
let
  mangoPackage = config.programs.mango.package;
  # For `gimbal-manager --apply-shortcuts` (M6b); the gimbald module carries
  # the package on the live ISO too.
  gimbalManager = config.services.gimbald.package;
  keyboard = config.gimbal.keyboard;
  # Keep the layout in one place: keyboard.nix owns it, Mango reads it here.
  xkbRules =
    "xkb_rules_layout=${keyboard.layout}\n"
    + lib.optionalString (keyboard.variant != "") "xkb_rules_variant=${keyboard.variant}\n";
  mangoConfig = lib.replaceStrings [ "#KEYBOARD_LAYOUT#" ] [ xkbRules ]
    (builtins.readFile ./mango/config.conf)
    # The live USB: Gimbal Installer writes the layout chosen on its Keyboard
    # page here. Mango reloads its config whenever one of its files changes
    # (the display plugin's monitors.conf, Noctalia's colours), and a reload
    # goes back to the layout above, so the choice has to live in a file.
    # Sourced last, so it wins.
    + lib.optionalString config.gimbal.live ''

      source_optional=~/.config/mango/live-keyboard.conf
    ''
    # Installed systems: Gimbal Manager's Settings → Keyboard (M6) writes the
    # desktop's layouts, switch key, repeat and special keys here, and
    # Settings → Mouse & touchpad (M8) the pointer settings, and Settings →
    # Accessibility (M17) the pointer size, animations and shake to find,
    # and Settings → Appearance (M20) the pointer style.
    # Sourced last, so they win; Mango reloads when they change and
    # re-applies the pointer settings to connected devices.
    + lib.optionalString (!config.gimbal.live) ''

      source_optional=~/.config/mango/keyboard.conf
      source_optional=~/.config/mango/pointer.conf
      source_optional=~/.config/mango/accessibility.conf
      source_optional=~/.config/mango/appearance.conf
    ''
    # Settings → Power's "Show the power menu" (M9, power.nix): logind
    # ignores the power button then, and Mango opens Noctalia's power menu.
    # Only then: logind doesn't grab the key, so with any other choice the
    # menu would open as well.
    + lib.optionalString (config.gimbal.power.powerKey == "menu") ''

      bind=NONE,XF86PowerOff,spawn,noctalia msg panel-toggle session
    '';
in
{
  programs.mango.enable = true;
  # R5: Gimbal is the only greeter entry. The fork's nixos-modules.nix adds
  # mango.desktop to sessionPackages when this is true; gimbal-session's own
  # in-session fallback (design section 7.2) is the safety net instead. The
  # package, portals and mango portal config below all stay.
  programs.mango.addLoginEntry = false;
  # The fork module supplies the GTK and wlr portals, with wlr selected for ScreenCast.
  services.pipewire = {
    enable = true;
    wireplumber.enable = true;
  };

  environment.systemPackages = with pkgs; [
    ghostty
    jq
    libnotify
    mission-center
    python3
    # No wdisplays (Handoff 14): only the Mango Displays plugin used it;
    # Settings → Displays arranges screens.
    # wl-copy / wl-paste: terminal programs (gh, Neovim, git helpers) use
    # them to reach the clipboard on Wayland.
    wl-clipboard
    wl-mirror
    wlr-randr
  ];

  # Every person's desktop, not only the installer's user: each person in
  # users.json gets a home-manager user (users.nix, M11), and these modules
  # apply to every home-manager user.
  home-manager.sharedModules = [ ({ config, lib, ... }: {
    wayland.windowManager.mango = {
      enable = true;
      package = mangoPackage;
      systemd.enable = false;
      extraConfig = mangoConfig;
    };

    # Gimbal's default shortcuts, read by Gimbal Manager (M6b); Mango reads
    # shortcuts.conf, written from them with the user's changes.
    xdg.configFile."mango/default-shortcuts.conf".source = ./mango/default-shortcuts.conf;

    # After each switch: shortcuts.conf again from the (maybe new) defaults
    # and the user's changes, so new shortcuts arrive and changes stay. If
    # Gimbal Manager can't, the defaults are used as they are: Mango must
    # never be left without shortcuts.
    home.activation.gimbalShortcuts = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
      shortcuts="${config.xdg.configHome}/mango/shortcuts.conf"
      if ! run ${gimbalManager}/bin/gimbal-manager --apply-shortcuts; then
        run ${pkgs.coreutils}/bin/install -m 0644 ${./mango/default-shortcuts.conf} "$shortcuts"
      fi
    '';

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

    # Ghostty loads config.ghostty after config. Seed only the earlier file so
    # an existing config.ghostty keeps its contents and overrides these defaults.
    home.activation.seedGhosttyConfig = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
      ghosttyConfig="${config.xdg.configHome}/ghostty/config"
      if [[ ! -e "$ghosttyConfig" && ! -L "$ghosttyConfig" ]]; then
        run ${pkgs.coreutils}/bin/install -D -m 0644 ${./ghostty/config} "$ghosttyConfig"
      fi
    '';
  }) ];
}
