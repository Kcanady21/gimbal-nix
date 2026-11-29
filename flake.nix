{
  description = "Gimbal OS on NixOS - test VM";
  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";
  inputs.home-manager = {
    # TODO: When release-26.11 exists, switch to it, run nix flake update home-manager, and redeploy.
    url = "github:nix-community/home-manager";
    inputs.nixpkgs.follows = "nixpkgs";
  };
  inputs.mango = {
    url = "github:Kcanady21/mango/local/group-drag";
    inputs.nixpkgs.follows = "nixpkgs";
    inputs.scenefx.inputs.nixpkgs.follows = "nixpkgs";
  };
  outputs = { nixpkgs, home-manager, mango, ... }: {
    nixosConfigurations.gimbal-vm = nixpkgs.lib.nixosSystem {
      system = "x86_64-linux";
      modules = [
        ./hardware-configuration.nix
        ./configuration.nix
        home-manager.nixosModules.home-manager
        { home-manager.sharedModules = [ mango.hmModules.mango ]; }
        ./user.nix
        mango.nixosModules.mango
        ./desktop/mango.nix
        ./desktop/noctalia.nix
        ./storage.nix
        ./swap.nix
      ];
    };
  };
}
