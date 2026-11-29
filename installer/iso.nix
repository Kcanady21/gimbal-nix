{ modulesPath, pkgs, gimbalSource, ... }:
{
  imports = [ (modulesPath + "/installer/cd-dvd/installation-cd-minimal.nix") ];

  boot.kernelParams = [ "console=tty0" "console=ttyS0,115200" ];
  image.fileName = "gimbal-installer-x86_64.iso";
  nix.settings.experimental-features = [ "nix-command" "flakes" ];
  environment.systemPackages = [
    (pkgs.writeShellScriptBin "gimbal-install" ''
      export GIMBAL_SOURCE=${gimbalSource}
      exec ${pkgs.bash}/bin/bash ${./install.sh} "$@"
    '')
  ];
}
