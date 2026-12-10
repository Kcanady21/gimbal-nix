#!/usr/bin/env bash
# Installs (or, with --remove, removes) the weekly R check's systemd user
# timer for whoever runs it. No root. Kyle's desktop only (HANDOFF-16).
set -euo pipefail
here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
units=${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user
if [ "${1:-}" = --remove ]; then
  systemctl --user disable --now gimbal-r-weekly.timer 2>/dev/null || true
  rm -f "$units/gimbal-r-weekly.service" "$units/gimbal-r-weekly.timer"
  systemctl --user daemon-reload
  echo "removed"
  exit 0
fi
mkdir -p "$units"
sed "s|@RUN@|$here/run.sh|" "$here/gimbal-r-weekly.service" > "$units/gimbal-r-weekly.service"
cp "$here/gimbal-r-weekly.timer" "$units/gimbal-r-weekly.timer"
systemd-analyze --user verify "$units/gimbal-r-weekly.service" "$units/gimbal-r-weekly.timer"
systemctl --user daemon-reload
systemctl --user enable --now gimbal-r-weekly.timer
systemctl --user list-timers gimbal-r-weekly.timer --no-pager
