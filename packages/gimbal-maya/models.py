# SPDX-License-Identifier: GPL-3.0-or-later
# gimbal-maya's bridge to Project Maya's own model code (gimbal-manager AI2):
# run from Maya's clone, in Gimbal's Maya environment, it imports the clone's
# serve/models.py (whatever Maya release is installed) and answers in JSON:
#
#   models VERSION RUNNING CONFIG   every installed model's config
#   delete-plan NAME                Maya's own delete_plan() for it, plus
#                                   what its delete() leaves (extras())
#   delete NAME                     Maya's own delete(..., files=True),
#                                   then those extras
#   leftovers                       Maya's own leftovers(): downloads no
#                                   model here runs from
#   delete-leftover PATH            Maya's own delete_leftover() for one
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


def within(parent, p):
    try:
        Path(p).resolve().relative_to(Path(parent).resolve())
        return True
    except (ValueError, OSError):
        return False


def extras(p, items):
    """What Maya's own delete() leaves of the model at config `p` (Gimbal's
    addition, gimbal-manager AI8e F5): the config's log in the clone, and
    its refusal-direction file (Maya's own ablate_file()) when no other
    installed config uses that file. Never anything inside `items`, the
    plan's own."""
    out = []
    log = root / (p.name.removesuffix(".json") + ".log")
    if log.is_file() and not any(within(i["path"], log) for i in items):
        out.append({"path": str(log), "what": "log", "bytes": log.stat().st_size, "linked": 0})
    ablate_file = getattr(M, "ablate_file", None)
    if ablate_file is None:
        return out
    try:
        d = ablate_file(M.read(p))
    except Exception:  # noqa: BLE001 - a config Maya can't read keeps it
        d = None
    if d is None or not Path(d).is_file():
        return out
    d = Path(d).resolve()
    for q in M.config_paths(root):
        if q.resolve() == p.resolve():
            continue
        try:
            o = ablate_file(M.read(q))
        except Exception:  # noqa: BLE001 - unreadable: treat as using it
            return out
        if o is not None and Path(o).resolve() == d:
            return out
    if not any(within(i["path"], d) for i in items):
        out.append({"path": str(d), "what": "refusal-direction", "bytes": d.stat().st_size, "linked": 0})
    return out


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
    if cmd == "leftovers":
        f = getattr(M, "leftovers", None)
        if f is None:
            fail("unknown command leftovers: this Maya release has no list of unused files", 2)
        print(json.dumps(f(root)))
        return
    if cmd == "delete-leftover":
        f = getattr(M, "delete_leftover", None)
        if f is None:
            fail("unknown command delete-leftover: this Maya release can't delete unused files", 2)
        if len(sys.argv) < 3:
            fail("delete-leftover: which file or folder?", 2)
        try:
            print(json.dumps(f(root, sys.argv[2])))
        except (ValueError, OSError) as e:
            fail(str(e))
        return
    if len(sys.argv) < 3:
        fail(f"{cmd}: which model?", 2)
    p = find(sys.argv[2])
    if p is None:
        fail(f"no installed model is called {sys.argv[2]}", 4)
    if cmd == "delete-plan":
        plan = M.delete_plan(root, p)
        if plan.get("ok"):
            more = extras(p, plan.get("items") or [])
            plan["items"] = (plan.get("items") or []) + more
            plan["bytes"] = (plan.get("bytes") or 0) + sum(i["bytes"] for i in more)
        print(json.dumps(plan))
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
        # What Maya's delete() leaves, read before the config goes.
        plan = M.delete_plan(root, p)
        more = extras(p, plan.get("items") or []) if plan.get("ok") else []
        try:
            out = M.delete(root, p, files=True)
        except (ValueError, OSError) as e:
            fail(str(e))
        gone = []
        for it in more:
            try:
                Path(it["path"]).unlink()
                out["freed"] = (out.get("freed") or 0) + it["bytes"]
                gone.append(it["path"])
            except FileNotFoundError:
                pass
            except OSError as e:
                print(f"gimbal-maya: {it['path']} stays ({e.strerror or e})", file=sys.stderr)
        out["extras"] = gone
        print(json.dumps(out))
    else:
        fail(f"unknown command {cmd}", 2)


main()
