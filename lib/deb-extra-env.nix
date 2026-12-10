# Settings a vendor's .deb program needs on NixOS, by package name: given to
# every wrapper lib/deb-app.nix makes for it (patch mode; as defaults, so a
# person's own setting wins). `gimbalR` is Gimbal's R (packages/gimbal-r),
# given for the apps built with R's own package set (apps.nix).
{ pkgs, gimbalR ? null }:
{
  # RStudio looks for R with `/usr/bin/which R`, then /usr/bin/R,
  # /usr/local/bin/R and /opt/local/bin/R, none of which exist on NixOS: it
  # said "R not found" with R installed (Kyle's laptop, Dec 9). Point it at
  # Gimbal's R (HANDOFF-16): its R home's site files give RStudio's R
  # session the compilers and the person's R profile, with or without the
  # R recipe, and the R its libraries come from (lib/deb-extra-libs.nix).
  rstudio = {
    RSTUDIO_WHICH_R = if gimbalR != null then "${gimbalR}/bin/R" else "${pkgs.R}/bin/R";
  };
}
