# D5 (Kyle, 2026-12-02): no console text while booting, on the installer USB
# and on installed systems. A Plymouth splash (the firmware's own logo and a
# spinner), kernel and systemd messages hidden; Esc on the splash still shows
# them. NixOS 26.11's initrd is systemd's, so an encrypted disk's passphrase
# is asked on the splash too. The serial console some tests use is ignored
# by Plymouth.
{ pkgs, ... }:
{
  boot.plymouth.enable = true;
  # No NixOS snowflake under the spinner. Gimbal OS has no logo yet, so the
  # splash shows only the firmware's own logo.
  boot.plymouth.logo = pkgs.runCommand "gimbal-plymouth-blank.png" {
    nativeBuildInputs = [ pkgs.imagemagick ];
  } "magick -size 1x1 xc:none png32:$out";
  boot.consoleLogLevel = 3;
  boot.kernelParams = [
    "quiet"
    "splash"
    "loglevel=3"
    "rd.udev.log_level=3"
    "udev.log_level=3"
    "rd.systemd.show_status=auto"
    "systemd.show_status=auto"
    "plymouth.ignore-serial-consoles"
  ];
}
