# Libraries a vendor's .deb uses without naming them in its Depends:,
# because on Ubuntu something else the person installs brings them (lib/
# deb-app.nix adds these for the package of that name). Checked by building
# the .deb as Gimbal imports it. `gimbalR`: as in lib/deb-extra-env.nix.
{ pkgs, gimbalR ? null }:
let
  R = if gimbalR != null then gimbalR.R else pkgs.R;
in
{
  # RStudio's R session links R's own library (libR.so), which Ubuntu's
  # r-base installs beside RStudio; Posit's .deb doesn't list it. It's the
  # R of Gimbal's R (HANDOFF-16), from R's own snapshot, as RStudio itself
  # is (apps.nix), so the session loads one version of each library.
  # R keeps its libraries in lib/R/lib, where the patcher doesn't look.
  rstudio = [
    (pkgs.runCommand "R-libraries" { } ''
      mkdir -p $out/lib
      ln -s ${R}/lib/R/lib/*.so $out/lib/
    '')
  ];
}
