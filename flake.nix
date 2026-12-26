{
  description = "Gimbal OS on NixOS";
  # NixOS's package set. The weekly update (checks/os-weekly/run.sh,
  # Fridays) moves it to the newest nixos-26.11 channel release, together
  # with nixpkgs-unstable, home-manager, nixos-hardware and Zen, and
  # publishes when every check passes.
  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";
  # Linux firmware (moved by the weekly update too), and since M41 (D19) the
  # apps people install as "Most up to date" (apps.nix's appsPkgs).
  inputs.nixpkgs-unstable.url = "github:NixOS/nixpkgs/nixos-unstable";
  # HANDOFF-21 (D19): Noctalia and its login screen, Tailscale, Docker and,
  # since HANDOFF-28, Mesa with the Intel video drivers come from NixOS
  # unstable's finished builds, each group from its own copy of unstable. The
  # weekly update moves each one to nixpkgs-unstable's new revision only when
  # that group's checks pass (checks/rolling/); a release that fails stays
  # behind on the last revision that passed, without holding back the other
  # groups or the rest of the update.
  inputs.nixpkgs-noctalia.url = "github:NixOS/nixpkgs/nixos-unstable";
  inputs.nixpkgs-tailscale.url = "github:NixOS/nixpkgs/nixos-unstable";
  inputs.nixpkgs-docker.url = "github:NixOS/nixpkgs/nixos-unstable";
  inputs.nixpkgs-mesa.url = "github:NixOS/nixpkgs/nixos-unstable";
  # R's own snapshot (HANDOFF-16): R, its Nix-built packages, the
  # compilers and the libraries in each person's R profile all come from it,
  # never from the base above (two versions of a library in one R process
  # break it). It tracks the newest nixpkgs, apart from the rest of Gimbal
  # OS: the weekly check moves it alone with `nix flake update nixpkgs-r`.
  inputs.nixpkgs-r.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
  inputs.home-manager = {
    # Home Manager's branch for NixOS 26.11 (master follows unstable).
    url = "github:nix-community/home-manager/release-26.11";
    inputs.nixpkgs.follows = "nixpkgs";
  };
  inputs.mango = {
    url = "github:Kcanady21/gimbal-mango/gimbal";
    inputs.nixpkgs.follows = "nixpkgs";
    inputs.scenefx.inputs.nixpkgs.follows = "nixpkgs";
  };
  # gimbal-session's `nixos` branch: the session core without the Ubuntu
  # update gate. Update with `nix flake update gimbal-session`, then deploy.
  inputs.gimbal-session = {
    url = "github:Kcanady21/gimbal-session/nixos";
    inputs.nixpkgs.follows = "nixpkgs";
    inputs.mango.follows = "mango";
  };
  # Gimbal Files is built from source. Updating it: move the tag in the URL
  # below, run `nix flake update gimbal-files`, then deploy.
  inputs.gimbal-files = {
    url = "github:Kcanady21/gimbal-files/v0.5.2";
    inputs.nixpkgs.follows = "nixpkgs";
  };
  # Gimbal Text is built from source too. Replace v0.1.0 with the first
  # release tag that carries flake.nix, then run
  # `nix flake update gimbal-text` and deploy.
  inputs.gimbal-text = {
    url = "github:Kcanady21/gimbal-text/v0.1.5";
    inputs.nixpkgs.follows = "nixpkgs";
  };
  # Gimbal Terminal is built from source too. Updating it: move the tag below,
  # run `nix flake update gimbal-terminal`, then deploy. It takes its engine,
  # libghostty-vt, from nixos-unstable's recipe.
  inputs.gimbal-terminal = {
    url = "github:Kcanady21/gimbal-terminal/v0.1.0";
    inputs.nixpkgs.follows = "nixpkgs";
    inputs.nixpkgs-unstable.follows = "nixpkgs-unstable";
  };
  # Handoff 07 L7: Framework 13 hardware profiles.
  inputs.nixos-hardware = {
    url = "github:NixOS/nixos-hardware";
    inputs.nixpkgs.follows = "nixpkgs";
  };
  # Gimage is built from source too. Updating it: move the tag in the URL
  # below, run `nix flake update gimage`, then deploy.
  inputs.gimage = {
    url = "github:Kcanady21/gimage/v0.1.1";
    inputs.nixpkgs.follows = "nixpkgs";
  };
  # Gimbal Installer, the graphical installer on the live USB (I3). Built
  # from source like the other Gimbal apps.
  inputs.gimbal-installer = {
    url = "github:Kcanady21/gimbal-installer/v0.1.4";
    inputs.nixpkgs.follows = "nixpkgs";
  };
  # Gimbal Manager, the settings and app manager (gimbal-manager-prompts/
  # SCOPE.md). Built from source like the other Gimbal apps. Updating it:
  # move the tag below, run `nix flake update gimbal-manager`, then deploy.
  inputs.gimbal-manager = {
    url = "github:Kcanady21/gimbal-manager/v0.79.2";
    inputs.nixpkgs.follows = "nixpkgs";
  };
  outputs = { self, nixpkgs, nixpkgs-unstable, nixpkgs-noctalia, nixpkgs-tailscale, nixpkgs-docker, nixpkgs-mesa, nixpkgs-r, home-manager, mango, gimbal-session, gimbal-files, gimbal-text, gimbal-terminal, nixos-hardware, gimage, gimbal-installer, gimbal-manager, ... }:
    let
      system = "x86_64-linux";
      rollingPkgs = nixpkgs-unstable.legacyPackages.${system};
      # HANDOFF-21: the package sets the rolling groups take their packages
      # from (desktop/noctalia-package.nix, recipes/tailscale.nix,
      # recipes/docker.nix, hardware.graphics below).
      rollingFor = {
        noctalia = nixpkgs-noctalia.legacyPackages.${system};
        tailscale = nixpkgs-tailscale.legacyPackages.${system};
        docker = nixpkgs-docker.legacyPackages.${system};
        # The graphics drivers, 64-bit and 32-bit, and Intel's video drivers.
        mesa = nixpkgs-mesa.legacyPackages.${system};
      };
      # AI8c: Firecrawl's stack for `nix build` and the checks; the recipe
      # (recipes/firecrawl.nix) builds the same from the system's packages.
      firecrawlFor.${system} =
        let
          p = nixpkgs.legacyPackages.${system};
          camoufox = p.callPackage ./packages/camofox/camoufox.nix { };
        in
        p.callPackage ./packages/firecrawl {
          inherit camoufox;
          camofox = p.callPackage ./packages/camofox { inherit camoufox; };
          docker = rollingFor.docker.docker;
        };
      # Docker's NixOS module comes with its package (Kyle, Dec 12, 2026:
      # unstable's module had already moved away from 26.11's when Docker
      # started following unstable). It imports its helper file from the same
      # tree, so the whole module is unstable's.
      dockerModule = {
        disabledModules = [ "virtualisation/docker.nix" ];
        imports = [ "${nixpkgs-docker}/nixos/modules/virtualisation/docker.nix" ];
      };
      # R's world (HANDOFF-16): one snapshot for R and everything it loads.
      rPkgs = nixpkgs-r.legacyPackages.${system};
      gimbalR = rPkgs.callPackage ./packages/gimbal-r {
        nixpkgsSource = nixpkgs-r.outPath;
        nixpkgsRev = nixpkgs-r.rev;
      };
      # The installer records one of these keys in the generated flake.nix.
      frameworkModules = import ./hardware-profiles.nix { nixosHardware = nixos-hardware; };
      # The installer ISO records the commit it was built from. A dirty tree
      # has `dirtyRev` instead of `rev`, and an ISO built from it could not be
      # matched against GitHub's `stable`, so refuse to build one.
      installerRev =
        self.rev or (throw ''
          Refusing to build the installer ISO from a tree that is not a clean
          commit. The ISO records its own commit so installed systems can
          compare it with GitHub's `stable`, and an uncommitted tree has no
          such commit. Commit the changes first.
        '');
      # An offline fallback install pins every input by NAR hash, so the ISO
      # must carry every input's source, including transitive ones. Fetch each
      # locked node into the store; referencing them in the ISO configuration
      # keeps them in its closure.
      installerInputSources =
        map (node: builtins.fetchTree (builtins.removeAttrs node.locked [ "__final" ]))
          (builtins.filter (node: node ? locked)
            (builtins.attrValues
              (builtins.fromJSON (builtins.readFile ./flake.lock)).nodes));
      # The open-source packages Gimbal OS builds from source (not in
      # cache.nixos.org): the same store paths installed systems use. They go
      # on the installer ISO and into the Gimbal package cache
      # (cache/build-cache.sh), and nothing else does.
      gimbalApps = {
        gimbal-files = gimbal-files.packages.${system}.gimbal-files;
        gimbal-text = gimbal-text.packages.${system}.default;
        gimbal-terminal = gimbal-terminal.packages.${system}.default;
        gimage = gimage.packages.${system}.default;
        gimbal-manager = gimbal-manager.packages.${system}.default;
        gimbal-session = gimbal-session.packages.${system}.gimbal-session;
        mango = mango.packages.${system}.mango;
        # NixOS builds Xwayland with the system's font path
        # (nixos/modules/programs/xwayland.nix), so Gimbal's font setup gives
        # a build cache.nixos.org doesn't have. It's the same on every install.
        xwayland = (self.lib.mkInstalledSystem ./cache/reference.nix).config.programs.xwayland.package;
        # Gimbal Manager's search list (P5b, F11): reduced from the channel's
        # package list, so machines download 3 MB instead of building it.
        nixpkgs-packages = nixpkgs.legacyPackages.${system}.callPackage ./lib/nixpkgs-packages.nix { } nixpkgs.rev nixpkgs-unstable.rev;
      };
      # Also built from source for installed systems and kept in the Gimbal
      # package cache, but not put on the installer ISO: Gimbal's R
      # (HANDOFF-16) is only there for people who turn R on. The cache holds
      # only what cache.nixos.org lacks from it: its pak (about 70 s to build
      # otherwise), the bridge, the R package index and the wrappers, never
      # R itself. Refresh the cache after a release that moves `nixpkgs-r`.
      gimbalCacheOnly = {
        gimbal-r = gimbalR;
      };
      # The machine files a sandboxed test of the whole desktop goes without
      # (as gimbal-vm does).
      testSpecialArgs = {
        kernelSkipFile = ./kernel-skip.json;
        appsFile = null;
        appsHeldFile = null;
        appsPinnedFile = null;
        drivesFile = null;
        keyboardFile = null;
        powerFile = null;
        usersFile = null;
        computerFile = null;
        sharingFile = null;
        firewallFile = null;
        gamingFile = null;
      };
      desktopModules = [
        # R's snapshot and Gimbal's R, for recipes/r.nix and RStudio (apps.nix).
        { _module.args = { inherit rPkgs gimbalR rollingFor; }; }
        # M41 (D19): the package set "Most up to date" apps come from:
        # NixOS's rolling builds, imported once per system with this
        # system's nixpkgs.config, so exactly the unfree names apps.nix
        # allows for 26.11 are allowed here too (Discord, Spotify, Zoom…).
        # `rollingPkgs` above allows no unfree package.
        ({ config, ... }: {
          _module.args.appsPkgs = import nixpkgs-unstable {
            inherit system;
            config = config.nixpkgs.config;
          };
          _module.args.appsRev = nixpkgs-unstable.rev;
          # M45: the locked package sets the index names, so a per-app
          # check can point Update at the newest Gimbal OS's set.
          _module.args.inputRevs = {
            nixpkgs = { rev = nixpkgs.rev; narHash = nixpkgs.narHash; };
            nixpkgs-unstable = { rev = nixpkgs-unstable.rev; narHash = nixpkgs-unstable.narHash; };
            nixpkgs-docker = { rev = nixpkgs-docker.rev; narHash = nixpkgs-docker.narHash; };
            nixpkgs-tailscale = { rev = nixpkgs-tailscale.rev; narHash = nixpkgs-tailscale.narHash; };
            nixpkgs-r = { rev = nixpkgs-r.rev; narHash = nixpkgs-r.narHash; };
          };
        })
        dockerModule
        ./encryption.nix
        ./base.nix
        ({ lib, ... }: {
          hardware.graphics = {
            package = rollingFor.mesa.mesa;
            package32 = rollingFor.mesa.pkgsi686Linux.mesa;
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
        # Hold a key for accents (Gimbal Manager M7).
        ./desktop/accents.nix
        ./desktop/displays.nix
        ./desktop/noctalia.nix
        ./desktop/noctalia-package.nix
        ./desktop/cursor.nix
        ./desktop/window-buttons.nix
        ./desktop/fonts.nix
        (import ./desktop/video.nix { rollingPkgs = rollingFor.mesa; })
        (import ./desktop/files.nix {
          gimbalFiles = gimbal-files.packages.${system}.gimbal-files;
        })
        # Gimbal Text replaces GNOME Text Editor. The module installs the
        # package, enables its polkit action and makes it the default for its
        # MIME types (text/plain, Markdown, Nix and the source/config types in
        # packaging/io.github.kcanady21.GimbalText.desktop).
        gimbal-text.nixosModules.default
        { programs.gimbal-text.enable = true; }
        # The GNOME desktop module in nixpkgs includes GNOME Text Editor; it
        # is not installed today, but keep it out if a future module pulls it
        # in.
        ({ pkgs, ... }: { environment.gnome.excludePackages = [ pkgs.gnome-text-editor ]; })
        # Gimbal Terminal, the default terminal, beside Ghostty.
        gimbal-terminal.nixosModules.default
        ./desktop/terminal.nix
        ./storage.nix
        ./swap.nix
        ./laptop.nix
        ./power.nix
        ./network.nix
        ./users.nix
        ./computer.nix
        ./sharing.nix
        ./firewall.nix
        ./gaming.nix
        ./printing.nix
        # Gimage is the image viewer. Its module installs the package and makes
        # it the default for every image type in its desktop file, with
        # lib.mkDefault so desktop/files.nix keeps its own choices. Gimbal OS
        # never installed Loupe, so there is nothing to exclude.
        gimage.nixosModules.default
        { programs.gimage.enable = true; }
        # Gimbal Manager: Settings (Wi-Fi, with the eduroam form) and, through
        # gimbald, apps imported from .deb files (apps.nix). Wi-Fi needs no
        # root: the user is in the networkmanager group. gimbald, the root
        # service that installs apps and rebuilds, runs on installed systems
        # only; the USB stick has nothing to rebuild.
        # age (1.3, with its batchpass plugin): Export & restore's optional
        # password (M24); Gimbal Manager hands it the password on a pipe.
        ({ pkgs, ... }: {
          environment.systemPackages = [ gimbal-manager.packages.${system}.default pkgs.age ];
        })
        # Its Background portal backend (gimbal-portal, M23): Flatpak apps
        # may ask to start at login or keep running, and an app left running
        # with no window is asked about. xdg-desktop-portal reads this when it
        # starts, so it takes effect at the next login.
        {
          xdg.portal.extraPortals = [ gimbal-manager.packages.${system}.default ];
          xdg.portal.config.mango."org.freedesktop.impl.portal.Background" = [ "gimbal-manager" ];
        }
        gimbal-manager.nixosModules.default
        ({ config, ... }: { services.gimbald.enable = !config.gimbal.live; })
        # Local AI's director (gimbal-manager AI4): gimbal-ai's user unit,
        # on every installed system. It runs only while Gimbal Manager's
        # marker (~/.config/gimbal-ai/run) exists: AI on and a model. Only
        # once the gimbal-manager input has the module (its release moves the
        # input; before that, nothing changes).
        (if gimbal-manager.nixosModules ? gimbal-ai
         then ({ config, ... }: { services.gimbal-ai.enable = !config.gimbal.live; })
         else { })
        # The weekly update check for imported .debs and AppImages (P5d, U6).
        (import ./desktop/update-check.nix { gimbalManager = gimbal-manager.packages.${system}.default; })
        (import ./desktop/welcome.nix { gimbalManager = gimbal-manager.packages.${system}.default; })
        ./apps.nix
        # Drives mounted at start (Gimbal Manager M3, drives.json).
        ./drives.nix
        # The everyday GNOME tools Gimbal OS ships, and Disk Usage Analyzer,
        # which Gimbal Files offers in its menus when it is installed.
        ./desktop/apps.nix
        ./desktop/hidden-launchers.nix
      ];
    in {
      # Changes only when a newer Gimbal OS needs a newer installer, for
      # example when machine.json replaces configuration.nix. Installed
      # systems and the installer compare this number before taking an update.
      lib.installerInterface = 1;

      # One imported .deb or AppImage built as the person, before any
      # password, for Gimbal Manager's trial launch (gimbal-manager-prompts/
      # M50-the-screener.md, B3): the builders apps.nix uses, with this
      # flake's own nixpkgs. `app` is the entry Gimbal Manager would install
      # (id, file, sha256, version, depends, mode); the file is already in
      # the store, added by the person.
      lib.trialApp = { kind, app }:
        let pkgs = import nixpkgs { inherit system; };
        in if kind == "appimage"
          then (pkgs.callPackage ./lib/appimage-app.nix { }) app
          else if kind == "tar"
          then (pkgs.callPackage ./lib/tar-app.nix { }) app
          else (pkgs.callPackage ./lib/deb-app.nix { }) app;

      # The installer writes the hardware and host-specific module.
      # Accept either the original single-path call (so an existing install
      # without the new setting still evaluates) or the attrset form carrying
      # the detected Framework hardware-profile key.
      lib.mkInstalledSystem = args:
        let
          machine = if builtins.isPath args then args else args.machine;
          hardwareProfile =
            if builtins.isPath args then null
            else (args.hardwareProfile or null);
          hardwareModules =
            if hardwareProfile != null && builtins.hasAttr hardwareProfile frameworkModules
            then [ frameworkModules.${hardwareProfile} ]
            else [ ];
        in nixpkgs.lib.nixosSystem {
          inherit system;
          specialArgs.kernelSkipFile = (builtins.dirOf machine) + "/kernel-skip.json";
          # Written by gimbald beside configuration.nix (apps.nix).
          specialArgs.appsFile = (builtins.dirOf machine) + "/apps.json";
          # gimbald's apps held back on their last rolling revision (M41).
          specialArgs.appsHeldFile = (builtins.dirOf machine) + "/apps-held.json";
          # gimbald's pinned apps (M45), beside apps.json.
          specialArgs.appsPinnedFile = (builtins.dirOf machine) + "/apps-pinned.json";
          # Also gimbald's: Settings → Drives (drives.nix).
          specialArgs.drivesFile = (builtins.dirOf machine) + "/drives.json";
          # And Settings → Keyboard's main layout (keyboard.nix).
          specialArgs.keyboardFile = (builtins.dirOf machine) + "/keyboard.json";
          # And Settings → Power's lid, power button and delay (power.nix).
          specialArgs.powerFile = (builtins.dirOf machine) + "/power.json";
          # And Settings → Users' people, your name, automatic login (users.nix).
          specialArgs.usersFile = (builtins.dirOf machine) + "/users.json";
          # And Settings → Time & language's automatic time zone, language,
          # formats and name (computer.nix).
          specialArgs.computerFile = (builtins.dirOf machine) + "/computer.json";
          # And Settings → Sharing's remote login, shared folders and
          # remote desktop (sharing.nix).
          specialArgs.sharingFile = (builtins.dirOf machine) + "/sharing.json";
          # And Settings → Firewall's openings (firewall.nix).
          specialArgs.firewallFile = (builtins.dirOf machine) + "/firewall.json";
          # And Settings → Graphics & gaming's switches (gaming.nix).
          specialArgs.gamingFile = (builtins.dirOf machine) + "/gaming.json";
          modules = desktopModules ++ [ ./laptop-apps.nix machine ] ++ hardwareModules;
        };

      nixosConfigurations.gimbal-vm = nixpkgs.lib.nixosSystem {
        inherit system;
        specialArgs.kernelSkipFile = ./kernel-skip.json;
        specialArgs.appsFile = null;
        specialArgs.appsHeldFile = null;
        specialArgs.appsPinnedFile = null;
        specialArgs.drivesFile = null;
        specialArgs.keyboardFile = null;
        specialArgs.powerFile = null;
        specialArgs.usersFile = null;
        specialArgs.computerFile = null;
        specialArgs.sharingFile = null;
        specialArgs.firewallFile = null;
        specialArgs.gamingFile = null;
        # laptop-apps.nix as on installed systems: Flatpak with Flathub
        # (Gimbal Manager P5b is tested against it here).
        modules = desktopModules ++ [ ./laptop-apps.nix ./hardware-configuration.nix ./configuration.nix ];
      };

      nixosConfigurations.gimbal-installer = nixpkgs.lib.nixosSystem {
        inherit system;
        specialArgs = {
          gimbalSource = self.outPath;
          gimbalRev = installerRev;
          gimbalRevDate = self.lastModified or 0;
          gimbalInterface = self.lib.installerInterface;
          gimbalInputSources = installerInputSources;
          # The Gimbal apps built from source, the same store paths installed
          # systems use. On the ISO, the install copies them from the stick
          # instead of compiling them (or downloading them from the Gimbal
          # cache) when stable still has these versions.
          gimbalAppPackages = builtins.attrValues gimbalApps;
          # The live desktop uses the same kernel module as installed systems.
          kernelSkipFile = ./kernel-skip.json;
          # Nothing to import on the USB stick.
          appsFile = null;
          appsHeldFile = null;
          appsPinnedFile = null;
          drivesFile = null;
          keyboardFile = null;
          powerFile = null;
          usersFile = null;
          computerFile = null;
          sharingFile = null;
          firewallFile = null;
          gamingFile = null;
        };
        modules = desktopModules ++ [
          ./installer/iso.nix
          gimbal-installer.nixosModules.default
          ./installer/live.nix
        ];
      };

      packages.${system} = {
        # M45: the Store's index for the newest Gimbal OS, so Gimbal Manager
        # can check a pinned NixOS app or recipe against its package set:
        #   nix build github:Kcanady21/gimbal-nix/<rev>#nixpkgs-index
        nixpkgs-index =
          let
            index = self.lib.mkInstalledSystem ./cache/reference.nix;
          in
          nixpkgs.legacyPackages.${system}.lib.findFirst
            (p: p.name == "nixpkgs-apps.json")
            (throw "the reference system has no nixpkgs-apps.json")
            index.config.environment.systemPackages;
        installer-iso = self.nixosConfigurations.gimbal-installer.config.system.build.isoImage;
        # R as the R recipe installs it (HANDOFF-16): nix build .#gimbal-r
        gimbal-r = gimbalR;
        # The install-command sandbox's build tools (apps.nix, M42 A1):
        # nix build .#sandbox-tools
        sandbox-tools = nixpkgs.legacyPackages.${system}.callPackage ./packages/sandbox-tools.nix { };
        # AI8's browser for agents, and the Camoufox browser it drives:
        #   nix build .#camofox
        camoufox = nixpkgs.legacyPackages.${system}.callPackage ./packages/camofox/camoufox.nix { };
        camofox = nixpkgs.legacyPackages.${system}.callPackage ./packages/camofox {
          camoufox = nixpkgs.legacyPackages.${system}.callPackage ./packages/camofox/camoufox.nix { };
        };
        # AI8c: Firecrawl on this computer, with Camoufox as its browser:
        #   nix build .#firecrawl-browser   (the stand-in; its tests run in the build)
        #   nix build .#firecrawl-stack     (compose file, images, start/stop)
        firecrawl-browser = firecrawlFor.${system}.browser;
        firecrawl-stack = firecrawlFor.${system}.stack;
        # cache/build-cache.sh builds these.
        gimbal-apps = nixpkgs.legacyPackages.${system}.linkFarm "gimbal-apps"
          (nixpkgs.lib.mapAttrsToList (name: path: { inherit name path; }) (gimbalApps // gimbalCacheOnly));
      };

      checks.${system} = {
        # N6: the NixOS VM test that replaces the Ubuntu canary. Run with
        #   nix build .#checks.x86_64-linux.gimbal-session
        gimbal-session = import ./checks/gimbal-session.nix {
          pkgs = nixpkgs.legacyPackages.${system};
          gimbalSessionPkg = gimbal-session.packages.${system}.gimbal-session;
          gimbalSessionModule = gimbal-session.nixosModules.default;
          mangoPkg = mango.packages.${system}.mango;
        };

        # Handoff 12: home snapshots. Run with
        #   nix build .#checks.x86_64-linux.home-snapshots
        home-snapshots = import ./checks/home-snapshots.nix {
          pkgs = nixpkgs.legacyPackages.${system};
        };

        # HANDOFF-16: the R recipe on an installed system, and Gimbal's R
        # compiling and loading a package against an R profile. Run with
        #   nix build .#checks.x86_64-linux.r-recipe
        r-recipe = import ./checks/r-recipe.nix {
          inherit rPkgs gimbalR;
          installed = self.lib.mkInstalledSystem ./checks/r-recipe/machine.nix;
        };

        # HANDOFF-17: the Project Maya recipe on and off, the ROCm root Maya
        # builds against, and gimbal-maya's folder rules and move; HANDOFF-20:
        # following Maya's latest release (a fake upstream, offline). Run with
        #   nix build .#checks.x86_64-linux.maya-recipe
        maya-recipe = import ./checks/maya-recipe.nix {
          pkgs = nixpkgs.legacyPackages.${system};
          installed = self.lib.mkInstalledSystem ./checks/maya-recipe/machine.nix;
          plain = self.lib.mkInstalledSystem ./cache/reference.nix;
        };

        # M41 (D19): "Most up to date" and "Stable" apps and recipes, and an
        # app held back on its last rolling revision, on an installed
        # system. Evaluation only.
        #   nix build .#checks.x86_64-linux.apps-channels
        apps-channels = import ./checks/apps-channels.nix {
          pkgs = nixpkgs.legacyPackages.${system};
          inherit (nixpkgs) lib;
          installed = self.lib.mkInstalledSystem ./checks/apps-channels/machine.nix;
        };

        # HANDOFF-16 Phase 2: the install bridge's unit tests.
        #   nix build .#checks.x86_64-linux.gimbalr
        gimbalr = import ./checks/gimbalr.nix { inherit rPkgs gimbalR; };

        # HANDOFF-21 T2: Noctalia and the login screen from unstable with
        # Gimbal's configuration: login, plugins, the lock screen's password
        # path and the polkit dialog, in a VM of Gimbal's desktop. Run with
        #   nix build .#checks.x86_64-linux.rolling-noctalia
        # The weekly update holds Noctalia back when a rolling-noctalia*
        # check fails (checks/os-weekly/run.sh).
        rolling-noctalia = import ./checks/rolling/noctalia-login.nix {
          pkgs = nixpkgs.legacyPackages.${system};
          inherit (nixpkgs) lib;
          inherit desktopModules;
          specialArgs = testSpecialArgs;
          nixpkgsRev = nixpkgs.rev;
          extraModules = [ ./laptop-apps.nix ];
        };

        # HANDOFF-21 T4: Noctalia's and the greeter's NixOS modules (26.11's)
        # are still the same files as unstable's; otherwise the weekly update
        # stops and Kyle decides about importing unstable's module.
        rolling-noctalia-modules = import ./checks/rolling/modules.nix {
          pkgs = nixpkgs.legacyPackages.${system};
          group = "noctalia";
          base = nixpkgs;
          rolling = nixpkgs-noctalia;
          files = [
            "programs/wayland/noctalia.nix"
            "services/display-managers/noctalia-greeter.nix"
          ];
        };

        # HANDOFF-28: Mesa's drivers load in 26.11's programs, and the
        # desktop starts, locks and unlocks with them: the same machine as
        # rolling-noctalia, under a name of Mesa's group, so a Mesa that
        # breaks it is held back by itself.
        #   nix build .#checks.x86_64-linux.rolling-mesa
        rolling-mesa = import ./checks/rolling/mesa-drivers.nix {
          pkgs = nixpkgs.legacyPackages.${system};
          rolling = rollingFor.mesa;
        };
        rolling-mesa-login = self.checks.${system}.rolling-noctalia;

        # The default terminal (desktop/terminal.nix) on a real login: Alt+T, the
        # launcher, programs that need a terminal, a command that runs out of
        # memory, and tabs that come back.
        #   nix build .#checks.x86_64-linux.default-terminal
        default-terminal = import ./checks/default-terminal.nix {
          pkgs = nixpkgs.legacyPackages.${system};
          inherit (nixpkgs) lib;
          inherit desktopModules;
          specialArgs = testSpecialArgs;
          nixpkgsRev = nixpkgs.rev;
        };

        # HANDOFF-21 T6: Tailscale from unstable with the Tailscale recipe.
        rolling-tailscale = import ./checks/rolling/tailscale-recipe.nix {
          pkgs = nixpkgs.legacyPackages.${system};
          inherit (nixpkgs) lib;
          inherit rollingFor;
          gimbalManager = gimbal-manager.packages.${system}.default;
        };
        rolling-tailscale-modules = import ./checks/rolling/modules.nix {
          pkgs = nixpkgs.legacyPackages.${system};
          group = "tailscale";
          base = nixpkgs;
          rolling = nixpkgs-tailscale;
          files = [ "services/networking/tailscale.nix" ];
        };

        # HANDOFF-21 T7: Docker from unstable (package and module) with the
        # Docker recipe.
        rolling-docker = import ./checks/rolling/docker-recipe.nix {
          pkgs = nixpkgs.legacyPackages.${system};
          inherit (nixpkgs) lib;
          inherit rollingFor dockerModule;
        };

        # AI8: SearXNG and Camofox recipes, their gated user units and packages;
        # AI8c: the Firecrawl recipe, its compose file's rules, the stand-in.
        #   nix build .#checks.x86_64-linux.ai-tools-recipes
        ai-tools-recipes = import ./checks/ai-tools-recipes.nix {
          pkgs = nixpkgs.legacyPackages.${system};
          installed = self.lib.mkInstalledSystem ./checks/ai-tools-recipes/machine.nix;
          plain = self.lib.mkInstalledSystem ./cache/reference.nix;
          camofox = self.packages.${system}.camofox;
          searxngPackage = nixpkgs.legacyPackages.${system}.searxng;
          firecrawl = firecrawlFor.${system};
        };

        # M45: a pinned app keeps its package set when the sets move, and a
        # pin beats a hold; unpinned apps move. Evaluation only.
        #   nix build .#checks.x86_64-linux.apps-pinned
        apps-pinned = import ./checks/apps-pinned.nix {
          pkgs = nixpkgs.legacyPackages.${system};
          inherit (nixpkgs) lib;
          installed = self.lib.mkInstalledSystem ./checks/apps-pinned/machine.nix;
        };

        # M49: an app from a project's own flake (PengVIn at one commit), its
        # menu entry, and a refused local path. Evaluation only.
        #   nix build .#checks.x86_64-linux.apps-flakes
        # M50 B3: lib.trialApp evaluates for a .deb and an AppImage.
        trial-app = import ./checks/trial-app.nix {
          pkgs = nixpkgs.legacyPackages.${system};
          inherit (nixpkgs) lib;
          trialApp = self.lib.trialApp;
        };
        # M52 r1 F11: real builds of small fixture tars in patch and fhs modes.
        tar-app-build = import ./checks/tar-app-build.nix {
          pkgs = nixpkgs.legacyPackages.${system};
          inherit (nixpkgs) lib;
          trialApp = self.lib.trialApp;
        };
        # M54: an imported .deb's extra options reach its program.
        deb-extra-flags = import ./checks/deb-extra-flags.nix {
          pkgs = nixpkgs.legacyPackages.${system};
          inherit (nixpkgs) lib;
          trialApp = self.lib.trialApp;
        };
        # An app that looks for libdbus as it runs finds it (file dialogs).
        find-dbus = import ./checks/find-dbus.nix {
          pkgs = nixpkgs.legacyPackages.${system};
          inherit (nixpkgs) lib;
        };
        # HANDOFF-27 C: the weekly report's "behind upstream" list, with faked
        # answers: it counts what it couldn't check, and nothing waits for it.
        #   nix build .#checks.x86_64-linux.os-weekly-behind
        os-weekly-behind =
          let pkgs = nixpkgs.legacyPackages.${system}; in
          pkgs.runCommand "os-weekly-behind.txt" { nativeBuildInputs = [ pkgs.python3 pkgs.procps ]; } ''
            cp -r ${./checks/os-weekly} os-weekly
            python3 -B os-weekly/test_behind.py
            bash os-weekly/test-behind.sh "$PWD/os-weekly"
            echo ok > $out
          '';
        # HANDOFF-27 A: what an imported app may add to the system.
        #   nix build .#checks.x86_64-linux.imported-apps
        imported-apps = import ./checks/imported-apps.nix {
          pkgs = nixpkgs.legacyPackages.${system};
          inherit (nixpkgs) lib;
          installed = self.lib.mkInstalledSystem ./checks/imported-apps/machine.nix;
          flakes = self.lib.mkInstalledSystem ./checks/apps-flakes/machine.nix;
        };
        # M51: what makes a downloaded app start in its room.
        room-wrap = import ./checks/room-wrap.nix {
          pkgs = nixpkgs.legacyPackages.${system};
          inherit (nixpkgs) lib;
        };
        apps-flakes = import ./checks/apps-flakes.nix {
          pkgs = nixpkgs.legacyPackages.${system};
          inherit (nixpkgs) lib;
          installed = self.lib.mkInstalledSystem ./checks/apps-flakes/machine.nix;
          bad = self.lib.mkInstalledSystem ./checks/apps-flakes/bad/machine.nix;
        };

        # M45 A3: Docker and Tailscale pinned across an input move, in a VM.
        #   nix build .#checks.x86_64-linux.apps-pinned-vm
        apps-pinned-vm = import ./checks/apps-pinned-vm.nix {
          pkgs = nixpkgs.legacyPackages.${system};
          inherit (nixpkgs) lib;
          inherit rollingFor dockerModule;
        };

        # HANDOFF-15: an IPsec VPN typed in with a gateway name connects on a
        # network whose DNS passes no DNSSEC signatures, before and after an
        # update with the VPN on. Run with
        #   nix build .#checks.x86_64-linux.ipsec-gateway-name
        ipsec-gateway-name = import ./checks/ipsec-gateway-name.nix {
          pkgs = nixpkgs.legacyPackages.${system};
          inherit (nixpkgs) lib;
        };

        # The snapshot tool's unit tests (they run in its build).
        gimbal-snapshots = nixpkgs.legacyPackages.${system}.callPackage ./snapshots { };
      };
    };
}
