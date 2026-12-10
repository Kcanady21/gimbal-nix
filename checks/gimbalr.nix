# HANDOFF-16 Phase 2: the bridge's own tests (r/gimbalr/tests), with R and
# testthat from R's snapshot. Run with
#   nix build .#checks.x86_64-linux.gimbalr
{ rPkgs, gimbalR }:
let
  R = rPkgs.rWrapper.override {
    packages = [ gimbalR.gimbalr rPkgs.rPackages.testthat rPkgs.rPackages.withr ];
  };
in
rPkgs.runCommand "gimbalr-tests" { nativeBuildInputs = [ R ]; } ''
  export HOME=$TMPDIR/home
  mkdir -p $HOME
  cd ${../r/gimbalr}/tests
  Rscript -e 'testthat::test_dir("testthat", package = "gimbalr", load_package = "installed",
                                 reporter = "summary", stop_on_failure = TRUE)'
  touch $out
''
