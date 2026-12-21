# Rooms (gimbal-manager-prompts/M51-rooms.md, Part A): an app the person
# downloaded starts through `gimbal-room run <id> --`, which hides their
# passwords and keys from it, or records what it opens. Which of the two is
# the person's choice (/var/lib/gimbal/rooms.json), so changing it needs no
# rebuild; the package only makes sure the app starts through it.
#
# `wrap { id, bridge }`: shell for a package's install or fixup phase, run
# once everything else has made $out/bin. Each program there moves to
# $out/libexec/gimbal-room/<name>; $out/bin/<name> starts it in the room, or
# plainly where gimbal-room isn't on the system (an older Gimbal Manager).
# The names in $out/bin stay, so menu entries and PATH don't change.
# `bridge`: programs lib/deb-app.nix put behind the apt bridge (M30), which
# is a part of the room now; they're left to it.
{ lib, stdenv }:
{
  wrap = { id, bridge ? [ ] }: ''
    roomWrap() {
      local program name r="$out/libexec/gimbal-room"
      [ -d "$out/bin" ] || return 0
      for program in "$out"/bin/*; do
        name=$(basename "$program")
        case " ${lib.concatStringsSep " " bridge} " in *" $name "*) continue ;; esac
        [ -f "$program" ] && [ -x "$program" ] || continue
        mkdir -p "$r"
        if [ -L "$program" ]; then
          # A relative link would point elsewhere from its new place.
          case "$(readlink "$program")" in
            /*) ln -s "$(readlink "$program")" "$r/$name" ;;
            *) ln -s "$out/bin/$(readlink "$program")" "$r/$name" ;;
          esac
          rm "$program"
        else
          mv "$program" "$r/$name"
        fi
        cat > "$program" <<WRAP
    #!${stdenv.shell}
    room=/run/current-system/sw/bin/gimbal-room
    if [ -x "\$room" ]; then
      exec "\$room" run ${lib.escapeShellArg id} -- "$r/$name" "\$@"
    fi
    exec "$r/$name" "\$@"
    WRAP
        chmod +x "$program"
      done
    }
    roomWrap
  '';
}
