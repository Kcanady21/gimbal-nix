# Gimbal Manager's Settings → Time & language (M12). gimbald writes
# computer.json beside configuration.nix, and mkInstalledSystem passes its
# path as `computerFile`. Its values win over the installer's lines and
# Gimbal's defaults (mkOverride 90), as power.json's do:
# - "automatic-time-zone": automatic-timezoned on or off (laptops default
#   to on, laptop.nix L6). The zone itself isn't here: timedated keeps it
#   (timezone.nix);
# - "language": LANG (i18n.defaultLocale);
# - "formats": the LC_ settings for dates, numbers, money, paper and units
#   (i18n.extraLocaleSettings). NixOS builds just these locales (and
#   en_US/C), so a change rebuilds glibc's locales (about 30 s in the build
#   VM) and restarts most system services; apps see it at the next login;
# - "name": networking.hostName.
{ config, lib, computerFile ? null, ... }:
let
  chosen =
    if computerFile != null && builtins.pathExists computerFile
    then builtins.fromJSON (builtins.readFile computerFile)
    else null;
  get = key: if chosen == null then null else chosen.${key} or null;
  automatic = get "automatic-time-zone";
  language = get "language";
  formats = get "formats";
  name = get "name";
  formatKeys = [
    "LC_TIME" "LC_NUMERIC" "LC_MONETARY" "LC_PAPER" "LC_MEASUREMENT"
    "LC_ADDRESS" "LC_TELEPHONE" "LC_NAME"
  ];
in
{
  config = lib.mkMerge [
    (lib.mkIf (automatic != null) {
      services.automatic-timezoned.enable = lib.mkOverride 90 automatic;
    })
    (lib.mkIf (language != null) {
      i18n.defaultLocale = lib.mkOverride 90 language;
    })
    (lib.mkIf (formats != null) {
      i18n.extraLocaleSettings = lib.genAttrs formatKeys (_: lib.mkOverride 90 formats);
    })
    (lib.mkIf (name != null) {
      networking.hostName = lib.mkOverride 90 name;
    })
    {
      # A switch writes /etc/hostname and restarts Avahi, but the kernel's
      # name stays the old one until hostnamed restarts or the computer
      # does (build VM, M12 step 0). Set it here.
      system.activationScripts.gimbal-hostname = {
        deps = [ "etc" ];
        text = ''
          if [ "$(cat /proc/sys/kernel/hostname)" != ${lib.escapeShellArg config.networking.hostName} ]; then
            printf '%s' ${lib.escapeShellArg config.networking.hostName} > /proc/sys/kernel/hostname
          fi
        '';
      };
    }
  ];
}
