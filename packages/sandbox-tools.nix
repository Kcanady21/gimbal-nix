# Build tools for Gimbal Manager's install-command sandbox only
# (gimbal-manager-prompts/M42-failed-install-help.md, A1). Installers that
# compile something (node-gyp for Node modules such as Hermes's node-pty,
# Python packages from source, `make`) need a C/C++ compiler, make,
# pkg-config and Python. The desktop's PATH has none of them, on purpose;
# apps.nix puts this set at /etc/gimbal/sandbox-tools and the sandbox adds
# its bin folder after the computer's own, so a tool the person installed
# wins. What gets compiled links Nix's glibc and libstdc++, which programs
# started through nix-ld load too.
{ buildEnv, gcc, gnumake, pkg-config, python3, binutils }:
buildEnv {
  name = "gimbal-sandbox-tools";
  paths = [ gcc gnumake pkg-config python3 binutils ];
  pathsToLink = [ "/bin" ];
}
