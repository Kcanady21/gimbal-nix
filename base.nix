# Settings shared by the test VM and installed systems.
{ config, lib, pkgs, ... }:
let
  # Placeholder wallpaper shared with the desktop (desktop/noctalia.nix).
  wallpaper = import ./desktop/wallpaper.nix { inherit pkgs; };
in
{
  imports = [ ./kernel ./keyboard.nix ./timezone.nix ./cache.nix ./profile.nix ./boot-splash.nix ./gimbal-command.nix ];
  nix.settings.experimental-features = [ "nix-command" "flakes" ];

  # Handoff 08 B3: Limine replaces systemd-boot on installed systems and the VM.
  #
  # The ESP is 1 GiB. Each generation copies its own kernel (~15 MB) and
  # initrd (~30 MB) to /boot; a generation reuses an older file when its
  # kernel or initrd is unchanged. Worst case is every kept generation with a
  # different kernel and initrd: 12 * (15 + 30) MB = 540 MB, plus one kept
  # kernel from the K1 kernel-skip path (~15 MB), Limine and the wallpaper
  # (< 2 MB). That is ~560 MB of the 1022 MiB ESP, leaving roughly 45% free.
  boot.loader.systemd-boot.enable = false;
  # The installer USB boots through the ISO's own loader (gimbal.live).
  boot.loader.limine = lib.mkIf (!config.gimbal.live) {
    enable = true;
    efiSupport = true;
    maxGenerations = 12;
    # false is the module default; stated because editing kernel parameters
    # at boot is a root shell on an unencrypted disk. Recovery still has the
    # generation menu.
    enableEditor = false;
    style = {
      wallpapers = [ "${wallpaper}" ];
      wallpaperStyle = "stretched";
      interface = {
        branding = config.system.nixos.distroName;
        brandingColor = "FFFFFF";
        helpColor = "FFFFFF";
        helpColorBright = "FFFFFF";
      };
      graphicalTerminal = {
        # A dark translucent terminal keeps the menu readable over the wallpaper.
        background = "CC000000";
        brightBackground = "CC000000";
        foreground = "FFFFFF";
        brightForeground = "FFFFFF";
      };
    };
    # The module installs EFI/Limine/BOOTX64.EFI and an NVRAM entry. This also
    # copies the same binary to the removable fallback path, so firmware that
    # loses its NVRAM entries (BIOS updates, fwupd) can still boot the disk.
    additionalFiles."EFI/BOOT/BOOTX64.EFI" =
      "${config.boot.loader.limine.package}/share/limine/BOOTX64.EFI";
    # Boot menu names (gimbal-manager-prompts/M27-boot-menu-names.md): right
    # after nixpkgs writes limine.conf, earlier systems get a date and what
    # changed ("Dec 8 08:25 - Set up Docker") instead of "Generation 342",
    # from gimbald's records. Only titles, comments and the heading change.
    # A failure keeps nixpkgs' names and never fails the switch. Not with
    # secure boot: there the file is enrolled before this runs.
    extraInstallCommands = lib.mkIf
      (config.services.gimbald.enable && !config.boot.loader.limine.secureBoot.enable) ''
        ${config.services.gimbald.package}/bin/gimbal-client boot-names || true
      '';
  };
  boot.loader.timeout = lib.mkIf (!config.gimbal.live) 5;
  boot.loader.efi.canTouchEfiVariables = lib.mkIf (!config.gimbal.live) true;

  # Rename the boot menu's entries and groups from "NixOS" to "Gimbal OS".
  # This also changes NAME/PRETTY_NAME in /etc/os-release; ID stays "nixos".
  system.nixos.distroName = "Gimbal OS";

  fileSystems = lib.mkIf (!config.gimbal.live) (lib.genAttrs [ "/" "/home" "/nix" "/var/log" ]
    (_: { options = [ "compress=zstd:1" "noatime" ]; })
  // {
    "/swap" = lib.mkIf (config.gimbal.swap.mode == "hibernate") {
      inherit (config.fileSystems."/") device;
      fsType = "btrfs";
      options = [ "subvol=@swap" "noatime" ];
    };
  });
  services.btrfs.autoScrub.enable = !config.gimbal.live;
  networking.networkmanager.enable = true;

  # School and work Wi-Fi (eduroam) with a certificate file from the school:
  # NetworkManager stores that certificate root-only (0600) under
  # /etc/NetworkManager/system-connections and gives wpa_supplicant its path,
  # but NixOS runs wpa_supplicant as its own unprivileged user, so the login
  # fails with "Permission denied" (found in the build VM, Dec 3; Gimbal
  # Manager docs/notes/M1.md). Let it read (never write) files it can see.
  # Its sandbox still shows it only /etc and /nix/store, read-only. Other
  # distros run wpa_supplicant as full root. Kyle approved this, Dec 3.
  systemd.services.wpa_supplicant.serviceConfig =
    lib.mkIf (config.networking.wireless.enable && config.networking.wireless.enableHardening) {
      AmbientCapabilities = [ "CAP_DAC_READ_SEARCH" ];
      CapabilityBoundingSet = [ "CAP_DAC_READ_SEARCH" ];
    };

  # Handoff 08 B2: tap Super alone to open Noctalia's launcher. keyd sits
  # below XKB, so it behaves the same with every gimbal.keyboard layout.
  # The Razer Naga V2 HyperSpeed sends its onboard chords (for example
  # Super+O) as modifier+key in one instant, which the Super-tap overload
  # mishandles; keep that device out so its chords reach Mango untouched.
  services.keyd = {
    enable = true;
    keyboards.default = {
      ids = [ "*" "-1532:00b4" ];
      settings.main.leftmeta = "overload(meta, f13)";
    };
  };

  # The time zone: timedated's at runtime, seeded from gimbal.timeZone
  # (timezone.nix).
  i18n.defaultLocale = lib.mkDefault "en_US.UTF-8";
  # The Workman XKB + console keymap live in ./keyboard.nix, which is imported
  # by the shared desktopModules (installed systems / VM) and by iso.nix (live
  # installer) so both derive the layout from one setting (Handoff 07 L1).

  # External monitors' brightness over DDC/CI (Noctalia's brightness keys
  # and slider through ddcutil): i2c-dev loaded, /dev/i2c-* for the i2c
  # group. Kyle's monitors, Dec 9: brightness worked on Ubuntu, not here.
  hardware.i2c.enable = true;

  users.users.${config.gimbal.user} = {
    isNormalUser = true;
    extraGroups = [ "wheel" "networkmanager" "video" "render" "i2c" ];
    # Syncthing (and gimbal-session's user units) need the user manager to
    # be running before login, as it was on the Ubuntu desktop.
    linger = true;
  };

  # ~/.local/bin on PATH, as Ubuntu's .profile does: install scripts put
  # their commands there (Claude Code, uv, ...) and direnv's needs it to
  # install at all (install-script test set, P6c4; Kyle, Dec 5).
  environment.localBinInPath = true;
  # The same for the user manager's services (localBinInPath reaches only
  # login shells): Noctalia is one since HANDOFF-23, and the apps its
  # launcher and dock start inherit its PATH, as they did Mango's.
  environment.etc."environment.d/55-gimbal-local-bin.conf".text = ''
    PATH="$HOME/.local/bin:$PATH"
  '';

  # unzip: install scripts (bun, Deno, fnm, Oh My Posh) check for the
  # command and stop without it; Gimbal Files reads zips on its own, so
  # nothing else brought it (install-script test set, P6c4; Kyle, Dec 5).
  environment.systemPackages = with pkgs; [ efibootmgr git vim htop curl wget pciutils usbutils file tree unzip ]
    # Nix language server and formatter for Gimbal Text: option completion,
    # hover and the outline for this config, and Format Document on .nix files.
    ++ [ pkgs.nixd pkgs.nixfmt ];
  system.stateVersion = "26.11";
}
