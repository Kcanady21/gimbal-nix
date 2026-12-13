# SPDX-License-Identifier: GPL-3.0-or-later
# gimbal-maya's bridge to Project Maya's own model code (gimbal-manager AI2):
# run from Maya's clone, in Gimbal's Maya environment, it imports the clone's
# serve/models.py (whatever Maya release is installed) and answers in JSON:
#
#   models VERSION RUNNING CONFIG   every installed model's config
#   delete-plan NAME                Maya's own delete_plan() for it
#   delete NAME                     Maya's own delete(..., files=True)
#   select NAME                     NAME starts next, as Maya's own switch
#                                   chooses it (gimbal-maya start NAME)
#
# Nothing of Maya's logic is copied here: what goes and what stays (files
# another model or a drafter uses) is Maya's delete_plan(). Maya need not be
# running (running it would load a model).
import json
import os
import sys
from pathlib import Path

root = Path.cwd()
sys.path.insert(0, str(root))


def fail(message, code=1):
    print(f"gimbal-maya: {message}", file=sys.stderr)
    sys.exit(code)


try:
    from serve import models as M
except Exception as e:  # noqa: BLE001 - say why, plainly
    fail(f"Maya's model code couldn't be read ({type(e).__name__}: {e})", 3)

try:
    from serve import model_api as A

    public_name = A.public_name
except Exception:  # noqa: BLE001 - older Maya: the same rule as its API
    def public_name(p):
        return Path(p).name.removesuffix(".json")


def find(name):
    """The config a name means: Maya's API name, with or without ":latest" or the leading "maya-"."""
    n = str(name or "").strip().removesuffix(":latest").removesuffix(".json")
    if not n or "/" in n or n.startswith("."):
        return None
    for p in M.config_paths(root):
        stem = p.name.removesuffix(".json")
        if n in (stem, stem.removeprefix("maya-")):
            return p
    return None


def total(folder):
    """Every file under the model's folder, each once (hard links)."""
    seen, size = set(), 0
    for dirpath, _dirs, files in os.walk(folder):
        for f in files:
            try:
                st = os.lstat(os.path.join(dirpath, f))
            except OSError:
                continue
            if (st.st_dev, st.st_ino) in seen or not os.path.isfile(os.path.join(dirpath, f)):
                continue
            seen.add((st.st_dev, st.st_ino))
            size += st.st_size
    return size


def models(version, running, running_config):
    run = find(running_config) if running_config else None
    out = []
    for p in M.config_paths(root):
        d = M.describe(p, str(run) if run else None)
        cfg = M.read(p)
        pack = M.pack_of(cfg)
        runs = getattr(M, "runs_from", None)
        files = [str(f) for f in runs(cfg)] if runs else []
        # (and every file its command line names, such as an --ablate
        #  direction kept beside the models: read only, so Gimbal lists them
        #  with this model, never as models of their own)
        for a in cfg.get("args") or []:
            if isinstance(a, str) and a.startswith("/") and os.path.exists(a) and a not in files:
                files.append(a)
        folder = d.get("folder")
        out.append({
            "name": public_name(p),
            "model": d.get("model") or "",
            "quant": d.get("quant") or "",
            "folder": folder,
            "pack": str(pack) if pack else None,
            "context": (d.get("settings") or {}).get("context"),
            "trained_context": (d.get("context_range") or {}).get("trained"),
            "bytes": total(folder) if folder and os.path.isdir(folder) else d.get("size"),
            "files": files,
            "running": bool(d.get("running")),
            "ok": bool(d.get("ok")),
            "missing": d.get("missing"),
        })
    print(json.dumps({"version": version or None, "running": running == "true", "models": out}))


def main():
    if len(sys.argv) < 2:
        fail("usage: models.py models|delete-plan|delete|select …", 2)
    cmd = sys.argv[1]
    if cmd == "models":
        models(*(sys.argv[2:5] + [""] * (3 - len(sys.argv[2:5]))))
        return
    if len(sys.argv) < 3:
        fail(f"{cmd}: which model?", 2)
    p = find(sys.argv[2])
    if p is None:
        fail(f"no installed model is called {sys.argv[2]}", 4)
    if cmd == "delete-plan":
        print(json.dumps(M.delete_plan(root, p)))
    elif cmd == "select":
        # What Maya's own switch does (serve/server.py switch_model), with
        # Maya not running: a config it can't start is refused with Maya's
        # reason (models.missing), its model's own defaults are written in
        # (models.own_defaults), and it becomes the most recent config,
        # which is the one maya.py starts without --config.
        cfg = M.read(p)
        missing = getattr(M, "missing", None)
        why = missing(cfg) if missing else None
        if why:
            fail(f"{public_name(p)} can't start: {why}. Run gimbal-maya setup again to repair it.")
        own_defaults = getattr(M, "own_defaults", None)
        if own_defaults:
            own_defaults(p)
        os.utime(p)
        print(json.dumps({"selected": public_name(p)}))
    elif cmd == "delete":
        try:
            print(json.dumps(M.delete(root, p, files=True)))
        except (ValueError, OSError) as e:
            fail(str(e))
    else:
        fail(f"unknown command {cmd}", 2)


main()
