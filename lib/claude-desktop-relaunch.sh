#!@shell@
# Gimbal OS (lib/deb-extra-fixup.nix): Claude Desktop's helper, wrapped.
#
# Claude restarts itself (its Restart button, the update banner's restart, a
# setting that needs one) through this helper:
#   disclaimer --after-exit=PID -- <its own program> ARGS
# and its own program is the exact copy in the Nix store it is running from.
# After an update that copy is the old version, so Claude came back old and
# showed "update available" again (Dec 10, 2026). A restart is pointed at
# `claude-desktop` on PATH instead, the installed version, as the desktop
# entry is. Every other use of the helper (Claude Code, MCP servers,
# workers) is passed through as it was.
self=@self@
after_exit=no
args=("$@")
for ((i = 0; i < ${#args[@]}; i++)); do
  case ${args[i]} in
    --after-exit=*) after_exit=yes ;;
    --)
      if [ "$after_exit" = yes ] && [ "${args[i + 1]-}" = "$self" ]; then
        launcher=$(command -v claude-desktop 2>/dev/null) || launcher=
        case $launcher in
          @out@/*) ;;
          /*) args[i + 1]=$launcher ;;
        esac
      fi
      break
      ;;
  esac
done
exec -a "$0" @real@ "${args[@]}"
