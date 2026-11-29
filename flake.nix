{
  description = "Gimbal OS on NixOS";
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
  outputs = { self, nixpkgs, home-manager, mango, ... }:
    let
      system = "x86_64-linux";
      desktopModules = [
        ./base.nix
        home-manager.nixosModules.home-manager
        { home-manager.sharedModules = [ mango.hmModules.mango ]; }
        ./user.nix
        mango.nixosModules.mango
        ./desktop/mango.nix
        ./desktop/noctalia.nix
        ./storage.nix
        ./swap.nix
      ];
    in {
      # The installer writes the hardware and host-specific module.
      lib.mkInstalledSystem = machine: nixpkgs.lib.nixosSystem {
        inherit system;
        modules = desktopModules ++ [ ./laptop-apps.nix machine ];
      };

      nixosConfigurations.gimbal-vm = nixpkgs.lib.nixosSystem {
        inherit system;
        modules = desktopModules ++ [ ./hardware-configuration.nix ./configuration.nix ];
      };

      nixosConfigurations.gimbal-installer = nixpkgs.lib.nixosSystem {
        inherit system;
        specialArgs.gimbalSource = self.outPath;
        modules = [ ./installer/iso.nix ];
      };

      packages.${system}.installer-iso = self.nixosConfigurations.gimbal-installer.config.system.build.isoImage;
    };
}
