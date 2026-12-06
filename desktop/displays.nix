# Displays (gimbal-manager-prompts/M2-displays.md): Gimbal Manager's
# Settings → Displays page writes ~/.config/mango/monitors.conf (sourced by
# desktop/mango/config.conf) and, for mirroring, ~/.config/gimbal/mirror.json.
# Mango has no mirroring of its own, so this user service shows the source
# screen's picture full screen on the target with wl-mirror, at login and
# whenever Gimbal Manager restarts it (DS6).
{ config, pkgs, ... }:
let
  mango = config.programs.mango.package;
  mirror = pkgs.writeShellApplication {
    name = "gimbal-mirror";
    runtimeInputs = [ pkgs.jq pkgs.wl-mirror pkgs.coreutils mango ];
    text = ''
      f="''${XDG_CONFIG_HOME:-$HOME/.config}/gimbal/mirror.json"
      [ -f "$f" ] || exit 0
      src=$(jq -r '.source // empty' "$f")
      dst=$(jq -r '.target // empty' "$f")
      [ -n "$src" ] && [ -n "$dst" ] || exit 0
      # mmsg finds Mango by MANGO_INSTANCE_SIGNATURE; a user service may not
      # have it, so take the session's socket.
      if [ -z "''${MANGO_INSTANCE_SIGNATURE:-}" ]; then
        for sock in "''${XDG_RUNTIME_DIR}"/mango-*.sock; do
          [ -S "$sock" ] && MANGO_INSTANCE_SIGNATURE=$sock
        done
        export MANGO_INSTANCE_SIGNATURE
      fi
      title="gimbal-mirror-$$"
      # fit keeps the picture's shape (black bars rather than cropping).
      wl-mirror --scaling fit --fullscreen-output "$dst" --fullscreen --title "$title" "$src" &
      pid=$!
      # Stopped (mirroring turned off): end wl-mirror and exit cleanly, so
      # the service doesn't read as failed.
      trap 'kill "$pid" 2>/dev/null || true; exit 0' TERM INT
      # Mango opens a full-screen window on the focused screen whatever
      # screen it asks for, so move it to the target and give the focus
      # back to the source (as the Mango Displays plugin did).
      for _ in $(seq 1 50); do
        id=$(mmsg get all-clients 2>/dev/null \
          | jq -r --arg t "$title" '.clients[]? | select(.title == $t) | .id' | head -1 || true)
        if [ -n "$id" ]; then
          mmsg dispatch "tagmon,$dst" "client,$id" >/dev/null 2>&1 || true
          mmsg dispatch "focusmon,$src" >/dev/null 2>&1 || true
          break
        fi
        sleep 0.1
      done
      wait "$pid"
    '';
  };
in
{
  systemd.user.services.gimbal-mirror = {
    description = "Show one screen's picture on another (Gimbal Manager, Displays)";
    partOf = [ "graphical-session.target" ];
    after = [ "graphical-session.target" ];
    wantedBy = [ "graphical-session.target" ];
    serviceConfig = {
      ExecStart = "${mirror}/bin/gimbal-mirror";
      Restart = "on-failure";
      RestartSec = 3;
    };
  };
}
