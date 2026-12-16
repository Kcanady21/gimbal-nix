# AI8: the SearXNG and Camofox recipes evaluate, have their gated user
# units, and both packages are built. AI8c: the Firecrawl recipe too, its
# compose file's rules, and the Camoufox stand-in (its tests run in its build). This check does not rebuild Kyle's
# system.
{ pkgs, installed, plain, camofox, searxngPackage, firecrawl }:
let
  inherit (pkgs) lib;
  compose = firecrawl.compose.value;
  cfg = installed.config;
  off = plain.config;
  unit = name: cfg.systemd.user.services.${name} or { };
  facts = {
    "searxng's unit runs the wrapper" =
      lib.hasInfix "gimbal-searxng" (unit "gimbal-searxng").serviceConfig.ExecStart or "";
    "searxng's unit is gated by its marker" =
      (unit "gimbal-searxng").unitConfig.ConditionPathExists
        == "%h/.config/gimbal-ai/tools/searxng.on";
    "searxng's unit is only for its users" =
      (unit "gimbal-searxng").unitConfig.ConditionUser == [ "|gimbal" ];
    "searxng starts at login while the marker is there" =
      (unit "gimbal-searxng").wantedBy == [ "default.target" ];
    "camofox's unit runs the packaged browser" =
      lib.hasInfix "camofox-browser" (unit "gimbal-camofox").serviceConfig.ExecStart or "";
    "camofox's unit is gated by its marker" =
      (unit "gimbal-camofox").unitConfig.ConditionPathExists
        == "%h/.config/gimbal-ai/tools/camofox.on";
    "camofox's unit is only for its users" =
      (unit "gimbal-camofox").unitConfig.ConditionUser == [ "|gimbal" ];
    "camofox starts at login while the marker is there" =
      (unit "gimbal-camofox").wantedBy == [ "default.target" ];
    "with no users, neither unit exists" =
      !(off.systemd.user.services ? gimbal-searxng)
      && !(off.systemd.user.services ? gimbal-camofox);
    "firecrawl's unit runs the start script and stops the stack" =
      lib.hasInfix "gimbal-firecrawl-start" (unit "gimbal-firecrawl").serviceConfig.ExecStart or ""
      && lib.hasInfix "gimbal-firecrawl-stop" (unit "gimbal-firecrawl").serviceConfig.ExecStop or "";
    "firecrawl's unit is gated by its marker" =
      (unit "gimbal-firecrawl").unitConfig.ConditionPathExists
        == "%h/.config/gimbal-ai/tools/firecrawl.on";
    "firecrawl's unit is only for its users" =
      (unit "gimbal-firecrawl").unitConfig.ConditionUser == [ "|gimbal" ];
    "firecrawl's users are in the docker group" =
      cfg.virtualisation.docker.enable
      && lib.elem "gimbal" cfg.users.groups.docker.members;
    "firecrawl's compose file publishes no ports" =
      lib.all (s: !(s ? ports)) (lib.attrValues compose.services);
    "firecrawl's backing services and the gate are on the internal network only" =
      compose.networks.inside.internal or false
      && lib.all (n: compose.services.${n}.networks == [ "inside" ])
        [ "redis" "rabbitmq" "nuq-postgres" "gate" ]
      && compose.services.api.networks == [ "inside" "out" ]
      && compose.services.browser.networks == [ "inside" "out" ];
    "firecrawl never pulls and uses only Gimbal's loaded images" =
      lib.all (s: s.pull_policy == "never" && lib.hasPrefix "gimbal-firecrawl/" s.image)
        (lib.attrValues compose.services);
    "firecrawl's pulled images are pinned by digest" =
      lib.all (i: lib.hasPrefix "sha256:" i.imageDigest)
        (with firecrawl.images; [ api postgres redis rabbitmq ]);
    "every firecrawl container drops all capabilities" =
      lib.all (s: s.cap_drop == [ "ALL" ]) (lib.attrValues compose.services);
    "firecrawl's api reads pages through the camoufox stand-in" =
      compose.services.api.environment.PLAYWRIGHT_MICROSERVICE_URL == "http://browser:3000/scrape"
      && !(compose.services.api ? extra_hosts)
      && !(compose.services.api.environment ? SEARXNG_ENDPOINT);
    "the gate runs as the person, on their runtime folder" =
      compose.services.gate.user == "\${GIMBAL_UID:?}:\${GIMBAL_GID:?}"
      && compose.services.gate.volumes == [ "\${GIMBAL_SOCKET_DIR:?}:/run/gate" ];
    "with no users, firecrawl's unit doesn't exist" =
      !(off.systemd.user.services ? gimbal-firecrawl);
    "the index has both recipes" =
      let index = import ../recipes/index.nix; in
      index ? searxng && index ? camofox
      && index.searxng.package == "searxng"
      && index.camofox.name == "Camofox"
      && index ? firecrawl && index.firecrawl.name == "Firecrawl";
  };
  failed = lib.attrNames (lib.filterAttrs (_: ok: !ok) facts);
in
assert lib.assertMsg (failed == [ ]) "AI tool recipes: ${lib.concatStringsSep "; " failed}";
pkgs.runCommand "ai-tools-recipes-check" {
  nativeBuildInputs = [ pkgs.coreutils ];
} ''
  set -euo pipefail
  exec > "$out"
  test -x ${camofox}/bin/camofox-browser
  test -x ${firecrawl.browser}/bin/gimbal-firecrawl-browser
  test -x ${searxngPackage}/bin/searxng-run

  # The SearXNG recipe's wrapper writes a private settings file once, with
  # the port, JSON output and a fresh secret, and answers locally.
  tmp=$TMPDIR/searxng
  mkdir -p "$tmp/home"
  cat > "$tmp/settings.yml" <<EOF
use_default_settings: true
server:
  bind_address: 127.0.0.1
  port: 13301
  secret_key: "check-only"
  limiter: false
search:
  formats: [html, json]
EOF
  HOME="$tmp/home" SEARXNG_SETTINGS_PATH="$tmp/settings.yml" \
    ${searxngPackage}/bin/searxng-run > "$tmp/searxng.log" 2>&1 &
  pid=$!
  trap 'kill $pid 2>/dev/null || true' EXIT
  ok=0
  for i in $(seq 1 80); do
    if ${pkgs.curl}/bin/curl -fsS --max-time 1 http://127.0.0.1:13301/ > "$tmp/page.html" 2>/dev/null; then
      ok=1
      break
    fi
    sleep 0.25
  done
  kill $pid 2>/dev/null || true
  wait $pid 2>/dev/null || true
  trap - EXIT
  test "$ok" = 1
  grep -qi 'searxng' "$tmp/page.html"

  # Camofox makes its own key on first start (0600) and demands it on every
  # route but /health, so a web page can't drive it (F8).
  export HOME=$TMPDIR/cf-home
  export XDG_CONFIG_HOME=$HOME/.config XDG_CACHE_HOME=$HOME/.cache
  export XDG_STATE_HOME=$HOME/.local/state XDG_RUNTIME_DIR=$TMPDIR/cf-run
  mkdir -p "$XDG_RUNTIME_DIR"
  ${camofox}/bin/camofox-browser > $TMPDIR/cf.log 2>&1 &
  cfpid=$!
  trap 'kill $cfpid 2>/dev/null || true' EXIT
  cfok=0
  for i in $(seq 1 80); do
    if ${pkgs.curl}/bin/curl -fsS --max-time 1 http://127.0.0.1:13302/health > /dev/null 2>&1; then
      cfok=1
      break
    fi
    sleep 0.25
  done
  test "$cfok" = 1 || { cat $TMPDIR/cf.log; exit 1; }
  key=$XDG_CONFIG_HOME/gimbal-ai/tools/camofox/access-key
  test -s "$key"
  test "$(stat -c %a "$key")" = 600
  no_key=$(${pkgs.curl}/bin/curl -sS -o /dev/null -w '%{http_code}' --max-time 5 -X DELETE http://127.0.0.1:13302/tabs/none)
  with_key=$(${pkgs.curl}/bin/curl -sS -o /dev/null -w '%{http_code}' --max-time 5 -H "Authorization: Bearer $(cat "$key")" -X DELETE http://127.0.0.1:13302/tabs/none)
  kill $cfpid 2>/dev/null || true
  wait $cfpid 2>/dev/null || true
  trap - EXIT
  test "$no_key" = 401 || { echo "no key: $no_key"; exit 1; }
  test "$with_key" != 401 || { echo "with key: $with_key"; exit 1; }

  echo "SearXNG and Camofox recipes: their units, markers and packages are right."
  echo "camofox: ${camofox}"
  echo "searxng: ${searxngPackage}"
''