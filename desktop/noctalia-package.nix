# HANDOFF-21 (D19): Noctalia and its login screen are NixOS unstable's
# finished builds, the ones NixOS's servers build and cache for unstable.
# They're two of the most sensitive parts of the desktop (the login screen
# takes the password; Noctalia draws the lock screen, checks the password
# through PAM and is the polkit agent), and NixOS 26.11 doesn't take their
# new releases: on 26.05, Noctalia got one batch backport and then nothing
# while unstable went from 5.1 to 5.6. Noctalia has no security-only
# releases; its fixes come in its normal ones.
#
# They come from the `nixpkgs-noctalia` input, a copy of nixos-unstable that
# the weekly update moves only when checks/rolling/noctalia-login.nix and
# the module comparison pass; otherwise the last release that passed stays.
# Setting the modules' package options gives every user of them the same
# package: the shell in the session, `noctalia msg` on PATH (Gimbal Manager,
# Mango's key bindings), the login screen, its appearance helper and the
# polkit rule that names it, on installed systems and the live USB alike.
{ rollingFor, ... }:
{
  programs.noctalia.package = rollingFor.noctalia.noctalia;
  services.displayManager.noctalia-greeter.package = rollingFor.noctalia.noctalia-greeter;
}
