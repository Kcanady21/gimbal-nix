{
  description = "Gimbal OS on NixOS - test VM";
  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";
  inputs.mango = {
    url = "github:Kcanady21/mango/local/group-drag";
    inputs.nixpkgs.follows = "nixpkgs";
    inputs.scenefx.inputs.nixpkgs.follows = "nixpkgs";
  };
  outputs = { nixpkgs, mango, ... }: {
    nixosConfigurations.gimbal-vm = nixpkgs.lib.nixosSystem {
      system = "x86_64-linux";
      modules = [
        ./hardware-configuration.nix
        ./configuration.nix
        mango.nixosModules.mango
        ./desktop/mango.nix
        ./desktop/noctalia.nix
        ./storage.nix
        ./swap.nix
      ];
    };
  };
}
