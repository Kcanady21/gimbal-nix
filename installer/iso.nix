{ modulesPath, pkgs, gimbalSource, ... }:
{
  imports = [
    (modulesPath + "/installer/cd-dvd/installation-cd-minimal.nix")
    # Handoff 07 L1: the live console must use the same Workman layout as the
    # installed system, from the very same setting (not a copy). Kyle types
    # his login password into `passwd` on this console.
    ../keyboard.nix
  ];

  boot.kernelParams = [ "console=tty0" "console=ttyS0,115200" ];
  image.fileName = "gimbal-installer-x86_64.iso";
  nix.settings.experimental-features = [ "nix-command" "flakes" ];
  environment.systemPackages = [
    # The minimal ISO does not ship cryptsetup; the encryption path needs it.
    pkgs.cryptsetup
    (pkgs.writeShellScriptBin "gimbal-install" ''
      export GIMBAL_SOURCE=${gimbalSource}
      exec ${pkgs.bash}/bin/bash ${./install.sh} "$@"
    '')
  ];
}
