#!/usr/bin/env bash
# Installs (or, with --remove, removes) the weekly Gimbal OS update's systemd user
# timer for whoever runs it. No root. Kyle's desktop only (checks/os-weekly/run.sh).
set -euo pipefail
here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
units=${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user
if [ "${1:-}" = --remove ]; then
  systemctl --user disable --now gimbal-os-weekly.timer 2>/dev/null || true
  rm -f "$units/gimbal-os-weekly.service" "$units/gimbal-os-weekly.timer"
  systemctl --user daemon-reload
  echo "removed"
  exit 0
fi
mkdir -p "$units"
sed "s|@RUN@|$here/run.sh|" "$here/gimbal-os-weekly.service" > "$units/gimbal-os-weekly.service"
cp "$here/gimbal-os-weekly.timer" "$units/gimbal-os-weekly.timer"
systemd-analyze --user verify "$units/gimbal-os-weekly.service" "$units/gimbal-os-weekly.timer"
systemctl --user daemon-reload
systemctl --user enable --now gimbal-os-weekly.timer
systemctl --user list-timers gimbal-os-weekly.timer --no-pager
