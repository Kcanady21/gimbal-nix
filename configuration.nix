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
  boot.kernelParams = [ "console=tty0" "console=ttyS0,115200" ];

  # btrfs mount options (subvolumes come from hardware-configuration.nix).
  fileSystems = lib.genAttrs [ "/" "/home" "/nix" "/var/log" ]
    (_: { options = [ "compress=zstd:1" "noatime" ]; });
  services.btrfs.autoScrub.enable = true;

  # Same zram setup as Gimbal on Ubuntu: half of RAM, zstd, priority 100.
  zramSwap = { enable = true; memoryPercent = 50; algorithm = "zstd"; priority = 100; };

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
