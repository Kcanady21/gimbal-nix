#!/usr/bin/env bash
# Cycle the layout on the focused monitor's current tag and show which one is now active.
# The notification ID is kept so each change replaces the previous layout notification.
mmsg dispatch switch_layout
sleep 0.1
python3 - <<'PY'
import json, os, subprocess
def get(*a): return json.loads(subprocess.check_output(["mmsg", "get", *a]))
layouts = [l["name"] for l in get("layouts")["layouts"]]
mons = get("all-monitors")["monitors"]
mon = next((m for m in mons if m.get("active")), mons[0])
name = layouts[mon["layout_index"]].replace("_", " ")

idfile = os.path.join(os.environ.get("XDG_RUNTIME_DIR", "/tmp"), "mango-layout-notify-id")
cmd = ["notify-send", "-a", "mango", "-u", "low", "-p"]
try:
    nid = open(idfile).read().strip()
    if nid.isdigit():
        cmd += ["-r", nid]
except OSError:
    pass
out = subprocess.run(cmd + ["Layout", name], capture_output=True, text=True).stdout.strip()
if out.isdigit():
    open(idfile, "w").write(out)
PY
