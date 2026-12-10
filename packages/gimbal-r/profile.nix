# The person's R profile (HANDOFF-16), built by `gimbal-r` from R's own
# nixpkgs snapshot, the one R itself comes from (never Gimbal's base
# nixpkgs: two versions of a library in one R process break it). `pkgs` is
# that package set: share/gimbal-r/env.nix passes it (default.nix), and
# checks/r-recipe.nix.
#
# - libraries: nixpkgs attributes (`gdal`, `libxml2`): their headers,
#   libraries, pkg-config files and *-config helpers, and those of the
#   libraries their headers bring in (propagated), so a package that links
#   them finds every one in the profile's lib/;
# - rpackages: nixpkgs rPackages names, ready-built (Phase 2).
{ pkgs, libraries ? [ ], rpackages ? [ ] }:
let
  inherit (pkgs) lib;
  get = set: what: n:
    lib.attrByPath (lib.splitString "." n)
      (throw "R's package set has no ${what} called ${n}") set;
  # Always there: the libraries R itself links (`R CMD config --ldflags`),
  # which Ubuntu's r-base-dev brings. rJava's JRI links them by name.
  base = [ "zlib" "bzip2" "xz" "zstd" "libdeflate" "pcre2" "icu" ];
  asked = map (get pkgs "library") (lib.unique (base ++ libraries));

  # dev outputs propagate the libraries their headers include.
  propagated = p: (p.propagatedBuildInputs or [ ]) ++ (p.dev.propagatedBuildInputs or [ ]);
  closure = lib.genericClosure {
    startSet = map (p: { key = p.outPath; pkg = p; }) asked;
    operator = { pkg, ... }:
      map (p: { key = p.outPath; pkg = p; })
        (lib.filter (p: lib.isDerivation p) (propagated pkg));
  };
  libs = map (x: x.pkg) closure;
  outputsOf = p: map (o: p.${o}) (lib.filter (o: lib.elem o [ "out" "lib" "dev" "bin" ]) (p.outputs or [ "out" ]));
in
pkgs.buildEnv {
  name = "gimbal-r-profile";
  paths = lib.concatMap outputsOf libs
    ++ map (get pkgs.rPackages "R package") (lib.unique rpackages)
    # libstdc++ and libgfortran, for packages loaded outside R's own
    # process image (they're R's, so the versions match).
    ++ [ pkgs.stdenv.cc.cc.lib pkgs.gfortran.cc.lib ];
  pathsToLink = [ "/bin" "/include" "/lib" "/share/pkgconfig" "/library" ];
  ignoreCollisions = true;
}
