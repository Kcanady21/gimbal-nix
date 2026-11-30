{ modulesPath, pkgs, gimbalSource, ... }:
{
  imports = [
    (modulesPath + "/installer/cd-dvd/installation-cd-minimal.nix")
    # Handoff 07 L1 / Handoff 08 B1: the live console starts in the default
    # US QWERTY. The installer asks for a layout and switches the console
    # before the first secret is typed; the answer goes into the installed
    # system's configuration.nix and drives everything from this module.
    ../keyboard.nix
  ];

  boot.kernelParams = [ "console=tty0" "console=ttyS0,115200" ];
  image.fileName = "gimbal-installer-x86_64.iso";
  nix.settings.experimental-features = [ "nix-command" "flakes" ];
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
    (pkgs.writeShellScriptBin "gimbal-install" ''
      export GIMBAL_SOURCE=${gimbalSource}
      export GIMBAL_XKB_DIR=${pkgs.xkeyboardconfig}/share/X11/xkb
      exec ${pkgs.bash}/bin/bash ${./install.sh} "$@"
    '')
  ];
}
