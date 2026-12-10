# R that just works on Gimbal OS (HANDOFF-16, Phase 1): R from R's own
# nixpkgs snapshot (flake input `nixpkgs-r`), given an R home of its own so
# every way R starts (R, Rscript, R CMD, RStudio's R session, parallel
# workers) finds the compilers and the person's R profile.
#
# The R profile is a per-user Nix profile at a fixed path,
# ~/.local/state/gimbal-r/profile (never moved: compiled packages record
# it). It holds the system libraries packages need (their headers,
# libraries and pkg-config files) and ready-built R packages. The `gimbal-r`
# command adds to it, without a password or a system rebuild.
#
# Phase 2: the bridge, the R package gimbalr (r/gimbalr), in R's own
# library. Rprofile.site turns it on: install.packages() takes Nix's
# ready-built copies first and adds system libraries before compiling.
# It gets everything it needs as files: the index of R's snapshot's R
# packages, the Debian names Gimbal translates (lib/deb-depends.nix and
# lib/deb-programs.nix, also used to build the profile), a private pak and
# the gimbal-r command.
#
# Everything here is built from one package set: call this with R's
# snapshot (rPkgs.callPackage), never Gimbal's base nixpkgs.
{ lib, pkgs, runCommand, writeText, R, rPackages, gcc, gfortran, gnumake, cmake
, pkg-config, gnused, gnugrep, gawk, coreutils, jq, bash, nixpkgsSource, nixpkgsRev
, debTables ? { depends = ../../lib/deb-depends.nix; programs = ../../lib/deb-programs.nix; }
, gimbalrSource ? ../../r/gimbalr }:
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
  # The bridge, built and installed like any R package.
  gimbalr = rPackages.buildRPackage {
    name = "gimbalr-0.1.0";
    src = gimbalrSource;
  };
  # The snapshot's R packages: CRAN name, rPackages name, version, repo.
  rIndex = runCommand "gimbal-r-index.tsv" { nativeBuildInputs = [ jq ]; } ''
    m=${nixpkgsSource}/pkgs/development/r-modules
    for repo in cran bioc; do
      jq -r --arg repo $repo '.packages | to_entries[] | [.value.name, .key, .value.version, $repo] | @tsv' \
        $m/$repo-packages.json
    done | sort -t "$(printf '\t')" -k1,1 -u > $out
    [ "$(wc -l < $out)" -gt 20000 ] || { echo "the R package index is too short" >&2; exit 1; }
  '';
  # The Debian names the profile can translate.
  debNames = writeText "gimbal-r-debian-names.txt" (lib.concatStringsSep "\n"
    (lib.unique (lib.attrNames (import debTables.depends pkgs) ++ lib.attrNames (import debTables.programs pkgs))) + "\n");
in
runCommand "gimbal-r-${R.version}" {
  passthru = { inherit R tools nixpkgsRev gimbalr rIndex debNames; };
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
  # The bridge is copied, not linked, and marked as part of this R
  # (Priority: recommended, which R won't take from a package's own
  # DESCRIPTION): renv keeps R's base and recommended packages inside its
  # projects, so the bridge works there, and doesn't warn about it.
  cp -r ${gimbalr}/library/gimbalr $home/library/
  chmod -R u+w $home/library/gimbalr
  echo "Priority: recommended" >> $home/library/gimbalr/DESCRIPTION
  HOME=$TMPDIR ${R}/bin/Rscript -e 'f <- commandArgs(TRUE)[1]; m <- readRDS(f);
    m$DESCRIPTION["Priority"] <- "recommended"; saveRDS(m, f)' $home/library/gimbalr/Meta/package.rds
  chmod -R a-w $home/library/gimbalr
  # pak, for the bridge only: a library of its own, not on .libPaths().
  mkdir -p $out/lib/gimbal-r/pak-library
  ln -s ${rPackages.pak}/library/pak $out/lib/gimbal-r/pak-library/
  for f in $src/bin/*; do
    case "''${f##*/}" in R|Rscript) ;; *) ln -s "$f" $home/bin/ ;; esac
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
    --subst-var-by rversion ${rVersion} \
    --subst-var-by cli $out/bin/gimbal-r \
    --subst-var-by index ${rIndex} \
    --subst-var-by debs ${debNames} \
    --subst-var-by paklib $out/lib/gimbal-r/pak-library \
    --subst-var-by ldso ${R.stdenv.cc.libc}/lib/ld-linux-x86-64.so.2

  ln -s ../lib/R/bin/R $out/bin/R
  # Rscript finds R's home through RHOME; R.home("bin")/Rscript, which
  # tools like callr start, is the same wrapper.
  cat > $home/bin/Rscript <<EOF
  #!${bash}/bin/bash
  export RHOME=$home
  exec ${R}/bin/Rscript "\$@"
  EOF
  chmod +x $home/bin/Rscript
  ln -s ../lib/R/bin/Rscript $out/bin/Rscript

  # The R profile: what builds it, and the command that changes it.
  cp ${./profile.nix} $out/share/gimbal-r/profile.nix
  cp ${debTables.depends} $out/share/gimbal-r/deb-depends.nix
  cp ${debTables.programs} $out/share/gimbal-r/deb-programs.nix
  cat > $out/share/gimbal-r/env.nix <<EOF
  # R's snapshot, as gimbal-r builds the profile from it. Called with the
  # profile's lists; its pkgs is the snapshot itself.
  let
    pkgs = import ${nixpkgsSource} { system = "x86_64-linux"; config = { }; overlays = [ ]; };
    tables = { depends = ./deb-depends.nix; programs = ./deb-programs.nix; };
  in {
    inherit pkgs;
    __functor = self: args: import ./profile.nix ({ inherit pkgs tables; } // args);
  }
  EOF
  substitute ${./gimbal-r.sh} $out/bin/gimbal-r \
    --subst-var-by bash ${bash}/bin/bash \
    --subst-var-by path ${lib.makeBinPath [ coreutils jq gnused gnugrep gawk ]} \
    --subst-var-by env $out/share/gimbal-r/env.nix \
    --subst-var-by rev ${nixpkgsRev} \
    --subst-var-by rversion ${R.version}
  chmod +x $out/bin/gimbal-r
  ${bash}/bin/bash -n $out/bin/gimbal-r
''
