# Gimbal Installer I2: the installer USB boots into the Gimbal desktop
# (Kyle, 2026-12-02). This module sits on top of the same desktop modules as
# installed systems (flake.nix: desktopModules) and installer/iso.nix.
#
# The live user is NixOS's installation-device user `nixos` (no password,
# passwordless sudo), shown as "Gimbal OS Live". greetd logs it straight into
# the Gimbal session; the Noctalia greeter only appears after logging out.
{ config, lib, pkgs, ... }:
{
  gimbal.live = true;
  gimbal.user = "nixos";
  users.users.nixos.description = "Gimbal OS Live";
  networking.hostName = "gimbal-live";

  gimbal.keyboard.layout = "us";
  gimbal.keyboard.variant = "";
  gimbal.snapshots.enable = false;
  # Swap in the live session (Kyle, 2026-12-02: on 8 GB, swap is mandatory):
  # zram, as on an installed desktop. The live system runs from RAM.
  gimbal.swap.mode = "zram";

  # NetworkManager (base.nix) runs Wi-Fi, so Noctalia's network menu and
  # nmtui both work. It needs wpa_supplicant, which NixOS's NetworkManager
  # module turns on under D-Bus control (networking.wireless.dbusControlled).
  # Don't force networking.wireless off here: that removed wpa_supplicant and
  # left the live USB with no Wi-Fi networks (Kyle, 2026-12-02).


  # The login keyring is unlocked by the password typed at the greeter
  # (laptop.nix); the live session has no password, so the first app that
  # wants it asked to "Choose password for new keyring". Nothing on the USB
  # is kept, so the live session has no keyring.
  services.gnome.gnome-keyring.enable = lib.mkForce false;

  # NixOS's installation media include ZFS, which doesn't build for the
  # kernel Gimbal OS uses (kernel/default.nix). Gimbal installs Btrfs only.
  boot.supportedFilesystems.zfs = lib.mkForce false;
  boot.initrd.supportedFilesystems.zfs = lib.mkForce false;

  services.greetd.settings.initial_session = {
    command = "${config.gimbal.session.package}/bin/gimbal-session start";
    user = "nixos";
  };
  # Gimbal Installer (I3) opens by itself when the desktop is up, and stays in
  # the app launcher as "Install Gimbal OS". It runs gimbal-install through
  # pkexec; the module's polkit rule lets this user run only that program.
  programs.gimbal-installer = {
    enable = true;
    liveUser = "nixos";
  };
  systemd.user.services.gimbal-installer-autostart = {
    description = "Open Gimbal Installer in the live session";
    wantedBy = [ "graphical-session.target" ];
    partOf = [ "graphical-session.target" ];
    after = [ "graphical-session.target" ];
    unitConfig.ConditionUser = "nixos";
    serviceConfig = {
      Type = "exec";
      ExecStart = "${config.programs.gimbal-installer.package}/bin/gimbal-installer";
    };
  };

  # greetd owns tty1; the installation device's console autologin stays on
  # the other consoles (Ctrl+Alt+F2) for scripted installs.

  # Nothing on the USB is kept, so no home-manager backups or Flathub setup
  # are needed, and the system's state version is the ISO's own.
  system.stateVersion = lib.mkDefault config.system.nixos.release;
}
