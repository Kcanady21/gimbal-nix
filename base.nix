# Settings shared by the test VM and installed systems.
{ config, lib, pkgs, ... }:
{
  imports = [ ./kernel ./keyboard.nix ];
  nix.settings.experimental-features = [ "nix-command" "flakes" ];

  boot.loader.systemd-boot.enable = true;
  boot.loader.systemd-boot.configurationLimit = 20;
  boot.loader.efi.canTouchEfiVariables = true;

  fileSystems = lib.genAttrs [ "/" "/home" "/nix" "/var/log" ]
    (_: { options = [ "compress=zstd:1" "noatime" ]; })
  // {
    "/swap" = lib.mkIf (config.gimbal.swap.mode == "hibernate") {
      inherit (config.fileSystems."/") device;
      fsType = "btrfs";
      options = [ "subvol=@swap" "noatime" ];
    };
  };
  services.btrfs.autoScrub.enable = true;
  networking.networkmanager.enable = true;

  time.timeZone = lib.mkDefault "America/New_York";
  i18n.defaultLocale = lib.mkDefault "en_US.UTF-8";
  # The Workman XKB + console keymap live in ./keyboard.nix, which is imported
  # by the shared desktopModules (installed systems / VM) and by iso.nix (live
  # installer) so both derive the layout from one setting (Handoff 07 L1).

  users.users.${config.gimbal.user} = {
    isNormalUser = true;
    extraGroups = [ "wheel" "networkmanager" "video" "render" ];
    # Syncthing (and gimbal-session's user units) need the user manager to
    # be running before login, as it was on the Ubuntu desktop.
    linger = true;
  };

  environment.systemPackages = with pkgs; [ git vim htop curl wget pciutils usbutils file tree ];
  system.stateVersion = "26.11";
}
