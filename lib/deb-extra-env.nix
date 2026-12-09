# Settings a vendor's .deb program needs on NixOS, by package name: given to
# every wrapper lib/deb-app.nix makes for it (patch mode; as defaults, so a
# person's own setting wins).
pkgs:
{
  # RStudio looks for R with `/usr/bin/which R`, then /usr/bin/R,
  # /usr/local/bin/R and /opt/local/bin/R, none of which exist on NixOS: it
  # said "R not found" with R installed (Kyle's laptop, Dec 9). Point it at
  # the R its libraries already come from (lib/deb-extra-libs.nix), so it
  # works whether or not the welcome's R was installed too.
  rstudio = {
    RSTUDIO_WHICH_R = "${pkgs.R}/bin/R";
  };
}
