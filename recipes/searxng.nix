# AI8: SearXNG, private web search for the AI tools, on this computer only.
# A user service on 127.0.0.1:13301, started by Gimbal Manager and gated by
# ~/.config/gimbal-ai/tools/searxng.on. The first start writes a settings
# file with a fresh secret key; an existing file is never overwritten.
{ config, lib, pkgs, ... }:
let
  users = config.gimbal.recipes.searxng.users;
  p = config.gimbal.recipePkgs.searxng or pkgs;
  searxng = p.searxng;
  run = pkgs.writeShellScript "gimbal-searxng" ''
    set -eu
    dir="$HOME/.config/gimbal-ai/tools/searxng"
    settings="$dir/settings.yml"
    if [ ! -e "$settings" ]; then
      mkdir -p "$dir"
      umask 077
      secret=$(${pkgs.coreutils}/bin/od -An -N32 -tx1 /dev/urandom | ${pkgs.coreutils}/bin/tr -d ' \n')
      tmp="$settings.tmp"
      cat > "$tmp" <<EOF
use_default_settings: true
server:
  bind_address: 127.0.0.1
  port: 13301
  secret_key: "$secret"
  limiter: false
search:
  formats: [html, json]
EOF
      chmod 600 "$tmp"
      mv "$tmp" "$settings"
    fi
    export SEARXNG_SETTINGS_PATH="$settings"
    exec ${searxng}/bin/searxng-run
  '';
in
{
  options.gimbal.recipes.searxng.users = lib.mkOption {
    type = lib.types.listOf lib.types.str;
    default = [ ];
    description = "Users who set up SearXNG for their AI tools (apps.json).";
  };

  config = lib.mkIf (users != [ ]) {
    environment.systemPackages = [ run ];
    systemd.user.services.gimbal-searxng = {
      description = "SearXNG for Gimbal's AI tools";
      wantedBy = [ "default.target" ];
      unitConfig = {
        ConditionUser = map (u: "|${u}") users;
        ConditionPathExists = "%h/.config/gimbal-ai/tools/searxng.on";
      };
      serviceConfig = {
        Type = "simple";
        ExecStart = "${run}";
        Restart = "on-failure";
      };
    };
  };
}