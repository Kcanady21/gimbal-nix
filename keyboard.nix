# One keyboard layout everywhere a secret is typed (Handoff 07 L1, Handoff 08 B1).
#
# Imported by BOTH the shared desktopModules (installed systems and the test
# VM) and installer/iso.nix (the live installer). The installed system and
# the live ISO therefore derive their layout from this single setting rather
# than carrying two copies that can drift apart.
#
# The default is US QWERTY, which is what the live ISO boots with. The
# installer asks for the layout before anything secret is typed and writes the
# answer into the installed system's configuration.nix. The test VM keeps
# US Workman by setting the option in its configuration.nix.
#
# Workman is an XKB variant (us(workman)); there is no ready-made kbd console
# map for it, so console.useXkbConfig generates one with ckbcomp. In nixpkgs
# 26.11 the scripted stage 1 is gone and the systemd initrd is unconditional,
# so console.earlySetup places that keymap in the initrd for *both* the live
# ISO and installed systems: the LUKS passphrase prompt at boot uses the same
# layout as the greeter and the desktop session.
#
# Gimbal Manager's Settings → Keyboard (M6) changes the main layout later:
# gimbald writes keyboard.json beside configuration.nix, and mkInstalledSystem
# passes its path as `keyboardFile`. It wins over the installer's plain
# `gimbal.keyboard.*` lines in configuration.nix (mkOverride 90), which stay.
{ config, lib, keyboardFile ? null, ... }:
let
  cfg = config.gimbal.keyboard;
  chosen =
    if keyboardFile != null && builtins.pathExists keyboardFile
    then builtins.fromJSON (builtins.readFile keyboardFile)
    else null;
in
{
  options.gimbal.keyboard = {
    layout = lib.mkOption {
      type = lib.types.str;
      default = "us";
      example = "de";
      description = ''
        XKB layout name from xkeyboard-config, as accepted by setxkbmap
        (for example "us", "gb", "de", "fr" or "es"). Used by the X server
        setting, the console keymap, the initrd and Mango.
      '';
    };

    variant = lib.mkOption {
      type = lib.types.str;
      default = "";
      example = "workman";
      description = ''
        Optional XKB variant for the layout (for example "workman" for
        us(workman) or "nodeadkeys" for de(nodeadkeys)). Empty means no
        variant.
      '';
    };
  };

  config = {
    gimbal.keyboard = lib.mkIf (chosen != null) {
      layout = lib.mkOverride 90 chosen.layout;
      variant = lib.mkOverride 90 (chosen.variant or "");
    };

    services.xserver.xkb = {
      layout = cfg.layout;
      variant = cfg.variant;
    };

    console.useXkbConfig = true;
    console.earlySetup = true;
  };
}
