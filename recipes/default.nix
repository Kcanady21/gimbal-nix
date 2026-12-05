# Every verified recipe's module (recipes/index.nix). Each one is off until
# apps.json lists a user for it; apps.nix sets gimbal.recipes.<id>.users.
{
  imports = [
    ./docker.nix
    ./mullvad-vpn.nix
    ./ollama.nix
    ./proton-vpn.nix
    ./steam.nix
    ./tailscale.nix
    ./teamviewer.nix
  ];
}
