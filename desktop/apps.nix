# The everyday GNOME tools Gimbal OS ships (Kyle, Dec 2). They are plain
# nixpkgs packages; the GNOME desktop module is not used.
{ pkgs, ... }:
{
  environment.systemPackages = with pkgs; [
    gnome-calculator
    # GNOME Disks talks to UDisks2, which laptop.nix enables for Gimbal Files.
    gnome-disk-utility
    # Disk Usage Analyzer. Gimbal Files looks for `baobab` at run time and
    # shows its "Disk Usage" entries only when it is installed, so it ships by
    # default with Gimbal Files.
    baobab
    # Video player (mpv). Its desktop file registers the video types.
    celluloid
  ];
}
