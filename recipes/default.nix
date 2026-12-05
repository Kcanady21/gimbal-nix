# Every verified recipe's module (recipes/index.nix). Each one is off until
# apps.json lists a user for it; apps.nix sets gimbal.recipes.<id>.users.
{
  imports = [
    ./docker.nix
    ./steam.nix
    ./tailscale.nix
  ];
}
