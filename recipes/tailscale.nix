# The Tailscale recipe: the service on, and the first listed user as its
# operator (`tailscale set --operator`), so `tailscale up` and the rest work
# without sudo. Tailscale allows one operator.
#
# HANDOFF-21 (D19): Tailscale is NixOS unstable's build, from the
# `nixpkgs-tailscale` input, which the weekly update moves only when
# checks/rolling/tailscale-recipe.nix and the module comparison pass. 26.11
# takes Tailscale's releases in batches, one or two behind, and its security
# fixes are in those releases (tailscale.com/changelog).
{ config, lib, rollingFor, ... }:
let
  users = config.gimbal.recipes.tailscale.users;
  # M45: a pinned Tailscale recipe takes the pinned set's package; the
  # module stays Gimbal OS's.
  p = config.gimbal.recipePkgs.tailscale or rollingFor.tailscale;
in
{
  options.gimbal.recipes.tailscale.users = lib.mkOption {
    type = lib.types.listOf lib.types.str;
    default = [ ];
    description = "Users who set up Tailscale with Gimbal Manager (apps.json).";
  };

  config = lib.mkIf (users != [ ]) {
    services.tailscale = {
      enable = true;
      package = p.tailscale;
      extraSetFlags = [ "--operator=${builtins.head users}" ];
    };
  };
}
