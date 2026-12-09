# People for Gimbal Manager's Settings → Users (M11). gimbald writes
# users.json beside configuration.nix, and mkInstalledSystem passes its path
# as `usersFile`:
# - your name (the installer's `description`; NixOS puts the declared name
#   back at every switch, so it lives here, mkOverride 90 over the
#   installer's line);
# - other people: normal users, administrators in wheel, each with the
#   Gimbal desktop (home-manager);
# - automatic login (greetd's initial_session).
# Passwords are never here: gimbald sets them with chpasswd (mutableUsers).
# A person taken out is removed from /etc/passwd by NixOS; their home stays
# unless Gimbal Manager was asked to delete it.
#
# `passwd` gets the keyring module, so changing your password changes the
# login keyring's too (it kept the old one: laptop step 0, build VM).
{ config, lib, usersFile ? null, ... }:
let
  chosen =
    if usersFile != null && builtins.pathExists usersFile
    then builtins.fromJSON (builtins.readFile usersFile)
    else null;
  people = if chosen == null then [ ] else chosen.people or [ ];
  me = config.gimbal.user;
  name = if chosen == null then null else chosen.name or null;
  autologin = if chosen == null then null else chosen.autologin or null;
in
{
  config = lib.mkMerge [
    {
      # pam_unix is "sufficient" in NixOS's passwd stack, which ends the
      # stack before the keyring module (found in the build VM: the keyring
      # kept the old password). "required" lets the keyring module run after
      # it with the old and new passwords, as Debian's common-password does.
      security.pam.services.passwd = {
        enableGnomeKeyring = true;
        rules.password.unix.control = lib.mkForce "required";
      };
    }
    (lib.mkIf (name != null) {
      users.users.${me}.description = lib.mkOverride 90 name;
    })
    {
      users.users = builtins.listToAttrs (map (p: {
        name = p.username;
        value = {
          isNormalUser = true;
          description = p.name;
          extraGroups = [ "networkmanager" "video" "render" "i2c" ] ++ lib.optional (p.admin or false) "wheel";
        };
      }) people);
      # Their own Gimbal desktop: Mango's and Noctalia's settings are
      # home-manager modules for every home-manager user (sharedModules in
      # desktop/). Without this a second person got Mango with no config and
      # no shell (build VM).
      home-manager.users = builtins.listToAttrs (map (p: {
        name = p.username;
        value.home.stateVersion = "26.11";
      }) people);
    }
    (lib.mkIf (autologin != null) {
      services.greetd.settings.initial_session = {
        user = autologin;
        command = "${config.gimbal.session.package}/bin/gimbal-session start";
      };
    })
  ];
}
