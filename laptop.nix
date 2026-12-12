# Handoff 07 L3/L4/L5/L6: the services a mainstream laptop ships that the
# bare session did not have. This is a *shared* desktop module (the VM and
# both installed profiles import it); everything that must differ per profile
# is guarded on the hibernation swap mode, which the installer sets to
# "hibernate" for a laptop and "zram" for a desktop.
{ config, lib, pkgs, ... }:
let
  laptop = config.gimbal.swap.mode == "hibernate";
  pam = config.security.pam.services;
  passwordFirst = service: {
    rules.auth.fprintd.order = pam.${service}.rules.auth.unix.order + 1;
  };
in
{
  config = {
    # ---------------------------------------------------------------- L3 --
    # Bluetooth: BlueZ on, adapter powered at boot (default of powerOnBoot,
    # restated for clarity). PipeWire/WirePlumber handles the audio side.
    # The UI is Noctalia's panel and Gimbal Manager's Settings → Bluetooth
    # (M5, D17): both act on BlueZ, so they show the same state. Gimbal
    # Manager's pairing agent is registered only while its own dialogs are
    # open; Noctalia's stays BlueZ's default agent.
    hardware.bluetooth = {
      enable = true;
      powerOnBoot = true;
    };

    # Handoff 19: Bluetooth speakers and headphones stay connected for 10
    # minutes of silence. WirePlumber suspends a silent output after 5 s by
    # default; for Bluetooth that suspend is a handshake some speakers never
    # answer, and the audio then stays dead until a reconnect. A paused video
    # was enough. Every bluez_output.* node (A2DP and headset modes) waits
    # 600 s instead; other outputs keep the default. WirePlumber 0.5 names
    # the node in scripts/monitors/bluez/name-node.lua before it applies
    # monitor.bluez.rules, and scripts/node/suspend-node.lua reads this
    # property per node.
    services.pipewire.wireplumber.extraConfig."51-gimbal-bluetooth-suspend" = {
      "monitor.bluez.rules" = [
        {
          matches = [ { "node.name" = "~bluez_output.*"; } ];
          actions.update-props."session.suspend-timeout-seconds" = 600;
        }
      ];
    };

    # Battery / power. power-profiles-daemon, not TLP. On a laptop with a
    # working hibernation swap, a critically low battery hibernates instead
    # of the upower default of HybridSleep.
    services.upower = {
      enable = true;
      criticalPowerAction = lib.mkIf laptop "Hibernate";
    };
    services.power-profiles-daemon.enable = true;

    # USB drives, phones (MTP) and trash. gvfs supplies GIO/GVfs backends for
    # Gimbal Files; it also enables udisks2 and FUSE itself. udisks2 is
    # restated so the intent is explicit. Mounts land under /run/media/$USER
    # with ACLs, so they need no root password.
    services.gvfs.enable = true;
    services.udisks2.enable = true;

    # Keyring: the Secret Service, unlocked at greeter login through PAM so
    # no GUI ever asks to create a keyring on first launch. greetd's PAM stack
    # substacks "login", and gnome-keyring turns enableGnomeKeyring on for
    # "login", so pam_gnome_keyring.so runs at greeter auth/session; the
    # explicit greetd setting records that intent.
    services.gnome.gnome-keyring.enable = true;
    security.pam.services.greetd.enableGnomeKeyring = true;

    # Framework BIOS / device firmware through LVFS (CLI only).
    services.fwupd.enable = true;

    # Realtime audio: PipeWire's rtkit.
    security.rtkit.enable = true;

    # Standard folders, created once at first login by xdg-user-dirs-update.
    # That command writes a plain, writable ~/.config/user-dirs.dirs and
    # creates the directories; we deliberately do NOT use home-manager's
    # xdg.userDirs, which would make user-dirs.dirs a read-only store link
    # (the same issue D4 fixed for mimeapps).
    systemd.user.services.gimbal-xdg-user-dirs = {
      description = "Create the standard XDG user folders on first login";
      wantedBy = [ "default.target" ];
      unitConfig.ConditionPathExists = "!%E/user-dirs.dirs";
      serviceConfig = {
        Type = "oneshot";
        ExecStart = "${pkgs.xdg-user-dirs}/bin/xdg-user-dirs-update";
      };
    };

    # Thunderbolt / USB4 device approval. (The option is under
    # services.hardware, not services, in nixpkgs 26.11.)
    services.hardware.bolt.enable = true;

    # Prebuilt tarball programs and AppImages. The module already supplies a
    # base library set; these are the common GUI/audio libraries on top,
    # plus the library set imported .debs are patched against
    # (lib/desktop-libs.nix): apps whose .deb is only a launcher download
    # their real program at first start (Discord, Dropbox, the Minecraft
    # launcher), and that program runs through nix-ld.
    programs.nix-ld = {
      enable = true;
      libraries = with pkgs; [
        alsa-lib atk at-spi2-atk cairo cups dbus fontconfig freetype
        gdk-pixbuf glib gtk3 libGL libglvnd libdrm libpulseaudio
        libxkbcommon nspr nss pango
        libx11 libxcomposite libxcursor libxdamage libxext
        libxfixes libxi libxrandr libxrender libxcb
      ] ++ (import ./lib/desktop-libs.nix pkgs).libs;
    };
    programs.appimage = {
      enable = true;
      binfmt = true;
    };

    environment.systemPackages = with pkgs; [
      brightnessctl # backlight CLI + udev rule for the sysfs fallback
      libsecret     # secret-tool, the Secret Service client
      xdg-user-dirs # xdg-user-dirs-update on PATH for the user
      # No system-config-printer (Handoff 14): Settings → Printers (M13)
      # replaced it; NixOS's printing module brings cups-pk-helper itself.
    ];

    # Noctalia's brightness widget uses logind's Session.SetBrightness with a
    # fallback to writing /sys/class/backlight/*/brightness directly (it does
    # not call brightnessctl, and the volume widget talks to PipeWire itself).
    # brightnessctl ships 90-brightnessctl.rules, which gives the video group
    # write access to the sysfs nodes; kyle is in video, so the fallback works
    # without a root prompt. The XF86 brightness/volume keys are bound to
    # Noctalia's own IPC commands in desktop/mango/config.conf.
    services.udev.packages = [ pkgs.brightnessctl ];

    # ---------------------------------------------------------------- L4 --
    # sudo and polkit prompts: fingerprint first (NixOS's own order; Kyle,
    # Dec 10, 2026). Without a finger, the password prompt follows.
    services.fprintd.enable = true;
    # Noctalia authenticates the lock screen through "login".
    security.pam.services.login = passwordFirst "login" // { fprintAuth = true; };
    security.pam.services.greetd.fprintAuth = false;
    # greetd's PAM auth stack substacks "login". That would pull the lock
    # screen's pam_fprintd.so into the greeter even with greetd.fprintAuth
    # off, letting a finger authenticate where it cannot unlock the keyring.
    # Retarget just that substack at a dedicated password-only service that
    # still unlocks the keyring; account/password/session keep including
    # "login" as greetd normally does.
    security.pam.services.gimbal-greeter = {
      fprintAuth = false;
      enableGnomeKeyring = true;
    };
    security.pam.services.greetd.rules.auth.login.modulePath = lib.mkForce "gimbal-greeter";

    # Printing: printing.nix (every profile).

    # ---------------------------------------------------------------- L5 --
    # Lid close: sleep at once, then hibernate 90 minutes into the sleep.
    # This applies on battery and AC. A docked system ignores the lid.
    #
    # Hibernation-safety net: systemd refuses a sleep operation outright when
    # the mode is not advertised (verb_operate() checks allow[operation]), and
    # AllowSuspendThenHibernate defaults off when hibernation is unavailable.
    # Forcing it on means the lid always suspends first. If the later
    # hibernate fails (e.g. gimbal-hibernate-swap reported a bad swap),
    # systemd's execute_s2h() logs "Couldn't hibernate, will try to suspend
    # again" and re-suspends, so the laptop never does nothing or stays awake.
    #
    # Settings → Power (M9) changes the lid on battery and plugged in, and
    # the delay, through power.json (power.nix); these are the defaults.
    services.logind.settings.Login = lib.mkIf laptop {
      HandleLidSwitch = config.gimbal.power.lid;
      HandleLidSwitchExternalPower = config.gimbal.power.lidPluggedIn;
      HandleLidSwitchDocked = "ignore";
    };
    systemd.sleep.settings.Sleep = lib.mkIf laptop {
      AllowSuspendThenHibernate = "yes";
      HibernateDelaySec = "${toString config.gimbal.power.hibernateDelayMinutes}min";
    };

    # ---------------------------------------------------------------- L6 --
    # Laptops follow where they are (automatic-timezoned, through geoclue).
    # Settings → Time & language turns it on or off for any computer
    # (computer.json, computer.nix); the zone itself is runtime everywhere
    # (timezone.nix).
    services.automatic-timezoned.enable = lib.mkIf laptop true;
  };
}
