# Apps that keep themselves and their family of apps up to date with apt,
# run through Gimbal's apt bridge (gimbal-manager-prompts/M30-apt-bridge.md,
# AB2): `gimbal-apt-bridge run <id> -- <program>` shows them an Ubuntu with
# Gimbal's stand-ins for apt-get, dpkg, dpkg-query and pkexec, so their own
# Install and Update buttons go through gimbald (one password, one rebuild,
# History) and the apps they install are marked "Updated by <name>".
#
# apps.nix puts this in the index Gimbal Manager reads
# (share/gimbal/nixpkgs-apps.json, `aptBridge`); lib/deb-app.nix wraps the
# listed programs of an imported .deb with this id.
#
# Each entry:
# - name: shown in Gimbal Manager ("Updated by ArtCraft Launcher");
# - programs: the .deb's programs that start through the bridge (others,
#   like the launcher's MCP gateway that agents start, run as they are);
# - assetUrl: where a .deb it hands over was downloaded from, recorded with
#   the app for Gimbal's own update check: {repo}, {file}, {stem} (the name
#   before the version) and {version} are filled in;
# - repos: {stem} -> {repo} where they differ.
#
# One app at a time, each on Kyle's word.
{
  artcraft-launcher = {
    name = "ArtCraft Launcher";
    programs = [ "artcraft-launcher" ];
    assetUrl = "https://github.com/storytold/{repo}/releases/download/v{version}/{file}";
    repos = { artcraft-launcher = "craft-launcher"; };
  };
}
