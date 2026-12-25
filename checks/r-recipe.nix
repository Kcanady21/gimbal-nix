# HANDOFF-16: the R recipe. Run with
#   nix build .#checks.x86_64-linux.r-recipe
#
# 1. An installed system with the recipe on (checks/r-recipe/) evaluates,
#    installs Gimbal's R instead of NixOS's plain R, points RStudio at it,
#    and builds RStudio from R's own package set.
# 2. Gimbal's R, in the build sandbox with a scratch HOME and an R profile
#    holding libxml2: R CMD config gives the profile's flags; a small package
#    finds libxml2 through pkg-config, compiles, records only the profile's
#    path for it (no /nix/store folder of libxml2) and loads; linking by
#    name works with no -L; R's 15 recommended packages are in R's own
#    library; the personal library is first; and an R session started the way RStudio starts one
#    (bin/exec/R, not bin/R) gets the same PATH and library through
#    Rprofile.site.
{ rPkgs, gimbalR, installed }:
let
  inherit (rPkgs) lib;
  cfg = installed.config;
  sysPkgs = cfg.environment.systemPackages;
  outs = map (p: p.outPath or "") sysPkgs;
  plain = builtins.unsafeDiscardStringContext;
  # The system lists what RStudio adds to it (lib/imported-app.nix); RStudio
  # itself is the package behind that.
  listed = lib.findFirst (p: lib.hasPrefix "rstudio" (p.name or "")) null sysPkgs;
  rstudio = listed.importedApp or listed;
  facts = {
    "the recipe installs Gimbal's R" = lib.elem gimbalR.outPath outs;
    "NixOS's plain R is left out" = !(lib.elem installed.pkgs.R.outPath outs);
    "RStudio is installed" = rstudio != null;
    "RStudio uses Gimbal's R" = rstudio != null
      && lib.hasInfix (plain "${gimbalR}/bin/R") (plain (rstudio.postFixup or ""));
    "RStudio is built from R's own package set" = rstudio != null
      && (rstudio.stdenv.cc.outPath or "") == rPkgs.stdenv.cc.outPath;
    "the login update runs for the recipe's users" =
      (cfg.systemd.user.services.gimbal-r-update.unitConfig.ConditionUser or [ ]) == [ "|gimbal" ];
  };
  failed = lib.attrNames (lib.filterAttrs (_: ok: !ok) facts);
  profile = import ../packages/gimbal-r/profile.nix { pkgs = rPkgs; libraries = [ "libxml2" ]; };
in
assert lib.assertMsg (failed == [ ]) "R recipe: ${lib.concatStringsSep "; " failed}";
rPkgs.runCommand "r-recipe-check" { nativeBuildInputs = [ rPkgs.patchelf ]; } ''
  set -euo pipefail
  export HOME=$TMPDIR/home
  P=$HOME/.local/state/gimbal-r/profile
  mkdir -p $HOME/.local/state/gimbal-r
  ln -s ${profile} $P
  R=${gimbalR}/bin/R
  Rscript=${gimbalR}/bin/Rscript

  echo "== R CMD config"
  [ "$($R CMD config CPPFLAGS)" = "-I$P/include" ]
  [ "$($R CMD config LDFLAGS)" = "-L$P/lib -Wl,-rpath,$P/lib" ]

  echo "== a package that links libxml2 through pkg-config"
  mkdir -p pkg/src lib
  printf 'Package: gimbalxml\nVersion: 0.1\nTitle: Test\nDescription: Test.\nLicense: MIT\nAuthor: Gimbal\nMaintainer: Gimbal <gimbal@example.org>\n' > pkg/DESCRIPTION
  echo 'useDynLib(gimbalxml)' > pkg/NAMESPACE
  cat > pkg/src/a.c <<'C'
  #include <libxml/xmlversion.h>
  #include <Rinternals.h>
  SEXP gimbal_xml_version(void) { return Rf_mkString(LIBXML_DOTTED_VERSION); }
  C
  printf 'PKG_CPPFLAGS = $(shell pkg-config --cflags libxml-2.0)\nPKG_LIBS = $(shell pkg-config --libs libxml-2.0)\n' > pkg/src/Makevars
  $R CMD INSTALL -l lib pkg
  rpath=$(patchelf --print-rpath lib/gimbalxml/libs/gimbalxml.so)
  echo "rpath: $rpath"
  case ":$rpath:" in *":$P/lib:"*) ;; *) echo "the profile's path isn't recorded"; exit 1 ;; esac
  case "$rpath" in *libxml2*) echo "libxml2's store folder is recorded"; exit 1 ;; esac
  v=$($Rscript -e 'library(gimbalxml, lib.loc = "lib"); cat(.Call("gimbal_xml_version"))')
  echo "loads, libxml2 $v"
  [ "$v" = "${rPkgs.libxml2.version}" ]

  echo "== linking by name with no -L, as configure scripts do (sf, terra)"
  echo 'int main(void) { return 0; }' > t.c
  # R CMD runs any other command in R's environment.
  $R CMD sh -c '$("$R_HOME/bin/R" CMD config CC) t.c -o t -lxml2 -licuuc -lzstd -ldeflate -lpcre2-8' \
    || { echo "can't link by name"; exit 1; }
  echo "links"

  echo "== R's 15 recommended packages and the bridge are in R's own library"
  $Rscript -e 'ip <- installed.packages(lib.loc = .Library, priority = "recommended")
    stopifnot(nrow(ip) == 16, "gimbalr" %in% rownames(ip)); library(Matrix); library(mgcv)'

  echo "== the install bridge is on, and R.home()'s Rscript is Gimbal's too"
  $Rscript -e 'stopifnot(identical(environmentName(environment(utils::install.packages)), "gimbalr"))'
  env -u GIMBAL_R ${gimbalR}/lib/R/bin/Rscript -e 'stopifnot(nzchar(Sys.getenv("LIBRARY_PATH")),
    identical(environmentName(environment(utils::install.packages)), "gimbalr"))'
  $Rscript -e 'idx <- gimbalr:::nix_index(); stopifnot(nrow(idx) > 20000, "data.table" %in% idx$name)'

  echo "== the personal library comes first, and exists"
  first=$($Rscript -e 'cat(.libPaths()[1])')
  case "$first" in "$HOME"/R/x86_64-pc-linux-gnu-library/*) ;; *) echo "first library: $first"; exit 1 ;; esac
  [ -d "$first" ]

  echo "== a session started as RStudio starts one"
  rm -rf "$first"
  h=${gimbalR}/lib/R
  got=$(env -u GIMBAL_R -u R_LIBS_USER PATH=${rPkgs.coreutils}/bin R_HOME=$h R_SHARE_DIR=$h/share \
    R_INCLUDE_DIR=$h/include R_DOC_DIR=$h/doc LD_LIBRARY_PATH=$h/lib \
    $h/bin/exec/R --no-echo --no-save -e 'cat(Sys.getenv("PATH"), .libPaths()[1], Sys.getenv("LIBRARY_PATH"), sep = "\n")')
  echo "$got"
  echo "$got" | head -1 | grep -q "^$P/bin:"
  echo "$got" | sed -n 2p | grep -q "^$HOME/R/x86_64-pc-linux-gnu-library/"
  [ "$(echo "$got" | sed -n 3p)" = "$P/lib" ]
  [ -d "$first" ]

  touch $out
''
