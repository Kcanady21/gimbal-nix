# The reference machine (cache/reference.nix) with the R recipe on for its
# user, NixOS's plain R chosen too (the welcome's before HANDOFF-16), and
# Posit's RStudio .deb (apps.json beside this file). Only evaluated.
{ imports = [ ../../cache/reference.nix ]; }
