{ config, lib, pkgs, kernelSkipFile, ... }:
let
  selectKernel = import ./select.nix { inherit lib; };
  latest = pkgs.linuxPackages_latest;
  selected = selectKernel pkgs config.gimbal.kernel.skip;
  # Depend on the stock kernel's store paths without adding its build recipe.
  # Nix substitutes these inputs from a trusted cache or fails if unavailable.
  cacheOnly = packages: packages.extend (_: previous: {
    kernel =
      let
        kernel = previous.kernel;
        outputs = lib.genAttrs kernel.outputs (name:
          let
            output = kernel.${name};
            path = builtins.unsafeDiscardStringContext output.outPath;
          in output // { outPath = builtins.appendContext path { ${path}.path = true; }; }
        );
      in kernel // outputs // { inherit (outputs.out) outPath; };
  });
in
{
  options.gimbal.kernel.skip = lib.mkOption {
    type = lib.types.listOf lib.types.str;
    default = if builtins.pathExists kernelSkipFile then
      builtins.fromJSON (builtins.readFile kernelSkipFile)
    else [ ];
    description = "Exact kernel versions to skip. Set this list in kernel-skip.json.";
  };

  config.boot.kernelPackages =
    if selected.kernel.version == latest.kernel.version then latest
    else cacheOnly selected;
}
