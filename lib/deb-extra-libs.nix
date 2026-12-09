# Libraries a vendor's .deb uses without naming them in its Depends:,
# because on Ubuntu something else the person installs brings them (lib/
# deb-app.nix adds these for the package of that name). Checked by building
# the .deb as Gimbal imports it.
pkgs:
{
  # RStudio's R session links R's own library (libR.so), which Ubuntu's
  # r-base installs beside RStudio; Posit's .deb doesn't list it. The
  # welcome installs R from NixOS too, the same package (Kyle's desktop,
  # Dec 9: nixpkgs 8ce6465's own RStudio doesn't build).
  # R keeps its libraries in lib/R/lib, where the patcher doesn't look.
  rstudio = [
    (pkgs.runCommand "R-libraries" { } ''
      mkdir -p $out/lib
      ln -s ${pkgs.R}/lib/R/lib/*.so $out/lib/
    '')
  ];
}
