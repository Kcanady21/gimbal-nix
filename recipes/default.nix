# Every verified recipe's module (recipes/index.nix). Each one is off until
# apps.json lists a user for it; apps.nix sets gimbal.recipes.<id>.users.
{
  imports = [
    ./docker.nix
    ./lact.nix
    ./maya.nix
    ./mullvad-vpn.nix
    ./ollama.nix
    ./proton-vpn.nix
    ./r.nix
    ./steam.nix
    ./syncthing.nix
    ./tailscale.nix
    ./teamviewer.nix
  ];
}
