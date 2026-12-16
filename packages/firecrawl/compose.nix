# AI8c decision 3: Gimbal's own compose file for Firecrawl, not Firecrawl's.
#   - No published ports: the API is reached only through the gate's socket.
#   - `inside` is internal (no way out): PostgreSQL, Redis, RabbitMQ and the
#     gate live only there. `out` reaches the internet: only the API (its
#     plain-fetch engine) and the Camoufox stand-in.
#   - No host.docker.internal, no FoundationDB, no admin routes, no model,
#     no proxy, no search through SearXNG (read_page only, decision 1).
#   - Every image is a gimbal-firecrawl/ image loaded from the Nix store;
#     nothing is pulled.
# ${…} values come from the start script: GIMBAL_UID/GIMBAL_GID (the gate
# runs as the person), GIMBAL_SOCKET_DIR, and POSTGRES_PASSWORD from the
# person's 0600 env file.
{ writeText, images }:
let
  ref = img: "${img.imageName}:${img.imageTag}";
  logging = {
    driver = "json-file";
    options = { max-size = "5m"; max-file = "2"; };
  };
  hardened = {
    security_opt = [ "no-new-privileges:true" ];
    inherit logging;
    pull_policy = "never";
  };
  common = {
    REDIS_URL = "redis://redis:6379";
    REDIS_RATE_LIMIT_URL = "redis://redis:6379";
    PLAYWRIGHT_MICROSERVICE_URL = "http://browser:3000/scrape";
    POSTGRES_USER = "postgres";
    POSTGRES_PASSWORD = "\${POSTGRES_PASSWORD:?}";
    POSTGRES_DB = "postgres";
    POSTGRES_HOST = "nuq-postgres";
    POSTGRES_PORT = "5432";
    NUM_WORKERS_PER_QUEUE = "8";
    CRAWL_CONCURRENT_REQUESTS = "5";
    MAX_CONCURRENT_JOBS = "5";
    BROWSER_POOL_SIZE = "5";
    USE_DB_AUTHENTICATION = "false";
  };
  compose = {
    services = {
      api = hardened // {
        image = ref images.api;
        command = [ "node" "dist/src/harness.js" "--start-docker" ];
        environment = common // {
          HOST = "0.0.0.0";
          PORT = "3002";
          WORKER_PORT = "3005";
          NUQ_RABBITMQ_URL = "amqp://rabbitmq:5672";
          HARNESS_STARTUP_TIMEOUT_MS = "60000";
          ENV = "local";
        };
        ulimits.nofile = { soft = 65535; hard = 65535; };
        networks = [ "inside" "out" ];
        depends_on = {
          redis.condition = "service_started";
          browser.condition = "service_started";
          rabbitmq.condition = "service_healthy";
          nuq-postgres.condition = "service_healthy";
        };
        cap_drop = [ "ALL" ];
        mem_limit = "8g";
        memswap_limit = "8g";
        cpus = 4.0;
        healthcheck = {
          test = [ "CMD" "node" "-e" "fetch('http://127.0.0.1:3002/health/liveness').then(r=>process.exit(r.ok?0:1),()=>process.exit(1))" ];
          interval = "5s";
          timeout = "5s";
          retries = 30;
          start_period = "10s";
        };
      };
      browser = hardened // {
        image = ref images.browser;
        environment = {
          MAX_CONCURRENT_PAGES = "5";
        };
        networks = [ "inside" "out" ];
        cap_drop = [ "ALL" ];
        mem_limit = "4g";
        memswap_limit = "4g";
        cpus = 2.0;
        shm_size = "1g";
        tmpfs = [ "/tmp:size=1g,mode=1777,nosuid" ];
        read_only = true;
      };
      redis = hardened // {
        image = ref images.redis;
        command = [ "redis-server" "--bind" "0.0.0.0" "--save" "" "--appendonly" "no" ];
        networks = [ "inside" ];
        cap_drop = [ "ALL" ];
      };
      rabbitmq = hardened // {
        image = ref images.rabbitmq;
        networks = [ "inside" ];
        cap_drop = [ "ALL" ];
        # Step 0: its entrypoint switches to the rabbitmq user (su-exec), and
        # its health check (run as root) reads the rabbitmq user's cookie.
        cap_add = [ "SETUID" "SETGID" "DAC_OVERRIDE" ];
        healthcheck = {
          test = [ "CMD" "rabbitmq-diagnostics" "-q" "check_running" ];
          interval = "5s";
          timeout = "5s";
          retries = 10;
          start_period = "5s";
        };
      };
      nuq-postgres = hardened // {
        image = ref images.postgres;
        environment = {
          POSTGRES_USER = "postgres";
          POSTGRES_PASSWORD = "\${POSTGRES_PASSWORD:?}";
          POSTGRES_DB = "postgres";
        };
        networks = [ "inside" ];
        cap_drop = [ "ALL" ];
        # Step 0: its entrypoint makes and owns the data folder, then
        # switches to the postgres user; without DAC_OVERRIDE it can't read
        # the folder it just made.
        cap_add = [ "SETUID" "SETGID" "CHOWN" "DAC_OVERRIDE" "FOWNER" ];
        healthcheck = {
          test = [ "CMD-SHELL" "pg_isready -U postgres -d postgres" ];
          interval = "5s";
          timeout = "5s";
          retries = 10;
          start_period = "5s";
        };
      };
      gate = hardened // {
        image = ref images.gate;
        user = "\${GIMBAL_UID:?}:\${GIMBAL_GID:?}";
        volumes = [ "\${GIMBAL_SOCKET_DIR:?}:/run/gate" ];
        networks = [ "inside" ];
        cap_drop = [ "ALL" ];
        read_only = true;
        depends_on.api.condition = "service_healthy";
      };
    };
    networks = {
      inside.internal = true;
      out = { };
    };
  };
in
{
  # The attribute set (for the checks) and the file the unit runs.
  value = compose;
  file = writeText "gimbal-firecrawl-compose.json" (builtins.toJSON compose);
}
