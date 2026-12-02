# A stand-in installed system, as the installer writes one, used only to read
# packages whose build depends on Gimbal's shared configuration (see
# gimbalApps in flake.nix). Nothing boots from it.
{
  networking.hostName = "gimbal-reference";
  gimbal.user = "gimbal";
  gimbal.keyboard.layout = "us";
  gimbal.keyboard.variant = "";
  gimbal.swap.mode = "zram";
  fileSystems."/" = { device = "/dev/disk/by-label/gimbal"; fsType = "btrfs"; options = [ "subvol=@" ]; };
  fileSystems."/home" = { device = "/dev/disk/by-label/gimbal"; fsType = "btrfs"; options = [ "subvol=@home" ]; };
  fileSystems."/nix" = { device = "/dev/disk/by-label/gimbal"; fsType = "btrfs"; options = [ "subvol=@nix" ]; };
  fileSystems."/var/log" = { device = "/dev/disk/by-label/gimbal"; fsType = "btrfs"; options = [ "subvol=@log" ]; };
  fileSystems."/boot" = { device = "/dev/disk/by-label/GIMBALEFI"; fsType = "vfat"; };
  nixpkgs.hostPlatform = "x86_64-linux";
}
