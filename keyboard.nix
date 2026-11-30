# One keyboard layout everywhere a secret is typed (Handoff 07 L1).
#
# Imported by BOTH the shared desktopModules (installed systems and the test
# VM) and installer/iso.nix (the live installer). The installed system and
# the live ISO therefore derive their layout from this single setting rather
# than carrying two copies that can drift apart.
#
# Workman is an XKB variant (us(workman)); there is no ready-made kbd console
# map for it, so console.useXkbConfig generates one with ckbcomp. In nixpkgs
# 26.11 the scripted stage 1 is gone and the systemd initrd is unconditional,
# so console.earlySetup places that keymap in the initrd for *both* the live
# ISO and installed systems: the LUKS passphrase prompt at boot is Workman,
# matching what was typed at install time and at the greeter.
{ lib, ... }:
{
  services.xserver.xkb = {
    layout = "us";
    variant = "workman";
  };

  console.useXkbConfig = true;
  console.earlySetup = true;
}
