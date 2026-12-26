# HANDOFF-17: the Project Maya recipe. Run with
#   nix build .#checks.x86_64-linux.maya-recipe
#
# 1. A system with the recipe on (checks/maya-recipe/) installs gimbal-maya,
#    has the user service for the recipe's user only, and gives that user
#    (and no one else) a 100 GiB locked-memory limit through PAM, in the
#    user manager's PAM stack too. The reference machine without the recipe
#    has none of it.
# 2. The ROCm root Maya builds against has what maya.py looks for: clang++
#    in llvm/bin (not bin/), hipcc, hipBLAS, rocWMMA's headers and the
#    device libraries; the environment's wrapper exists.
# 3. gimbal-maya itself, with a scratch HOME, a stand-in for the environment
#    (GIMBAL_MAYA_ENV records the command) and no network: the models folder
#    rules, setup's settings and Maya's command line, and a move that
#    rewrites the configs' paths (and only whole paths).
# 4. Following Maya's latest release (HANDOFF-20), against a fake upstream:
#    a git repo with tagged releases (file://) and a releases/latest answer
#    (file://). Setup clones the latest, shallow; status says installed vs
#    latest; update fast-forwards a stopped Maya and never goes backwards or
#    over changes made by hand; a running Maya is asked to update itself,
#    checked against a fake Maya server that records the requests (Maya's
#    own POST /api/update; --if-idle only when /status says it's idle).
#    Maya 1.2.35+ takes only the offer its last check made, handed back
#    whole; the fake does the same (a new token per check), and an offer
#    Maya can't make shows Maya's own reason.
# 5. Local AI (gimbal-manager AI2): `models`, `delete-plan` and `delete`
#    run the clone's own serve/models.py (a fake one here, which records
#    what it's asked) through gimbal-maya's bridge, in the environment; a
#    running Maya is stopped for a delete only once it's idle, and only when
#    the model to delete is the one it runs. AI8e: the plan and the delete
#    also take the model's log and its refusal-direction file (kept while
#    another model uses it); `leftovers` and `delete-leftover` use Maya's
#    own leftovers() and delete_leftover().
# 6. Local AI's director (gimbal-manager AI4): `start NAME` makes NAME the
#    next start through the bridge's select (Maya's own own_defaults() and
#    the newest config), refuses an unknown model or a Maya running another
#    one; `stop --when-idle` stops only once Maya is idle, else exits 4.
# 7. HANDOFF-25: `setup --model NAME [--qwen4moe-quant Q] --yes` hands
#    Maya --yes --download-model --plain, opens no terminal (a plain setup
#    still does), prints Maya's lines one by one (a self-rewriting \r line
#    becomes lines), ends 0 set up / 3 no model / 1 stopped with Maya's
#    reason, refuses odd names, runs one setup at a time (exit 5), and
#    `status --json` says `features: ["setup-yes"]` in every answer.
{ pkgs, installed, plain }:
let
  inherit (pkgs) lib;
  cfg = installed.config;
  offCfg = plain.config;
  gimbalMaya = pkgs.callPackage ../packages/gimbal-maya { };
  outs = cfg: map (p: p.outPath or "") cfg.environment.systemPackages;
  isMaya = p: lib.hasPrefix "gimbal-maya" (p.name or "");
  memlockFor = cfg: lib.filter (l: l.item == "memlock" && l.domain == "gimbal") cfg.security.pam.loginLimits;
  systemdUserPam = cfg.security.pam.services.systemd-user.text or "";
  facts = {
    "the recipe installs gimbal-maya" = lib.any isMaya cfg.environment.systemPackages;
    "the user service runs gimbal-maya serve" =
      lib.hasSuffix "/bin/gimbal-maya serve" (cfg.systemd.user.services.gimbal-maya.serviceConfig.ExecStart or "");
    "the user service is only for the recipe's users" =
      (cfg.systemd.user.services.gimbal-maya.unitConfig.ConditionUser or [ ]) == [ "|gimbal" ];
    "the user service doesn't start at login" =
      (cfg.systemd.user.services.gimbal-maya.wantedBy or [ ]) == [ ];
    "memlock is 100 GiB for the recipe's user" =
      map (l: "${l.type} ${toString l.value}") (memlockFor cfg) == [ "- 104857600" ];
    "no one else gets Maya's memlock" =
      !(lib.any (l: l.item == "memlock" && toString l.value == "104857600" && l.domain != "gimbal")
        cfg.security.pam.loginLimits);
    "the user manager's PAM stack applies the limits" =
      lib.hasInfix "pam_limits.so" systemdUserPam;
    "without the recipe nothing of Maya is installed" =
      !(lib.any isMaya offCfg.environment.systemPackages)
      && !(offCfg.systemd.user.services ? gimbal-maya)
      && memlockFor offCfg == [ ];
  };
  failed = lib.attrNames (lib.filterAttrs (_: ok: !ok) facts);
  rocm = gimbalMaya.rocm;
in
assert lib.assertMsg (failed == [ ]) "Maya recipe: ${lib.concatStringsSep "; " failed}";
pkgs.runCommand "maya-recipe-check" { nativeBuildInputs = [ pkgs.jq pkgs.git pkgs.python3 ]; } ''
  set -euo pipefail

  echo "== the ROCm root (maya.py hip_clang and its HIP checks)"
  test -x ${rocm}/llvm/bin/clang++
  test -x ${rocm}/bin/hipcc
  ls ${rocm}/lib/libhipblas.so* > /dev/null
  test -f ${rocm}/include/rocwmma/rocwmma.hpp
  test -d ${rocm}/include/rocwmma/internal
  ls ${rocm}/amdgcn/bitcode/*.bc > /dev/null
  test -x ${gimbalMaya.env}/bin/gimbal-maya-env
  "${rocm}/bin/hipcc" --version | grep -q "HIP version: 7\."

  echo "== gimbal-maya, offline"
  export HOME=$TMPDIR/home
  export XDG_CONFIG_HOME=$HOME/.config XDG_DATA_HOME=$HOME/.local/share XDG_STATE_HOME=$HOME/.local/state
  mkdir -p $HOME
  GM=${gimbalMaya}/bin/gimbal-maya
  # (`! cmd` and `a && b` don't stop the script under set -e: this does.)
  fails() { if "$@"; then echo "expected to fail: $*"; exit 1; fi; }
  # The environment's stand-in: records what Maya would run.
  cat > $TMPDIR/fake-env <<'SH'
  #!/bin/sh
  [ "$1" = "-c" ] && printf '%s\n' "$2" >> "$HOME/env-calls"
  SH
  chmod +x $TMPDIR/fake-env
  export GIMBAL_MAYA_ENV=$TMPDIR/fake-env
  export GIMBAL_MAYA_MIN_FREE_GB=0

  fails $GM where
  grep -q "gimbal-maya setup --models DIR" <<< "$($GM --help)"
  test -f ${gimbalMaya}/share/applications/maya.desktop
  grep -qx "Exec=gimbal-maya open" ${gimbalMaya}/share/applications/maya.desktop
  $GM check --models "$HOME/Maya-models"

  echo "-- a folder that can't be written to is refused"
  mkdir -p $TMPDIR/locked && chmod 555 $TMPDIR/locked
  msg=$($GM setup --here --models $TMPDIR/locked/models 2>&1) && exit 1
  echo "$msg" | grep -q "You can't write to $TMPDIR/locked"
  msg=$($GM check --models $TMPDIR/locked/models 2>&1) && exit 1
  [ "$msg" = "gimbal-maya: You can't write to $TMPDIR/locked." ]
  [ ! -e $XDG_CONFIG_HOME/gimbal-maya/settings.json ]

  echo "-- a drive with too little free space is refused"
  msg=$(GIMBAL_MAYA_MIN_FREE_GB=999999999 $GM setup --here --models '~/Maya-models' 2>&1) && exit 1
  echo "$msg" | grep -q "Maya's models need at least 999999999 GB"

  echo "== a fake upstream: Maya's releases as git tags, and GitHub's releases/latest as a file"
  export GIT_AUTHOR_NAME=maya GIT_AUTHOR_EMAIL=maya@example.invalid
  export GIT_COMMITTER_NAME=maya GIT_COMMITTER_EMAIL=maya@example.invalid
  up=$TMPDIR/upstream
  git init -q -b main $up
  release() {
    echo "$1" > $up/VERSION
    printf 'print("maya %s")\n' "$1" > $up/maya.py
    git -C $up add -A
    git -C $up commit -qm "Release v$1"
    if [ "''${2:-}" = annotated ]; then git -C $up tag -a -m "v$1" "v$1"; else git -C $up tag "v$1"; fi
  }
  release 1.2.11
  release 1.2.12 annotated
  release 1.2.13 annotated
  rel=$TMPDIR/releases-latest.json
  latest() {
    jq -n --arg t "$1" '{tag_name: $t, prerelease: false,
      body: "# Project Maya \($t)\n\n**Faster starts** for `everyone`.\n\nMore notes."}' > $rel
  }
  latest v1.2.12
  export GIMBAL_MAYA_REPO=file://$up GIMBAL_MAYA_RELEASES_URL=file://$rel
  # Nothing answers here: Maya counts as stopped unless a check says so.
  export GIMBAL_MAYA_URL=http://127.0.0.1:9
  clone=$XDG_DATA_HOME/gimbal-maya/project-maya
  conf=$XDG_CONFIG_HOME/gimbal-maya/settings.json
  maya_log=$XDG_STATE_HOME/gimbal-maya/log
  [ "$($GM latest)" = v1.2.12 ]

  echo "-- latest failing: setup stops with the reason, never a fixed tag"
  msg=$(GIMBAL_MAYA_RELEASES_URL=file://$TMPDIR/missing.json $GM setup --here --models '~/Maya-models' 2>&1 < /dev/null) && exit 1
  echo "$msg"
  echo "$msg" | grep -qF "Maya's latest release couldn't be found: GitHub couldn't be reached"
  [ ! -e $clone ]
  [ ! -e $clone.partial ]
  echo '{"tag_name": "nightly"}' > $TMPDIR/nightly.json
  msg=$(GIMBAL_MAYA_RELEASES_URL=file://$TMPDIR/nightly.json $GM setup --here --models '~/Maya-models' 2>&1 < /dev/null) && exit 1
  echo "$msg" | grep -qF "the latest release's tag isn't a version (nightly)"
  [ ! -e $clone ]
  msg=$(GIMBAL_MAYA_RELEASES_URL=file://$TMPDIR/nightly.json $GM latest 2>&1) && exit 1
  echo "$msg" | grep -qF "isn't a version (nightly)"
  fails $GM update 2>/dev/null
  [ "$($GM update 2>&1 || :)" = "gimbal-maya: Maya isn't set up yet: run gimbal-maya setup." ]

  echo "-- setup: the latest release (shallow), the folder, the settings and Maya's own setup"
  $GM setup --here --models '~/Maya-models' < /dev/null
  [ "$(git -C $clone describe --tags --exact-match)" = v1.2.12 ]
  [ -f $clone/.git/shallow ]
  [ "$(git -C $clone rev-list --count HEAD)" = 1 ]
  [ -d $HOME/Maya-models ]
  [ "$($GM where)" = "$HOME/Maya-models" ]
  [ "$(jq -r .version $conf)" = v1.2.12 ]
  grep -qP "\tcloned v1.2.12$" $maya_log
  grep -qxF "cd $XDG_DATA_HOME/gimbal-maya/project-maya && exec ./maya.sh --backend hip --setup --no-start --models-dir $HOME/Maya-models" $HOME/env-calls
  echo "-- a folder with a space"
  $GM setup --here --models "$HOME/AI models" < /dev/null
  grep -qF -- "--models-dir $HOME/AI\\ models" $HOME/env-calls
  $GM setup --here --models '~/Maya-models' < /dev/null

  echo "-- move: files, configs and only whole paths"
  clone=$XDG_DATA_HOME/gimbal-maya/project-maya
  old=$HOME/Maya-models
  mkdir -p $old/Hy4-Flash-Maya-XS/pack
  echo weights > $old/Hy4-Flash-Maya-XS/a.gguf
  echo pack > $old/Hy4-Flash-Maya-XS/pack/index
  cat > $clone/maya-hy4-flash-maya-xs.json <<EOF
  {"exe": "$clone/build-hip/maya-hy4", "args": ["--pack", "$old/Hy4-Flash-Maya-XS/pack", "--port", "8080"],
   "tokenizer": "$old-other/tok.json", "installer": {"models_dir": "$old", "gguf": "$old/Hy4-Flash-Maya-XS/a.gguf"}}
  EOF
  printf '#!/bin/sh\nexec x --config "%s" --models %s/Hy4 --keep %s-other\n' "$clone/maya-hy4-flash-maya-xs.json" "$old" "$old" \
    > $clone/run-maya-hy4-flash-maya-xs.sh
  new=$HOME/Big/Maya
  $GM move --models '~/Big/Maya'
  [ "$($GM where)" = "$new" ]
  [ "$(cat $new/Hy4-Flash-Maya-XS/a.gguf)" = weights ]
  [ "$(cat $new/Hy4-Flash-Maya-XS/pack/index)" = pack ]
  [ ! -e $old ]
  c=$clone/maya-hy4-flash-maya-xs.json
  [ "$(jq -r .installer.models_dir $c)" = "$new" ]
  [ "$(jq -r .installer.gguf $c)" = "$new/Hy4-Flash-Maya-XS/a.gguf" ]
  [ "$(jq -r '.args[1]' $c)" = "$new/Hy4-Flash-Maya-XS/pack" ]
  [ "$(jq -r .tokenizer $c)" = "$old-other/tok.json" ]
  [ "$(jq -r .exe $c)" = "$clone/build-hip/maya-hy4" ]
  [ -f $c.before-move ]
  grep -qF -- "--models $new/Hy4 --keep $old-other" $clone/run-maya-hy4-flash-maya-xs.sh
  grep -qF -- "--config \"$c\"" $clone/run-maya-hy4-flash-maya-xs.sh

  echo "-- move refusals"
  mkdir -p $HOME/full && touch $HOME/full/x
  fails $GM move --models $HOME/full 2>/dev/null
  fails $GM move --models $new/inside 2>/dev/null
  [ "$($GM where)" = "$new" ]

  echo "-- status"
  st=$($GM status)
  echo "$st"
  grep -qF "Models: $new" <<< "$st"
  grep -qF "Set up: maya-hy4-flash-maya-xs" <<< "$st"
  grep -qx "Maya: v1.2.12 (the latest)" <<< "$st"
  grep -qx "Running: no" <<< "$st"
  fails grep -q "Gimbal ships" <<< "$st"

  echo "== following the latest release (HANDOFF-20)"
  echo "-- status --json: up to date, then a newer release"
  j=$($GM status --json)
  echo "$j"
  jq -e '.installed == "v1.2.12" and .latest == "v1.2.12" and .newer == false and .running == false
         and .error == null and .summary == null' <<< "$j"
  latest v1.2.13
  j=$($GM status --json)
  echo "$j"
  jq -e '.installed == "v1.2.12" and .latest == "v1.2.13" and .newer == true and .error == null
         and .summary == "Faster starts for everyone."' <<< "$j"
  grep -qx "Maya: v1.2.12 (latest v1.2.13)" <<< "$($GM status)"

  echo "-- update, Maya stopped: a fast-forward of the shallow clone"
  head12=$(git -C $clone rev-parse HEAD)
  msg=$($GM update 2>&1)
  echo "$msg"
  grep -qF "Maya is v1.2.13. Its engine is rebuilt the next time it starts" <<< "$msg"
  [ "$(git -C $clone describe --tags --exact-match)" = v1.2.13 ]
  [ "$(git -C $clone rev-parse HEAD^)" = "$head12" ]
  [ -z "$(git -C $clone status --porcelain --untracked-files=no)" ]
  [ "$(cat $clone/VERSION)" = 1.2.13 ]
  [ "$(jq -r .version $conf)" = v1.2.13 ]
  grep -qP "\tupdated v1.2.12 -> v1.2.13 \(by hand\)$" $maya_log
  [ "$($GM update 2>&1)" = "Maya is up to date (v1.2.13)." ]
  grep -qx "Maya: v1.2.13 (the latest)" <<< "$($GM status)"

  echo "-- never backwards: the latest release older than the clone"
  latest v1.2.12
  head13=$(git -C $clone rev-parse HEAD)
  $GM update
  [ "$(git -C $clone rev-parse HEAD)" = "$head13" ]
  jq -e '.newer == false and .installed == "v1.2.13"' <<< "$($GM status --json)"
  grep -qx "Maya: v1.2.13 (newer than the latest release, v1.2.12)" <<< "$($GM status)"

  echo "-- a file changed by hand: no update, nothing touched"
  release 1.2.14 annotated
  latest v1.2.14
  echo "# mine" >> $clone/maya.py
  msg=$($GM update 2>&1) && exit 1
  echo "$msg"
  grep -qF "changed by hand" <<< "$msg"
  [ "$(git -C $clone rev-parse HEAD)" = "$head13" ]
  [ "$(tail -n 1 $clone/maya.py)" = "# mine" ]
  grep -qP "\tupdate v1.2.13 -> v1.2.14 not done \(by hand\): files changed by hand$" $maya_log
  git -C $clone checkout -q -- maya.py

  echo "-- history that doesn't line up: no update, nothing touched"
  git -C $up checkout -q -b other v1.2.12
  echo other > $up/VERSION && git -C $up commit -qam other && git -C $up tag v1.2.20
  git -C $up checkout -q main
  latest v1.2.20
  msg=$($GM update 2>&1) && exit 1
  echo "$msg"
  grep -qF "Maya couldn't move straight to v1.2.20" <<< "$msg"
  grep -qF "Nothing was changed." <<< "$msg"
  [ "$(git -C $clone rev-parse HEAD)" = "$head13" ]
  [ -z "$(git -C $clone status --porcelain --untracked-files=no)" ]

  echo "-- latest failing with a clone: status says it couldn't check"
  st=$(GIMBAL_MAYA_RELEASES_URL=file://$TMPDIR/missing.json $GM status)
  grep -qF "Maya: v1.2.13 (couldn't check for a newer one: GitHub couldn't be reached" <<< "$st"
  j=$(GIMBAL_MAYA_RELEASES_URL=file://$TMPDIR/nightly.json $GM status --json)
  jq -e '.installed == "v1.2.13" and .latest == null and .newer == false
         and (.error | contains("nightly"))' <<< "$j"
  fails env GIMBAL_MAYA_RELEASES_URL=file://$TMPDIR/missing.json $GM update 2>/dev/null
  [ "$(git -C $clone rev-parse HEAD)" = "$head13" ]

  echo "-- Maya running: it's asked to update itself (a fake Maya records the requests)"
  latest v1.2.14
  fm=$TMPDIR/fake-maya
  mkdir -p $fm
  cat > $TMPDIR/fake-maya.py <<'PY'
  import json, os, sys
  from http.server import BaseHTTPRequestHandler, HTTPServer
  d = sys.argv[1]
  def read(name):
      p = os.path.join(d, name)
      return open(p).read() if os.path.exists(p) else None
  class H(BaseHTTPRequestHandler):
      checks = 0
      offer = None   # the last check's (Maya 1.2.35+), or none (older)
      def log_message(self, *a): pass
      def answer(self, code, body):
          b = (body or "{}").encode()
          self.send_response(code)
          self.send_header("Content-Type", "application/json")
          self.send_header("Content-Length", str(len(b)))
          self.end_headers()
          self.wfile.write(b)
      def record(self, body):
          with open(os.path.join(d, "requests"), "a") as f:
              f.write(json.dumps({"method": self.command, "path": self.path,
                                  "headers": {k.lower(): v for k, v in self.headers.items()},
                                  "body": body}) + "\n")
      def do_GET(self):
          self.record(None)
          path = self.path.split("?")[0]
          if path == "/status":
              s = read("status.json")
              self.answer(200, s) if s is not None else self.answer(404, None)
          elif path == "/api/ps":
              s = read("ps.json")
              self.answer(200, s) if s is not None else self.answer(404, None)
          elif path == "/api/update":
              s = read("update-after.json") if os.path.exists(os.path.join(d, "posted")) else None
              u = json.loads(s or read("update.json"))
              if u.get("offer"):
                  H.checks += 1
                  u["offer"]["token"] = "token-%d" % H.checks
                  H.offer = u["offer"]
              self.answer(200, json.dumps(u))
          else:
              self.answer(404, None)
      def do_POST(self):
          n = int(self.headers.get("Content-Length") or 0)
          body = self.rfile.read(n).decode()
          self.record(body)
          code = int(read("post-code") or 202)
          offers = json.loads(read("update.json")).get("offer")
          if self.path == "/api/update" and offers and json.loads(body) != H.offer:
              self.answer(400, json.dumps({"error": {"message":
                  "the update version changed since confirmation; check for updates again"}}))
              return
          if code == 202:
              open(os.path.join(d, "posted"), "w").close()
          self.answer(code, read("post.json"))
  s = HTTPServer(("127.0.0.1", 0), H)
  open(os.path.join(d, "port"), "w").write(str(s.server_address[1]))
  s.serve_forever()
  PY
  python3 $TMPDIR/fake-maya.py $fm &
  fake_pid=$!
  for i in $(seq 1 100); do [ -s $fm/port ] && break; sleep 0.1; done
  export GIMBAL_MAYA_URL=http://127.0.0.1:$(cat $fm/port)
  reset_fake() {
    rm -f $fm/requests $fm/posted $fm/post-code $fm/post.json $fm/update-after.json
    echo '{"busy": false, "queued": 0}' > $fm/status.json
    echo '{"current": "1.2.13", "newer": true, "latest": {"tag": "v1.2.14", "version": "1.2.14"}, "state": null, "error": null}' > $fm/update.json
    echo '{"current": "1.2.14", "newer": false, "latest": {"tag": "v1.2.14", "version": "1.2.14"}, "state": null, "error": null}' > $fm/update-after.json
    echo '{"update": {"state": "updating", "to": "1.2.14"}}' > $fm/post.json
  }
  reqs() { jq -c "select(.method == \"$1\" and (.path | startswith(\"$2\")))" $fm/requests; }

  reset_fake
  jq -e '.running == true and .newer == true' <<< "$($GM status --json)"
  msg=$($GM update 2>&1) || { echo "$msg"; cat $fm/requests; exit 1; }
  echo "$msg"
  grep -qF "Maya updates after the answer it's writing, then starts again with v1.2.14 (it rebuilds its engine, which can take a few minutes)." <<< "$msg"
  grep -qF "Maya is v1.2.14 and answering again." <<< "$msg"
  [ "$(reqs GET "/api/update?force=1" | wc -l)" = 1 ]
  post=$(reqs POST /api/update)
  echo "$post"
  [ "$(wc -l <<< "$post")" = 1 ]
  jq -e '.path == "/api/update" and .body == "{}"
         and (.headers["content-type"] | startswith("application/json"))
         and (.headers | has("origin") | not) and (.headers | has("authorization") | not)' <<< "$post"
  [ "$(git -C $clone rev-parse HEAD)" = "$head13" ]
  [ "$(jq -r .version $conf)" = v1.2.14 ]
  grep -qP "\tupdated v1.2.13 -> v1.2.14 \(by hand\)$" $maya_log

  echo "-- Maya 1.2.35+: the offer its check made goes back whole, token too"
  offer='{"version": "1.2.14", "tag": "v1.2.14", "repo": "mw00/project-maya", "source_kind": "official", "transport": "https", "verified": true, "verified_repo": "mw00/project-maya", "checked": 1798131268.5}'
  for how in "" --if-idle; do
    reset_fake
    jq --argjson o "$offer" '. + {can_update: true, blocker: null, offer: $o}' $fm/update.json > $fm/u && mv $fm/u $fm/update.json
    msg=$($GM update $how 2>&1) || { echo "$msg"; cat $fm/requests; exit 1; }
    grep -qF "Maya is v1.2.14 and answering again." <<< "$msg"
    post=$(reqs POST /api/update)
    echo "$post"
    [ "$(wc -l <<< "$post")" = 1 ]
    jq -e --argjson o "$offer" '.body | fromjson | (.token | startswith("token-")) and (del(.token) == $o)' <<< "$post"
  done

  echo "-- Maya 1.2.35+ can't update itself: its reason, and nothing is asked"
  reset_fake
  jq '. + {can_update: false, blocker: "files in this folder were changed by hand (git status lists them)", by_hand: "git pull", offer: null}' $fm/update.json > $fm/u && mv $fm/u $fm/update.json
  msg=$($GM update 2>&1) && exit 1
  echo "$msg"
  grep -qF "Maya didn't update: Maya can't update itself here: files in this folder were changed by hand" <<< "$msg"
  grep -qF "stop it (gimbal-maya stop), then run gimbal-maya update" <<< "$msg"
  [ -z "$(reqs POST /)" ]

  echo "-- the config's API key goes with every request"
  c=$clone/maya-hy4-flash-maya-xs.json
  jq '.api_key = "sekret, other"' $c > $c.tmp && mv $c.tmp $c
  reset_fake
  $GM update
  jq -e 'select(.path != "/status") | .headers.authorization == "Bearer sekret"' $fm/requests > /dev/null
  [ "$(jq -c 'select(.headers.authorization != "Bearer sekret")' $fm/requests | wc -l)" = 0 ]
  jq '.api_key = ["k,1", "k2"]' $c > $c.tmp && mv $c.tmp $c
  reset_fake
  $GM update
  # (a list holds whole keys: a comma there is part of the key, as in Maya)
  [ "$(jq -c 'select(.headers.authorization != "Bearer k,1")' $fm/requests | wc -l)" = 0 ]
  jq 'del(.api_key)' $c > $c.tmp && mv $c.tmp $c

  echo "-- Maya refuses (400): its reason, the way by hand, and no stop"
  reset_fake
  echo 400 > $fm/post-code
  echo '{"error": {"type": "invalid_request_error", "message": "Maya can'"'"'t update itself here: files in this folder were changed by hand (git status lists them)"}}' > $fm/post.json
  msg=$($GM update 2>&1) && exit 1
  echo "$msg"
  grep -qF "Maya didn't update: Maya can't update itself here: files in this folder were changed by hand" <<< "$msg"
  grep -qF "stop it (gimbal-maya stop), then run gimbal-maya update" <<< "$msg"
  [ "$(reqs POST /api/update | wc -l)" = 1 ]
  reset_fake
  echo 400 > $fm/post-code
  echo '{"error": {"message": "this is the latest version"}}' > $fm/post.json
  [ "$($GM update 2>&1)" = "Maya says it's up to date (v1.2.13)." ]

  echo "-- Maya's update fails, or Maya doesn't come back in time"
  reset_fake
  echo '{"current": "1.2.13", "newer": true, "state": {"state": "failed", "error": "git fetch failed: no network"}}' > $fm/update-after.json
  msg=$($GM update 2>&1) && exit 1
  grep -qF "Maya's update didn't happen: git fetch failed: no network. Maya keeps running v1.2.13." <<< "$msg"
  reset_fake
  rm $fm/update-after.json
  msg=$(GIMBAL_MAYA_UPDATE_WAIT=0 $GM update 2>&1) && exit 1
  grep -qF "Maya hasn't answered on v1.2.14 after 0 minutes" <<< "$msg"

  echo "-- update --if-idle: busy, queued or silent Maya is left alone (exit 4)"
  for s in '{"busy": true, "queued": 0}' '{"busy": false, "queued": 2}'; do
    reset_fake
    echo "$s" > $fm/status.json
    rc=0; msg=$($GM update --if-idle 2>&1) || rc=$?
    [ "$rc" = 4 ]
    [ "$msg" = "Maya is answering; not updated now." ]
    [ -z "$(reqs POST /)" ]
    [ -z "$(reqs GET /api/update)" ]
  done
  reset_fake
  rm $fm/status.json
  rc=0; GIMBAL_MAYA_RUNNING=yes $GM update --if-idle 2>/dev/null || rc=$?
  [ "$rc" = 4 ]
  [ -z "$(reqs POST /)" ]
  grep -qP "\tupdate v1.2.13 -> v1.2.14 skipped \(automatic\): Maya is answering$" $maya_log
  echo "-- update --if-idle: an idle Maya is asked"
  reset_fake
  $GM update --if-idle
  [ "$(reqs POST /api/update | wc -l)" = 1 ]
  grep -qP "\tupdated v1.2.13 -> v1.2.14 \(automatic\)$" $maya_log

  kill $fake_pid
  wait $fake_pid || :
  export GIMBAL_MAYA_URL=http://127.0.0.1:9

  echo "-- update --if-idle, Maya stopped: updates as update does"
  $GM update --if-idle
  [ "$(git -C $clone describe --tags --exact-match)" = v1.2.14 ]
  # (three: the 1.2.35+ offer, the idle Maya, and this one)
  [ "$(grep -cP "\tupdated v1.2.13 -> v1.2.14 \(automatic\)$" $maya_log)" = 3 ]
  [ "$($GM update --if-idle 2>&1)" = "Maya is up to date (v1.2.14)." ]

  echo "== Local AI (AI2): models, delete-plan and delete through Maya's own code"
  # The environment's stand-in now runs the command (python3 is here).
  cat > $TMPDIR/run-env <<'SH'
  #!/bin/sh
  [ "$1" = "-c" ] && exec bash -c "$2"
  SH
  chmod +x $TMPDIR/run-env
  export GIMBAL_MAYA_ENV=$TMPDIR/run-env
  # systemctl's stand-in: nothing is active; a stop or start is recorded.
  mkdir -p $TMPDIR/bin
  printf '#!/bin/sh\ncase "$2" in stop|start) ;; *) exit 3 ;; esac\necho "$*" >> %s/systemctl-calls\n' "$HOME" > $TMPDIR/bin/systemctl
  chmod +x $TMPDIR/bin/systemctl
  export PATH=$TMPDIR/bin:$PATH

  echo "-- a clone without Maya's model code: an empty list"
  [ "$($GM models | jq -c .)" = '{"version":null,"running":false,"models":[]}' ]
  fails $GM delete-plan maya-a 2>/dev/null

  echo "-- a fake clone: its serve/models.py records what it's asked"
  rm -f $clone/maya-*.json $clone/run-*.sh
  mkdir -p $clone/serve
  : > $clone/serve/__init__.py
  cat > $clone/serve/models.py <<'PY'
  import json, shutil
  from pathlib import Path
  def config_paths(root): return sorted(Path(root).glob("maya-*.json"))
  def read(p): return json.loads(Path(p).read_text())
  def pack_of(cfg): return Path(cfg["pack"])
  def runs_from(cfg): return [Path(cfg["pack"])]
  def asked(root, line):
      with open(Path(root) / "asked", "a") as f: f.write(line + "\n")
  def describe(p, running):
      cfg = read(p)
      return {"model": cfg["model_name"], "quant": "Maya-XS", "folder": str(Path(cfg["pack"]).parent),
              "settings": {"context": 65536}, "context_range": {"trained": 262144}, "size": 1,
              "running": running is not None and Path(running).resolve() == Path(p).resolve(),
              "ok": True, "missing": None}
  def delete_plan(root, p):
      cfg = read(p)
      asked(root, "plan " + p.name)
      keep = cfg.get("keep")
      return {"ok": True, "why": None, "bytes": 7, "kept": [], "linked": 0,
              "items": [{"path": str(Path(cfg["pack"]).parent), "what": "folder", "bytes": 7, "linked": 0}],
              "shared": [{"path": keep, "what": "drafter", "users": ["maya-b.json"]}] if keep else []}
  def delete(root, p, files=False):
      plan = delete_plan(root, p)
      for it in plan["items"]:
          shutil.rmtree(it["path"])
      p.unlink()
      asked(root, "delete %s files=%s" % (p.name, files))
      return {"deleted": p.name, "freed": plan["bytes"], "files": files, "drafter_users": []}
  def ablate_file(cfg):
      a = cfg.get("args") or []
      f = a[a.index("--ablate") + 1] if "--ablate" in a else None
      return Path(f) if f and Path(f).is_file() else None
  def leftovers(root):
      m = Path.home() / "Models"
      items = [{"path": str(e), "name": e.name, "bytes": 5, "folder": True, "pack": False, "hub": False,
                "modified": 0} for e in sorted(m.glob("old-*"))]
      return {"folders": [str(m)], "items": items, "bytes": 5 * len(items)}
  def delete_leftover(root, path):
      if not any(i["path"] == str(path) for i in leftovers(root)["items"]):
          raise ValueError(f"{path} is not a file no model uses here (gone, or a model runs from it now)")
      shutil.rmtree(path)
      return {"deleted": str(path), "freed": 5}
  PY
  cat > $clone/serve/model_api.py <<'PY'
  from pathlib import Path
  def public_name(path): return Path(path).name.removesuffix(".json")
  PY
  m=$HOME/Models
  for n in a b; do
    mkdir -p $m/$n/pack
    printf 'weights' > $m/$n/w.bin
    printf 'p' > $m/$n/pack/index
  done
  mkdir -p $m/directions && printf 'd' > $m/directions/a.gguf
  printf 'shared' > $m/drafter.bin
  jq -n --arg p $m/a/pack --arg d $m/directions/a.gguf --arg k $m/drafter.bin \
    '{model_name: "model-a", pack: $p, port: 8080, keep: $k, args: ["--pack", $p, "--ablate", $d, "--port", "8080"]}' \
    > $clone/maya-a.json
  jq -n --arg p $m/b/pack --arg d $m/directions/a.gguf \
    '{model_name: "model-b", pack: $p, port: 8080, args: ["--pack", $p, "--ablate", $d]}' > $clone/maya-b.json
  printf 'log a' > $clone/maya-a.log
  printf 'log b' > $clone/maya-b.log

  echo "-- models: each config from Maya's own describe()"
  j=$($GM models)
  echo "$j"
  jq -e --arg m $m '.version == "v1.2.14" and .running == false and (.models | length) == 2
    and .models[0].name == "maya-a" and .models[0].model == "model-a" and .models[0].folder == "\($m)/a"
    and .models[0].context == 65536 and .models[0].trained_context == 262144 and .models[0].bytes == 8
    and (.models[0].files | index("\($m)/directions/a.gguf")) != null
    and .models[0].running == false and .models[0].ok == true' <<< "$j"
  [ ! -e $clone/asked ]

  echo "-- delete-plan: Maya's own plan, by its API name or without maya-"
  jq -e --arg m $m --arg c $clone '.ok and .items[0].path == "\($m)/a" and .shared[0].users == ["maya-b.json"]
    and .items[1] == {path: "\($c)/maya-a.log", what: "log", bytes: 5, linked: 0}
    and (.items | length) == 2 and .bytes == 12' <<< "$($GM delete-plan maya-a)"
  jq -e '.ok' <<< "$($GM delete-plan b)" > /dev/null
  [ "$(cat $clone/asked)" = "$(printf 'plan maya-a.json\nplan maya-b.json')" ]
  msg=$($GM delete-plan nope 2>&1) && exit 1
  grep -qF "no installed model is called nope" <<< "$msg"
  [ -d $m/a ] && [ -d $m/b ]

  echo "-- Maya running model b and busy: deleting b waits, then refuses; nothing changes"
  reset_fake
  rm -f $fm/port
  python3 $TMPDIR/fake-maya.py $fm &
  fake_pid=$!
  for i in $(seq 1 100); do [ -s $fm/port ] && break; sleep 0.1; done
  export GIMBAL_MAYA_URL=http://127.0.0.1:$(cat $fm/port)
  echo '{"models": [{"name": "maya-b:latest", "model": "maya-b:latest"}]}' > $fm/ps.json
  echo '{"busy": true, "queued": 1}' > $fm/status.json
  jq -e '.running == true and .models[1].running == true and .models[0].running == false' <<< "$($GM models)"
  msg=$(GIMBAL_MAYA_DELETE_WAIT=0 $GM delete maya-b 2>&1) && exit 1
  echo "$msg"
  grep -qF "Maya is answering a request right now, so it wasn't stopped and nothing was deleted." <<< "$msg"
  [ -d $m/b ] && [ -f $clone/maya-b.json ]
  [ ! -e $HOME/systemctl-calls ]

  echo "-- deleting a model Maya isn't running: no stop, Maya's own delete"
  j=$($GM delete a)
  jq -e --arg c $clone '.deleted == "maya-a.json" and .freed == 12 and .files == true
    and .extras == ["\($c)/maya-a.log"]' <<< "$j"
  [ ! -e $m/a ] && [ ! -e $clone/maya-a.json ] && [ ! -e $clone/maya-a.log ]
  # (the direction file stays: model b uses it too)
  [ -d $m/b ] && [ -f $m/drafter.bin ] && [ -f $m/directions/a.gguf ] && [ -f $clone/maya-b.log ]
  [ ! -e $HOME/systemctl-calls ]
  grep -qx "delete maya-a.json files=True" $clone/asked
  grep -qP "\tdeleted a \(12 bytes freed\)$" $maya_log

  echo "-- the last model using the direction file: its plan takes it"
  jq -e --arg m $m '[.items[].what] == ["folder", "log", "refusal-direction"]
    and .items[2].path == "\($m)/directions/a.gguf"' <<< "$($GM delete-plan maya-b)"

  echo "-- the running model, once Maya is idle: stopped first, then deleted"
  echo '{"busy": false, "queued": 0}' > $fm/status.json
  GIMBAL_MAYA_RUNNING=yes $GM delete maya-b > /dev/null
  grep -qx -- "--user stop gimbal-maya.service" $HOME/systemctl-calls
  [ ! -e $m/b ] && [ ! -e $clone/maya-b.json ] && [ ! -e $clone/maya-b.log ] && [ ! -e $m/directions/a.gguf ]
  grep -qP "\tstopped to delete maya-b$" $maya_log

  echo "-- leftovers: Maya's own list, and one deleted through Maya's own check"
  mkdir -p $m/old-x
  jq -e --arg m $m '.items[0].path == "\($m)/old-x" and .bytes == 5' <<< "$($GM leftovers)"
  jq -e '.freed == 5' <<< "$($GM delete-leftover $m/old-x)"
  [ ! -e $m/old-x ]
  msg=$($GM delete-leftover $m/drafter.bin 2>&1) && exit 1
  grep -qF "wasn't deleted" <<< "$msg"
  [ -f $m/drafter.bin ]
  [ "$($GM models | jq -c '.models')" = "[]" ]
  echo "== Local AI's director (AI4): start NAME and stop --when-idle"
  export GIMBAL_MAYA_URL=http://127.0.0.1:9
  rm -f $HOME/systemctl-calls
  cat >> $clone/serve/models.py <<'PY'
  def missing(cfg): return cfg.get("broken")
  def own_defaults(p): asked(Path(p).parent, "own_defaults " + Path(p).name)
  PY
  for n in c d; do
    mkdir -p $m/$n/pack
    jq -n --arg p $m/$n/pack --arg n $n '{model_name: "model-\($n)", pack: $p, port: 8080, args: ["--pack", $p]}' > $clone/maya-$n.json
  done
  jq -n --arg p $m/c/pack '{model_name: "model-e", pack: $p, port: 8080, broken: "its model files are not on this PC"}' > $clone/maya-e.json
  touch -d '2 hours ago' $clone/maya-c.json $clone/maya-d.json $clone/maya-e.json
  echo "-- start NAME, Maya stopped: NAME is the newest config, then the service starts"
  $GM start maya-c 2> $TMPDIR/start.err
  [ "$(find $clone -maxdepth 1 -name 'maya-*.json' -printf '%T@ %f\n' | sort -rn | head -n 1 | cut -d' ' -f2)" = maya-c.json ]
  grep -qx "own_defaults maya-c.json" $clone/asked
  grep -qx -- "--user start gimbal-maya.service" $HOME/systemctl-calls
  grep -qP "\tchose maya-c to start$" $maya_log
  $GM start d 2>/dev/null
  [ "$(find $clone -maxdepth 1 -name 'maya-*.json' -printf '%T@ %f\n' | sort -rn | head -n 1 | cut -d' ' -f2)" = maya-d.json ]
  echo "-- start NAME: an unknown model, or one Maya can't start, is refused and nothing starts"
  rm -f $HOME/systemctl-calls
  msg=$($GM start nope 2>&1) && exit 1
  grep -qF "no installed model is called nope" <<< "$msg"
  msg=$($GM start maya-e 2>&1) && exit 1
  grep -qF "maya-e can't start: its model files are not on this PC." <<< "$msg"
  [ ! -e $HOME/systemctl-calls ]
  echo "-- start without a name: as before"
  $GM start 2>/dev/null
  grep -qx -- "--user start gimbal-maya.service" $HOME/systemctl-calls

  echo "-- Maya running and busy: stop --when-idle waits, then exits 4; start NAME of another model is refused"
  rm -f $HOME/systemctl-calls
  reset_fake
  rm -f $fm/port
  python3 $TMPDIR/fake-maya.py $fm &
  fake_pid=$!
  for i in $(seq 1 100); do [ -s $fm/port ] && break; sleep 0.1; done
  export GIMBAL_MAYA_URL=http://127.0.0.1:$(cat $fm/port)
  echo '{"models": [{"name": "maya-d:latest", "model": "maya-d:latest"}]}' > $fm/ps.json
  echo '{"busy": true, "queued": 0}' > $fm/status.json
  rc=0; msg=$(GIMBAL_MAYA_RUNNING=yes $GM stop --when-idle --wait 0 2>&1) || rc=$?
  [ "$rc" = 4 ]
  grep -qF "Maya is still answering after 0 s, so it wasn't stopped." <<< "$msg"
  [ ! -e $HOME/systemctl-calls ]
  fails env GIMBAL_MAYA_RUNNING=yes $GM stop --when-idle --wait soon 2>/dev/null
  fails env GIMBAL_MAYA_RUNNING=yes $GM stop --later 2>/dev/null
  msg=$(GIMBAL_MAYA_RUNNING=yes $GM start maya-c 2>&1) && exit 1
  grep -qF "Maya is running another model." <<< "$msg"
  [ "$(GIMBAL_MAYA_RUNNING=yes $GM start maya-d 2>&1)" = "Maya is running maya-d already." ]
  [ ! -e $HOME/systemctl-calls ]
  echo "-- idle: stop --when-idle stops it"
  echo '{"busy": false, "queued": 0}' > $fm/status.json
  GIMBAL_MAYA_RUNNING=yes $GM stop --when-idle 2>/dev/null
  grep -qx -- "--user stop gimbal-maya.service" $HOME/systemctl-calls
  kill $fake_pid
  wait $fake_pid || :

  echo "-- help"
  grep -qF "gimbal-maya start [NAME]" <<< "$($GM --help)"
  grep -qF "gimbal-maya stop [--when-idle [--wait S]]" <<< "$($GM --help)"
  grep -qF "gimbal-maya update [--if-idle]    bring Maya to its latest release" <<< "$($GM --help)"
  grep -qF "gimbal-maya latest" <<< "$($GM --help)"
  grep -qF "gimbal-maya status [--json]" <<< "$($GM --help)"
  grep -qF "gimbal-maya delete-plan NAME" <<< "$($GM --help)"
  grep -qF "gimbal-maya delete NAME" <<< "$($GM --help)"
  grep -qF "gimbal-maya leftovers" <<< "$($GM --help)"
  grep -qF "gimbal-maya delete-leftover PATH" <<< "$($GM --help)"

  echo "== HANDOFF-25: setup with --model and --yes, without a terminal"
  # A fresh home, nothing set up; Maya not running.
  export HOME=$TMPDIR/home25
  export XDG_CONFIG_HOME=$HOME/.config XDG_DATA_HOME=$HOME/.local/share XDG_STATE_HOME=$HOME/.local/state
  mkdir -p $HOME
  export GIMBAL_MAYA_RUNNING=no GIMBAL_MAYA_URL=http://127.0.0.1:9
  latest v1.2.12
  clone=$XDG_DATA_HOME/gimbal-maya/project-maya
  maya_log=$XDG_STATE_HOME/gimbal-maya/log
  flock=${pkgs.util-linux}/bin/flock
  echo "-- status --json: features before any setup, and when GitHub can't be reached"
  jq -e '.features == ["setup-yes"] and .installed == null' <<< "$($GM status --json)"
  jq -e '.features == ["setup-yes"] and .error != null' <<< "$(GIMBAL_MAYA_RELEASES_URL=file://$TMPDIR/missing.json $GM status --json)"

  # A terminal app that only says it was started.
  mkdir -p $TMPDIR/bin25
  cat > $TMPDIR/bin25/ghostty <<'SH'
  #!/bin/sh
  printf '%s\n' "$*" >> "$HOME/terminal-calls"
  SH
  chmod +x $TMPDIR/bin25/ghostty
  # Maya's setup as a stand-in: records the command; for a setup, prints a
  # step, a progress line that rewrites itself and a line on stderr, can
  # write a config (TALK_CONFIG=1), say why it stopped (TALK_FAIL=1), wait
  # (TALK_HOLD seconds) and exit with TALK_RC.
  cat > $TMPDIR/talk-env <<'SH'
  #!/bin/sh
  [ "$1" = "-c" ] || exit 0
  printf '%s\n' "$2" >> "$HOME/env-calls"
  case "$2" in *--setup*) ;; *) exit 0 ;; esac
  [ -z "$TALK_HOLD" ] || sleep "$TALK_HOLD"
  printf '== step 1 ==\n'
  printf '\r  10%%   \r  55%%   \r  100%%   \n'
  echo "a line on stderr" >&2
  [ -z "$TALK_FAIL" ] || printf '\n  [X]  not enough free space here\n       free some space\n'
  [ "$TALK_CONFIG" != 1 ] || echo '{"port": 8080}' > "$XDG_DATA_HOME/gimbal-maya/project-maya/maya-qwen4-35b-a3b.json"
  rc=$TALK_RC
  exit "$((rc + 0))"
  SH
  chmod +x $TMPDIR/talk-env
  export GIMBAL_MAYA_ENV=$TMPDIR/talk-env

  echo "-- a plain setup from outside a terminal still opens one (with --model passed on)"
  PATH=$TMPDIR/bin25:$PATH $GM setup --models '~/Maya-models' < /dev/null
  grep -qxF -- "--title=Set up Maya -e $GM setup --models $HOME/Maya-models --here" $HOME/terminal-calls
  PATH=$TMPDIR/bin25:$PATH $GM setup --models '~/Maya-models' --model qwen4 < /dev/null
  grep -qxF -- "--title=Set up Maya -e $GM setup --models $HOME/Maya-models --model qwen4 --here" $HOME/terminal-calls
  [ ! -e $HOME/env-calls ]
  echo "-- the default terminal comes first (desktop/terminal.nix)"
  mkdir -p $TMPDIR/bin25-default
  sed 's/terminal-calls/default-terminal-calls/' $TMPDIR/bin25/ghostty > $TMPDIR/bin25-default/xdg-terminal-exec
  chmod +x $TMPDIR/bin25-default/xdg-terminal-exec
  calls=$(wc -l < $HOME/terminal-calls)
  PATH=$TMPDIR/bin25-default:$TMPDIR/bin25:$PATH $GM setup --models '~/Maya-models' < /dev/null
  grep -qxF -- "--title=Set up Maya -e $GM setup --models $HOME/Maya-models --here" $HOME/default-terminal-calls
  [ "$(wc -l < $HOME/terminal-calls)" = "$calls" ]
  [ ! -e $HOME/env-calls ]

  echo "-- --yes: no terminal, Maya's own --yes --download-model --plain, the lines as they come"
  calls=$(wc -l < $HOME/terminal-calls)
  rc=0; o=$(PATH=$TMPDIR/bin25:$PATH TALK_CONFIG=1 $GM setup --models '~/Maya-models' --model qwen4 --yes < /dev/null) || rc=$?
  echo "$o"
  [ "$rc" = 0 ]
  [ "$(wc -l < $HOME/terminal-calls)" = "$calls" ]
  [ "$(tail -n 1 $HOME/env-calls)" = "cd $clone && exec ./maya.sh --backend hip --setup --no-start --models-dir $HOME/Maya-models --model qwen4 --yes --download-model --plain" ]
  [ "$(git -C $clone describe --tags --exact-match)" = v1.2.12 ]
  fails grep -q $'\r' <<< "$o"
  grep -qx "== step 1 ==" <<< "$o"
  grep -qx "  10%" <<< "$o"
  grep -qx "  55%" <<< "$o"
  grep -qx "  100%" <<< "$o"
  grep -qx "a line on stderr" <<< "$o"
  fails grep -q "^$" <<< "$o"
  fails grep -q "Press Enter" <<< "$o"
  grep -qF "Setting up qwen4 with Maya's suggested answers. The models go in $HOME/Maya-models" <<< "$o"
  [ "$(tail -n 1 <<< "$o")" = "Maya is set up." ]
  grep -qP "\tsetup models=$HOME/Maya-models model=qwen4 yes$" $maya_log
  grep -qP "\tsetup finished \(maya-qwen4-35b-a3b\)$" $maya_log
  [ "$($GM where)" = "$HOME/Maya-models" ]
  jq -e '.features == ["setup-yes"] and .installed == "v1.2.12"' <<< "$($GM status --json)"

  echo "-- the quant comes right after the model; without --yes the line ends there"
  TALK_CONFIG=1 $GM setup --models '~/Maya-models' --model qwen4 --qwen4moe-quant UD-Q4_K_XL --yes < /dev/null > /dev/null
  [ "$(tail -n 1 $HOME/env-calls)" = "cd $clone && exec ./maya.sh --backend hip --setup --no-start --models-dir $HOME/Maya-models --model qwen4 --qwen4moe-quant UD-Q4_K_XL --yes --download-model --plain" ]
  $GM setup --here --models '~/Maya-models' --model=qwen4 < /dev/null > /dev/null 2>&1
  [ "$(tail -n 1 $HOME/env-calls)" = "cd $clone && exec ./maya.sh --backend hip --setup --no-start --models-dir $HOME/Maya-models --model qwen4" ]

  echo "-- odd names are refused and nothing runs"
  calls=$(wc -l < $HOME/env-calls)
  msg=$($GM setup --models '~/Maya-models' --model "" --yes 2>&1 < /dev/null) && exit 1
  grep -qF "setup: --model needs a name" <<< "$msg"
  msg=$($GM setup --models '~/Maya-models' --model --yes 2>&1 < /dev/null) && exit 1
  grep -qF "setup: --model needs a name" <<< "$msg"
  msg=$($GM setup --models '~/Maya-models' --yes --model 2>&1 < /dev/null) && exit 1
  grep -qF "setup: --model needs a name" <<< "$msg"
  msg=$($GM setup --models '~/Maya-models' --model qwen4 --qwen4moe-quant 'a b' --yes 2>&1 < /dev/null) && exit 1
  grep -qF "setup: --qwen4moe-quant a\ b isn't a name Maya uses." <<< "$msg"
  msg=$($GM setup --models '~/Maya-models' --model 'qwen4;true' --yes 2>&1 < /dev/null) && exit 1
  grep -qF "setup: --model qwen4\;true isn't a name Maya uses." <<< "$msg"
  msg=$($GM setup --models '~/Maya-models' --qwen4moe-quant=UD/Q4 --yes 2>&1 < /dev/null) && exit 1
  grep -qF "isn't a name Maya uses" <<< "$msg"
  msg=$($GM setup --models '~/Maya-models' --yess 2>&1 < /dev/null) && exit 1
  grep -qF "setup: unknown option --yess" <<< "$msg"
  [ "$(wc -l < $HOME/env-calls)" = "$calls" ]

  echo "-- exit codes: 3 when no model is in place (an older config doesn't count), 1 with Maya's reason"
  rm -f $clone/maya-*.json
  echo '{}' > $clone/maya-old.json
  touch -d '1 hour ago' $clone/maya-old.json
  rc=0; o=$($GM setup --models '~/Maya-models' --model qwen4 --yes < /dev/null) || rc=$?
  [ "$rc" = 3 ]
  [ "$(tail -n 1 <<< "$o")" = "Maya's setup finished, but no model is in place." ]
  grep -qP "\tsetup finished without a model$" $maya_log
  rc=0; o=$(TALK_RC=1 TALK_FAIL=1 $GM setup --models '~/Maya-models' --model qwen4 --yes < /dev/null) || rc=$?
  [ "$rc" = 1 ]
  [ "$(tail -n 1 <<< "$o")" = "Maya's setup stopped: not enough free space here." ]
  grep -qP "\tsetup stopped \(1\)$" $maya_log
  rc=0; o=$(TALK_RC=2 $GM setup --models '~/Maya-models' --model qwen4 --yes < /dev/null) || rc=$?
  [ "$rc" = 1 ]
  [ "$(tail -n 1 <<< "$o")" = "Maya's setup stopped: exit 2." ]
  echo "-- a plain setup without a new model still ends 0, as before"
  rm -f $clone/maya-*.json
  $GM setup --here --models '~/Maya-models' < /dev/null > /dev/null 2>&1

  echo "-- one setup at a time: exit 5, nothing run, no terminal"
  lock=$XDG_STATE_HOME/gimbal-maya/setup.lock
  ( $flock -x 9; sleep 3 ) 9> $lock &
  holder=$!
  for i in $(seq 1 100); do $flock -n $lock true || break; sleep 0.1; done
  calls=$(wc -l < $HOME/env-calls)
  tcalls=$(wc -l < $HOME/terminal-calls)
  rc=0; o=$($GM setup --models '~/Maya-models' --model qwen4 --yes < /dev/null) || rc=$?
  [ "$rc" = 5 ]
  [ "$o" = "Maya's setup is already running." ]
  rc=0; PATH=$TMPDIR/bin25:$PATH $GM setup --models '~/Maya-models' < /dev/null 2> /dev/null || rc=$?
  [ "$rc" = 5 ]
  [ "$(wc -l < $HOME/env-calls)" = "$calls" ]
  [ "$(wc -l < $HOME/terminal-calls)" = "$tcalls" ]
  wait $holder
  TALK_CONFIG=1 $GM setup --models '~/Maya-models' --model qwen4 --yes < /dev/null > /dev/null
  echo "-- a setup that's running holds the lock until it ends"
  TALK_CONFIG=1 TALK_HOLD=3 $GM setup --models '~/Maya-models' --model qwen4 --yes < /dev/null > /dev/null &
  first=$!
  for i in $(seq 1 100); do $flock -n $lock true || break; sleep 0.1; done
  rc=0; $GM setup --models '~/Maya-models' --model qwen4 --yes < /dev/null > /dev/null || rc=$?
  [ "$rc" = 5 ]
  wait $first

  echo "-- help"
  grep -qF "gimbal-maya setup --models DIR [--model NAME] [--qwen4moe-quant Q] [--yes]" <<< "$($GM --help)"

  touch $out
''
