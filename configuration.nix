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

  # Installation: suggest swap equal to detected RAM, rounded up to whole GiB.
  #   awk '/^MemTotal:/ { print int(($2 + 1048575) / 1048576); exit }' /proc/meminfo
  # With /swap mounted on its own Btrfs subvolume, provision the chosen file once:
  #   btrfs filesystem mkswapfile --size 16g /swap/swapfile
  #   btrfs inspect-internal map-swapfile -r /swap/swapfile
  # Record the chosen size and the reported offset. Re-measure if the file is replaced.
  gimbal.swap.mode = "hibernate";
  gimbal.swap.sizeGiB = lib.mkIf (config.gimbal.swap.mode == "hibernate") 16;
  gimbal.swap.resumeOffset = lib.mkIf (config.gimbal.swap.mode == "hibernate") 1083354;

  # btrfs mount options (the other subvolumes come from hardware-configuration.nix).
  fileSystems = lib.genAttrs [ "/" "/home" "/nix" "/var/log" ]
    (_: { options = [ "compress=zstd:1" "noatime" ]; })
  // {
    "/swap" = lib.mkIf (config.gimbal.swap.mode == "hibernate") {
      # The VM's @swap and @ subvolumes share the Btrfs filesystem UUID.
      inherit (config.fileSystems."/") device;
      fsType = "btrfs";
      options = [ "subvol=@swap" "noatime" ];
    };
  };
  services.btrfs.autoScrub.enable = true;

  networking.hostName = "gimbal-vm";
  networking.networkmanager.enable = true;

  time.timeZone = "America/New_York";
  i18n.defaultLocale = "en_US.UTF-8";
  services.xserver.xkb = { layout = "us"; variant = "workman"; };
  console.useXkbConfig = true;

  users.users.${config.gimbal.user} = {
    isNormalUser = true;
    extraGroups = [ "wheel" "networkmanager" "video" "render" ];
    openssh.authorizedKeys.keys = [ "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIFDhEGK6sX3kcgDQj3sOWDT0VCqberu6JEQ7SjjhbK7w gimbal-nixvm" ];
  };
  users.users.root.openssh.authorizedKeys.keys = [ "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIFDhEGK6sX3kcgDQj3sOWDT0VCqberu6JEQ7SjjhbK7w gimbal-nixvm" ];
  # Test VM only: wheel can use sudo without a password prompt.
  security.sudo.wheelNeedsPassword = false;

  services.openssh = {
    enable = true;
    settings = { PasswordAuthentication = false; PermitRootLogin = "prohibit-password"; };
  };
  services.qemuGuest.enable = true;

  environment.systemPackages = with pkgs; [ git vim htop curl wget pciutils usbutils file tree ];

  system.stateVersion = "26.11";
}
