# Gimbal OS test VM - base system. Desktop (Mango, Noctalia) comes next.
{ config, lib, pkgs, ... }:
{
  nix.settings.experimental-features = [ "nix-command" "flakes" ];

  # Boot: systemd-boot lists every system generation, so rollbacks are in the boot menu.
  boot.loader.systemd-boot.enable = true;
  boot.loader.systemd-boot.configurationLimit = 20;
  boot.loader.efi.canTouchEfiVariables = true;
  # Rolling kernel for now; Gimbal's own kernel.org build replaces this later.
  boot.kernelPackages = pkgs.linuxPackages_latest;
  boot.kernelParams = [
    "console=tty0" "console=ttyS0,115200"
    # zswap: a compressed RAM cache in front of the swap file; the coldest pages move on to disk.
    # Replaces Ubuntu Gimbal's zram + swap partition pair (zram first meant cold pages got stuck in RAM).
    "zswap.enabled=1" "zswap.compressor=zstd" "zswap.max_pool_percent=25" "zswap.shrinker_enabled=1"
  ];
  boot.initrd.kernelModules = [ "zstd" ];  # so zswap can pick zstd at boot, not fall back to the default

  # btrfs mount options (subvolumes come from hardware-configuration.nix).
  fileSystems = lib.genAttrs [ "/" "/home" "/nix" "/var/log" ]
    (_: { options = [ "compress=zstd:1" "noatime" ]; })
  // {
    # Swap file lives in its own subvolume: no copy-on-write, never snapshotted.
    # Made once by hand: btrfs filesystem mkswapfile --size 16g /swap/swapfile
    "/swap" = { device = "/dev/disk/by-label/gimbal"; fsType = "btrfs"; options = [ "subvol=@swap" "noatime" ]; };
  };
  services.btrfs.autoScrub.enable = true;

  swapDevices = [ { device = "/swap/swapfile"; } ];

  networking.hostName = "gimbal-vm";
  networking.networkmanager.enable = true;

  time.timeZone = "America/New_York";
  i18n.defaultLocale = "en_US.UTF-8";
  services.xserver.xkb = { layout = "us"; variant = "workman"; };
  console.useXkbConfig = true;

  users.users.kyle = {
    isNormalUser = true;
    extraGroups = [ "wheel" "networkmanager" "video" "render" ];
    openssh.authorizedKeys.keys = [ "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIFDhEGK6sX3kcgDQj3sOWDT0VCqberu6JEQ7SjjhbK7w gimbal-nixvm" ];
  };
  users.users.root.openssh.authorizedKeys.keys = [ "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIFDhEGK6sX3kcgDQj3sOWDT0VCqberu6JEQ7SjjhbK7w gimbal-nixvm" ];
  # Test VM only: sudo without a password (no passwords are set on this VM).
  security.sudo.wheelNeedsPassword = false;

  services.openssh = {
    enable = true;
    settings = { PasswordAuthentication = false; PermitRootLogin = "prohibit-password"; };
  };
  services.qemuGuest.enable = true;

  environment.systemPackages = with pkgs; [ git vim htop curl wget pciutils usbutils file tree ];

  system.stateVersion = "26.11";
}
