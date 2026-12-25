# The reference machine (cache/reference.nix) with apps.json beside it,
# holding this folder's fixtures (make-fixtures.sh). Only its system
# profile is built.
{ imports = [ ../../cache/reference.nix ]; }
