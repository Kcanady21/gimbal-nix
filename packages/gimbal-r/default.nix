# R that just works on Gimbal OS (HANDOFF-16, Phase 1): R from R's own
# nixpkgs snapshot (flake input `nixpkgs-r`), given an R home of its own so
# every way R starts (R, Rscript, R CMD, RStudio's R session, parallel
# workers) finds the compilers and the person's R profile.
#
# The R profile is a per-user Nix profile at a fixed path,
# ~/.local/state/gimbal-r/profile (never moved: compiled packages record
# it). It holds the system libraries packages need (their headers,
# libraries and pkg-config files) and, later, Nix-built R packages. The
# `gimbal-r` command adds to it, without a password or a system rebuild.
#
# Everything here is built from one package set: call this with R's
# snapshot (rPkgs.callPackage), never Gimbal's base nixpkgs.
{ lib, runCommand, R, rPackages, gcc, gfortran, gnumake, cmake, pkg-config, gnused
, coreutils, jq, bash, nixpkgsSource, nixpkgsRev }:
let
  rVersion = lib.versions.majorMinor R.version;
  # R's recommended packages, which every R from CRAN or Ubuntu's r-base has
  # in its own library and nixpkgs' R leaves out. Ready-built from the same
  # snapshot. They go in R's own library, not the site library: renv's
  # sandbox keeps only R's own library inside a project.
  recommended = map (n: rPackages.${n}) [
    "boot" "class" "cluster" "codetools" "foreign" "KernSmooth" "lattice"
    "MASS" "Matrix" "mgcv" "nlme" "nnet" "rpart" "spatial" "survival"
  ];
  # The build tools R CMD INSTALL and configure scripts look for on PATH.
  # The compilers themselves are R's own (its Makeconf names gcc and
  # gfortran by store path); they're also here for configure scripts that
  # call `gcc` or `cc` by name.
  tools = runCommand "gimbal-r-tools" { } ''
    mkdir -p $out/bin
    for p in ${gcc} ${gfortran} ${gnumake} ${cmake} ${pkg-config}; do
      for f in "$p"/bin/*; do
        [ -e "$out/bin/''${f##*/}" ] || ln -s "$f" "$out/bin/"
      done
    done
  '';
in
runCommand "gimbal-r-${R.version}" {
  passthru = { inherit R tools nixpkgsRev; };
  meta = {
    description = "R set up so installing packages works as on any computer";
    mainProgram = "R";
  };
} ''
  set -eu
  src=${R}/lib/R
  home=$out/lib/R
  mkdir -p $home/bin $home/etc $out/bin $out/share/gimbal-r

  # R's home: everything is R's own, except bin/R (which names its home),
  # etc/ (which gets the site files) and library/ (which gets the
  # recommended packages).
  for f in $src/*; do
    case "''${f##*/}" in bin|etc|library) ;; *) ln -s "$f" $home/ ;; esac
  done
  mkdir -p $home/library
  for f in $src/library/*; do ln -s "$f" $home/library/; done
  for p in ${lib.concatMapStringsSep " " (p: "${p}/library/*") recommended}; do
    ln -s "$p" $home/library/
  done
  for f in $src/bin/*; do
    [ "''${f##*/}" = R ] || ln -s "$f" $home/bin/
  done
  for f in $src/etc/*; do ln -s "$f" $home/etc/; done

  # bin/R: R's own script, with this home, and the R profile on the way in.
  ${gnused}/bin/sed -e "s|${R}/|$out/|g" $src/bin/R > $home/bin/R.tmp
  ${gnused}/bin/sed -i -e '/^R_HOME="''${R_HOME_DIR}"$/r ${./R-env.sh}' $home/bin/R.tmp
  grep -q GIMBAL_R_PROFILE $home/bin/R.tmp || { echo "bin/R: no place for Gimbal's settings" >&2; exit 1; }
  ${gnused}/bin/sed -i \
    -e "s|@tools@|${tools}/bin|g" \
    -e "s|@rversion@|${rVersion}|g" \
    $home/bin/R.tmp
  mv $home/bin/R.tmp $home/bin/R
  chmod +x $home/bin/R

  # Site files: R reads them in every session, RStudio's included.
  substitute ${./Renviron.site} $home/etc/Renviron.site
  cp ${./Makevars.site} $home/etc/Makevars.site
  substitute ${./Rprofile.site} $home/etc/Rprofile.site \
    --subst-var-by tools ${tools}/bin \
    --subst-var-by rversion ${rVersion}

  ln -s ../lib/R/bin/R $out/bin/R
  # Rscript finds R's home through RHOME.
  cat > $out/bin/Rscript <<EOF
  #!${bash}/bin/bash
  export RHOME=$home
  exec ${R}/bin/Rscript "\$@"
  EOF
  chmod +x $out/bin/Rscript

  # The R profile: what builds it, and the command that changes it.
  cp ${./profile.nix} $out/share/gimbal-r/profile.nix
  cat > $out/share/gimbal-r/env.nix <<EOF
  # R's snapshot, as gimbal-r builds the profile from it.
  args: import ./profile.nix ({
    pkgs = import ${nixpkgsSource} { system = "x86_64-linux"; config = { }; overlays = [ ]; };
  } // args)
  EOF
  substitute ${./gimbal-r.sh} $out/bin/gimbal-r \
    --subst-var-by bash ${bash}/bin/bash \
    --subst-var-by path ${lib.makeBinPath [ coreutils jq gnused ]} \
    --subst-var-by env $out/share/gimbal-r/env.nix \
    --subst-var-by rev ${nixpkgsRev} \
    --subst-var-by rversion ${R.version}
  chmod +x $out/bin/gimbal-r
  ${bash}/bin/bash -n $out/bin/gimbal-r
''
