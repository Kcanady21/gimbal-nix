{ modulesPath, pkgs, gimbalSource, gimbalRev, gimbalRevDate, gimbalInterface
, gimbalInputSources, gimbalAppPackages, ... }:
let
  # Vendor downloads hosted on GitHub. A fallback install has GitHub blocked,
  # and these are not in cache.nixos.org, so carry them on the ISO.
  vendorSources = [
    (pkgs.callPackage ../packages/zen.nix { }).src
  ];
  # Handoff 11: the UTF-8 locales glibc can build, one `name/UTF-8` per line,
  # for the installer to validate the chosen locale against what NixOS can
  # generate (i18n.nix builds glibcLocales from i18n.supportedLocales). Only
  # this small list goes on the ISO, not glibcLocales itself.
  supportedLocales = pkgs.runCommand "gimbal-supported-locales" { } ''
    grep -oE '^[A-Za-z0-9_@.-]+/UTF-8' ${pkgs.glibcLocales}/share/i18n/SUPPORTED | sort -u > $out
  '';
  # gimbal-install: the installer script with the ISO's facts.
  gimbalInstall = pkgs.writeShellScriptBin "gimbal-install" ''
      export GIMBAL_SOURCE=${gimbalSource}
      # The commit this ISO was built from, its commit time, and the installer
      # interface it implements. install.sh compares them with GitHub `stable`.
      export GIMBAL_REV=${gimbalRev}
      export GIMBAL_REV_DATE=${toString gimbalRevDate}
      export GIMBAL_INTERFACE=${toString gimbalInterface}
      export GIMBAL_XKB_DIR=${pkgs.xkeyboardconfig}/share/X11/xkb
      export GIMBAL_ZONEINFO_DIR=${pkgs.tzdata}/share/zoneinfo
      export GIMBAL_LOCALES_FILE=${supportedLocales}
      exec ${pkgs.bash}/bin/bash ${./install.sh} "$@"
  '';
in
{
  imports = [
    (modulesPath + "/installer/cd-dvd/installation-cd-minimal.nix")
    # Handoff 07 L1 / Handoff 08 B1: the live console starts in the default
    # US QWERTY. The installer asks for a layout and switches the console
    # before the first secret is typed; the answer goes into the installed
    # system's configuration.nix and drives everything from this module.
    ../keyboard.nix
    # The Gimbal package cache, so the install downloads the Gimbal apps
    # instead of compiling them (nix build --store /mnt reads the live
    # system's nix.conf).
    ../cache.nix
  ];

  # The Gimbal apps and their runtime closures go on the stick. nixos-install
  # and gimbal-install's build use the live store as a substituter
  # (`auto?trusted=1`), so an install of the same versions copies them
  # instead of compiling them.
  isoImage.storeContents = gimbalAppPackages;

  boot.kernelParams = [ "console=tty0" "console=ttyS0,115200" ];
  # NixOS' ISO module sets image.baseName to `nixos-<label>-<system>` and names
  # the built file from it. Force the documented name so `nix build
  # .#installer-iso` produces `result/iso/gimbal-installer-x86_64.iso`.
  image.baseName = pkgs.lib.mkForce "gimbal-installer-x86_64";
  image.fileName = "gimbal-installer-x86_64.iso";
  nix.settings.experimental-features = [ "nix-command" "flakes" ];
  # The fallback lock pins every flake input by NAR hash. This file keeps each
  # input's source in the ISO closure, so a fallback install finds them in the
  # store and fetches nothing from GitHub.
  environment.etc."gimbal-flake-input-sources".text =
    pkgs.lib.concatMapStringsSep "\n" (path: "${path}") gimbalInputSources;
  environment.etc."gimbal-vendor-sources".text =
    pkgs.lib.concatMapStringsSep "\n" (path: "${path}") vendorSources;
  environment.systemPackages = [
    # The minimal ISO does not ship cryptsetup; the encryption path needs it.
    pkgs.cryptsetup
    # Handoff 08 B1: generate the console keymap for the chosen layout with
    # the same ckbcomp that console.useXkbConfig uses, and load it with kbd's
    # loadkeys. xkeyboardconfig supplies the layout/variant lists for the
    # installer's validation.
    pkgs.ckbcomp
    pkgs.kbd
    pkgs.xkeyboardconfig
    # install.sh reads `nix flake metadata --json` and builds the fallback
    # flake.lock from the ISO's own lock.
    pkgs.jq
    gimbalInstall
  ];

  # The live user may run exactly this program as root through pkexec, for
  # Gimbal Installer (installer/live.nix). pkexec reports the program's real
  # path to polkit (polkit 128, src/programs/pkexec.c:708), so the rule
  # names the store path, not the /run/current-system symlink.
  programs.gimbal-installer.installCommand = "${gimbalInstall}/bin/gimbal-install";
  # The lists Gimbal Installer offers are the ones gimbal-install checks.
  environment.sessionVariables = {
    # Gimbal Installer runs exactly this path (the one the rule allows).
    GIMBAL_INSTALL = "${gimbalInstall}/bin/gimbal-install";
    GIMBAL_XKB_DIR = "${pkgs.xkeyboardconfig}/share/X11/xkb";
    GIMBAL_ZONEINFO_DIR = "${pkgs.tzdata}/share/zoneinfo";
    GIMBAL_LOCALES_FILE = "${supportedLocales}";
  };
}
