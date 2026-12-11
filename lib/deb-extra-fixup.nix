# Changes a vendor's .deb needs after lib/deb-app.nix has patched and
# wrapped it, by package name: a shell snippet run at the end of patch
# mode's postFixup, with $out set. packages/claude-desktop.nix uses
# Claude's too.
{ stdenv }:
{
  # Claude restarts itself through its own helper, resources/disclaimer,
  # naming the exact store copy it runs from: after an update it reopened
  # as the old version (Dec 10, 2026). The helper is wrapped so a restart
  # starts `claude-desktop` on PATH (lib/claude-desktop-relaunch.sh).
  claude-desktop = ''
    d="$out/lib/claude-desktop/resources"
    if [ -f "$d/disclaimer" ] && [ -x "$out/lib/claude-desktop/claude-desktop" ]; then
      echo "deb-app: claude-desktop restarts by name (resources/disclaimer wrapped)"
      mv "$d/disclaimer" "$d/.disclaimer-wrapped"
      substitute ${./claude-desktop-relaunch.sh} "$d/disclaimer" \
        --subst-var-by shell "${stdenv.shell}" \
        --subst-var-by self "$out/lib/claude-desktop/claude-desktop" \
        --subst-var-by real "$d/.disclaimer-wrapped" \
        --subst-var out
      chmod +x "$d/disclaimer"
    fi
  '';
}
