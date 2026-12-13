# Camofox (AI8, AI-D21): a browser for agents, as a user service on
# 127.0.0.1:13302. The npm postinstall's Camoufox download is skipped: the
# browser is packages/camofox/camoufox.nix in the Nix store, so the service
# needs no network to start and no writable store.
{ lib, buildNpmPackage, fetchFromGitHub, makeWrapper, camoufox,
  xorg, which, coreutils, ... }:
let
  camoufoxPkg = camoufox;
in
buildNpmPackage rec {
  pname = "camofox-browser";
  version = "1.19.0";
  src = fetchFromGitHub {
    owner = "jo-inc";
    repo = "camofox-browser";
    rev = "v${version}";
    hash = "sha256-pTfAcYBgXGCvZfxXTduqOHjx3+w0jB/zv3sPs26476E=";
  };
  npmDepsHash = "sha256-cXgDqwO8HgtQsWI5tXFcV1ordbiS/Xeo0ZFzuhFOj68=";
  # The postinstall would fetch Camoufox into the build's HOME; this tells
  # it not to. Every dependency is still installed from npmDepsHash.
  env = {
    CAMOFOX_SKIP_DOWNLOAD = "1";
    PLAYWRIGHT_SKIP_BROWSER_DOWNLOAD = "1";
  };
  nativeBuildInputs = [ makeWrapper ];
  postInstall = ''
    wrapProgram $out/bin/camofox-browser \
      --set CAMOFOX_PORT 13302 \
      --set CAMOFOX_BIND_HOST 127.0.0.1 \
      --set CAMOUFOX_EXECUTABLE ${camoufoxPkg}/lib/camoufox/camoufox-bin \
      --set CAMOFOX_DISABLE_DEFAULT_ADDONS 1 \
      --set CAMOFOX_CRASH_REPORT_ENABLED false \
      --set CAMOFOX_SKIP_DOWNLOAD 1 \
      --set PLAYWRIGHT_SKIP_BROWSER_DOWNLOAD 1 \
      --prefix PATH : ${lib.makeBinPath [ xorg.xorgserver which coreutils ]} \
      --run 'export CAMOUFOX_INSTALL_DIR="''${XDG_CACHE_HOME:-$HOME/.cache}/camoufox"; ${coreutils}/bin/mkdir -p "$CAMOUFOX_INSTALL_DIR"; d="''${XDG_CONFIG_HOME:-$HOME/.config}/gimbal-ai/tools/camofox"; k="$d/access-key"; if [ ! -s "$k" ]; then ${coreutils}/bin/mkdir -p "$d"; (umask 077; ${coreutils}/bin/od -An -N32 -tx1 /dev/urandom | ${coreutils}/bin/tr -d " \n" > "$k"); fi; CAMOFOX_ACCESS_KEY="$(${coreutils}/bin/cat "$k")"; export CAMOFOX_ACCESS_KEY'
  '';
  meta = {
    description = "A browser for AI agents, driven through a local web API";
    homepage = "https://github.com/jo-inc/camofox-browser";
    license = lib.licenses.mit;
    platforms = [ "x86_64-linux" ];
    mainProgram = "camofox-browser";
  };
}