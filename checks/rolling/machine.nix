# The reference machine (cache/reference.nix) with the Tailscale and Docker
# recipes on for its user (apps.json beside this file): the configuration
# the weekly update reads their versions from (gimbal-vm has neither
# recipe), and what checks/rolling/ evaluates. Only evaluated.
{ imports = [ ../../cache/reference.nix ]; }
