# Options a vendor's .deb program needs on Gimbal OS, by package name: added
# to every start by the wrapper lib/deb-app.nix makes (patch mode), before
# the person's own, so theirs wins.
{
  # Vibe (Mistral) saves its sign-in only when Electron says there's a real
  # keyring. Electron goes by the desktop's name, doesn't know "mango", and
  # says "basic_text" (its unprotected fallback), so Vibe kept the sign-in in
  # memory and asked for it at every start (Kyle, Dec 23, 2026; its log said
  # "the keychain is unavailable"). Gimbal OS has a keyring, unlocked at
  # login (laptop.nix), and this names it. Tested with Vibe 1.13.0's own
  # Electron 45.6.1: the backend becomes gnome_libsecret, and what it saved
  # reads back after a restart (gimbal-manager docs/notes/M54-...).
  #
  # Per app, not for every Electron app: with this option and a keyring it
  # can't reach (a room that's on), an app has nowhere to save at all, where
  # others now use the fallback.
  vibe = [ "--password-store=gnome-libsecret" ];
}
