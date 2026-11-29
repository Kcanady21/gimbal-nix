{
  description = "Gimbal OS on NixOS";
  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";
  # To refresh Mesa and Linux firmware, run `nix flake update nixpkgs-unstable`,
  # then deploy the new system generation.
  inputs.nixpkgs-unstable.url = "github:NixOS/nixpkgs/nixos-unstable";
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
  # Handoff 05: the `nixos` branch is local-only until Kyle pushes it. The
  # test VM has the repo mirrored at this exact path, so `git+file:` resolves
  # there. After the push, switch to github:Kcanady21/gimbal-session/nixos.
  inputs.gimbal-session = {
    url = "git+file:///home/kyle/Documents/03.)%20Code-Projects/gimbal-session?ref=nixos";
    inputs.nixpkgs.follows = "nixpkgs";
    inputs.mango.follows = "mango";
  };
  outputs = { self, nixpkgs, nixpkgs-unstable, home-manager, mango, gimbal-session, ... }:
    let
      system = "x86_64-linux";
      rollingPkgs = nixpkgs-unstable.legacyPackages.${system};
      desktopModules = [
        ./base.nix
        ({ lib, ... }: {
          hardware.graphics = {
            package = rollingPkgs.mesa;
            package32 = rollingPkgs.pkgsi686Linux.mesa;
          };
          hardware.enableRedistributableFirmware = lib.mkDefault true;
          nixpkgs.overlays = [ (_: _: { inherit (rollingPkgs) linux-firmware; }) ];
        })
        home-manager.nixosModules.home-manager
        { home-manager.sharedModules = [ mango.hmModules.mango ]; }
        ./user.nix
        mango.nixosModules.mango
        gimbal-session.nixosModules.default
        # Enabled for both the VM and installed profiles. The compositor is the
        # same Mango fork package home-manager uses.
        ({ config, ... }: {
          gimbal.session.enable = true;
          gimbal.session.compositor = config.programs.mango.package;
        })
        ./desktop/mango.nix
        ./desktop/noctalia.nix
        ./desktop/files.nix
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

      # N6: the NixOS VM test that replaces the Ubuntu canary. Run with
      #   nix build .#checks.x86_64-linux.gimbal-session
      checks.${system}.gimbal-session = import ./checks/gimbal-session.nix {
        pkgs = nixpkgs.legacyPackages.${system};
        gimbalSessionPkg = gimbal-session.packages.${system}.gimbal-session;
        gimbalSessionModule = gimbal-session.nixosModules.default;
        mangoPkg = mango.packages.${system}.mango;
      };
    };
}
