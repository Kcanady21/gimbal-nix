# AI8c decision 6: the user unit's start and stop. Start loads any image
# Docker doesn't have yet from the Nix store (never pulls), makes the
# person's 0600 env file with a PostgreSQL password the first time, and the
# socket folder in their runtime folder, then runs the stack in the
# foreground. Stop takes the project down with its volumes (PostgreSQL's and
# RabbitMQ's images declare some; nothing in them is kept between starts).
# The project is per user.
{ writeShellApplication, coreutils, docker, images, compose }:
let
  loads = builtins.concatStringsSep "\n" (map
    (img: ''
      if ! docker image inspect "${img.imageName}:${img.imageTag}" >/dev/null 2>&1; then
        docker load -q -i "${img}"
      fi'')
    [ images.api images.postgres images.redis images.rabbitmq images.browser images.gate ]);
  project = ''project="gimbal-firecrawl-$(id -u)"'';
in
{
  start = writeShellApplication {
    name = "gimbal-firecrawl-start";
    runtimeInputs = [ coreutils docker ];
    text = ''
      ${project}
      config="''${XDG_CONFIG_HOME:-$HOME/.config}/gimbal-ai/tools/firecrawl"
      mkdir -p "$config"
      chmod 700 "$config"
      env_file="$config/env"
      if [ ! -s "$env_file" ]; then
        (umask 077; printf 'POSTGRES_PASSWORD=%s\n' "$(od -An -N32 -tx1 /dev/urandom | tr -d ' \n')" > "$env_file.new")
        mv "$env_file.new" "$env_file"
      fi
      : "''${XDG_RUNTIME_DIR:?XDG_RUNTIME_DIR is not set}"
      sockets="$XDG_RUNTIME_DIR/gimbal-firecrawl"
      mkdir -p "$sockets"
      chmod 700 "$sockets"
      rm -f "$sockets/api.sock"
      ${loads}
      GIMBAL_UID="$(id -u)" GIMBAL_GID="$(id -g)" GIMBAL_SOCKET_DIR="$sockets" \
        exec docker compose -p "$project" -f ${compose.file} --env-file "$env_file" \
          up --pull never --abort-on-container-exit --remove-orphans
    '';
  };
  stop = writeShellApplication {
    name = "gimbal-firecrawl-stop";
    runtimeInputs = [ coreutils docker ];
    text = ''
      ${project}
      GIMBAL_UID="$(id -u)" GIMBAL_GID="$(id -g)" GIMBAL_SOCKET_DIR="''${XDG_RUNTIME_DIR:-/tmp}/gimbal-firecrawl" \
        POSTGRES_PASSWORD=unused \
        docker compose -p "$project" -f ${compose.file} down --volumes --timeout 20 || true
      rm -f "''${XDG_RUNTIME_DIR:-/nonexistent}/gimbal-firecrawl/api.sock"
    '';
  };
}
