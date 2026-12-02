# Which kind of Gimbal OS system this is. The installed system and the VM are
# the default; the installer USB's live desktop (installer/live.nix) sets
# gimbal.live, which turns off what only an installed disk has: the Limine
# bootloader, the Btrfs mounts and scrubbing, and the idle lock and suspend.
{ lib, ... }:
{
  options.gimbal.live = lib.mkOption {
    type = lib.types.bool;
    default = false;
    description = "This is the live desktop on the installer USB.";
  };
}
