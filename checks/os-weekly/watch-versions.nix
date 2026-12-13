# The watch list (watch.nix) with each package's version on 26.11
# (`stable`), on unstable (`unstable`) and in Gimbal OS (`gimbal`: the
# rolling group's copy of unstable, or 26.11), for behind.py.
#   nix eval --impure --json --expr 'import ./watch-versions.nix "path:<flake>"'
flakeRef:
let
  f = builtins.getFlake flakeRef;
  system = "x86_64-linux";
  set = input: f.inputs.${input}.legacyPackages.${system};
  base = set "nixpkgs";
  unstable = set "nixpkgs-unstable";
  version = pkgs: attr:
    let r = builtins.tryEval (pkgs.${attr}.version or null); in
    if r.success then r.value else null;
in
map
  (w: w // {
    stable = version base w.attr;
    unstable = version unstable w.attr;
    gimbal = if w ? rolling then version (set "nixpkgs-${w.rolling}") w.attr else version base w.attr;
    rollingRev = if w ? rolling then f.inputs."nixpkgs-${w.rolling}".rev else null;
  })
  (import ./watch.nix)
