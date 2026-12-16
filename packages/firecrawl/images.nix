# AI8c decision 2: every image Firecrawl's stack runs, pinned by digest and
# fetched into the Nix store, so starting needs no network, never pulls, and
# a rollback takes the images back with the system. Each is loaded into
# Docker under a gimbal-firecrawl/ name whose tag carries the pin, so
# Gimbal's images are easy to tell from anyone else's.
#
# Firecrawl v2.11.967 (commit b0d7f17, pin.json): the API image is tagged 2.11.967;
# nuq-postgres has only per-commit tags, and sha-9b966a6b56c0 is the last
# change to apps/nuq-postgres at that release. Redis and RabbitMQ are the
# images Firecrawl's compose file names (rabbitmq's alpine build, without
# the management web page Gimbal doesn't use).
{ dockerTools, socat, cacert, browser }:
let
  # pin.json is also read by the weekly report (checks/os-weekly/behind.py).
  pin = builtins.fromJSON (builtins.readFile ./pin.json);
  pull = { imageName, imageDigest, sha256, short, version }:
    dockerTools.pullImage {
      inherit imageName imageDigest sha256;
      os = "linux";
      arch = "amd64";
      finalImageName = "gimbal-firecrawl/${short}";
      finalImageTag = "${version}-${builtins.substring 7 12 imageDigest}";
    };
in
{
  inherit (pin) version;

  api = pull {
    imageName = "ghcr.io/firecrawl/firecrawl";
    imageDigest = "sha256:d57e08e162dabad53fedb2a86dd1ddedb8fee488f2b52dddfb30fffe1df77f67";
    sha256 = "sha256-SH7oeE/pForkMjp2i+wvbETxdcMEiShukn3RgWyg4AM=";
    short = "api";
    inherit (pin) version;
  };
  postgres = pull {
    imageName = "ghcr.io/firecrawl/nuq-postgres";
    imageDigest = "sha256:49ec6829172d8ec2c63140815d04a56a7e75fe87637d72375221845c03c07ddb";
    sha256 = "sha256-bl7YnEF16yWpEmAoixqvftCBWk/ZjyCV/5s2VEMQUzo=";
    short = "nuq-postgres";
    version = "9b966a6b56c0";
  };
  redis = pull {
    imageName = "docker.io/library/redis";
    imageDigest = "sha256:784c64a831a6005c2f37c2a3442beb9713360aa91f4c8c89e85af2a0e8428c1d";
    sha256 = "sha256-lqGcGCOwPrIhxZWPbal+mSAQyqforKFdk6w+RM2VRaE=";
    short = "redis";
    version = "alpine";
  };
  rabbitmq = pull {
    imageName = "docker.io/library/rabbitmq";
    imageDigest = "sha256:85908ad0de1dc0668114e9549c4a0ade7af92351c7b0e5608bdcc1e016fe1d26";
    sha256 = "sha256-LpxSinMBo7tXQJ5i6/HFqdQKqjKgRj0OjhNslqSlgW8=";
    short = "rabbitmq";
    version = "3-alpine";
  };

  # Gimbal's own: the Camoufox stand-in, and the gate (decision 5).
  browser = dockerTools.buildLayeredImage {
    name = "gimbal-firecrawl/browser";
    # /bin/sh: Xvfb runs its keymap compiler through the shell.
    contents = [ dockerTools.fakeNss dockerTools.binSh ];
    extraCommands = "mkdir -p tmp && chmod 1777 tmp";
    config = {
      Entrypoint = [ "${browser}/bin/gimbal-firecrawl-browser" ];
      Env = [
        "PORT=3000"
        "HOST=0.0.0.0"
        "HOME=/tmp"
        "XDG_CACHE_HOME=/tmp/.cache"
        "SSL_CERT_FILE=${cacert}/etc/ssl/certs/ca-bundle.crt"
      ];
      User = "65534:65534";
    };
  };
  gate = dockerTools.buildLayeredImage {
    name = "gimbal-firecrawl/gate";
    config.Entrypoint = [
      "${socat}/bin/socat"
      "UNIX-LISTEN:/run/gate/api.sock,fork,mode=600,unlink-early"
      "TCP:api:3002"
    ];
  };
}
