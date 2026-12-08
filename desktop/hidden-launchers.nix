# Handoff 14 (FC1): launchers nobody asked for on a fresh install. The
# programs stay (htop in a terminal; Disk Usage Analyzer for Gimbal Files'
# "Disk Usage"; CUPS itself), only their entries leave the app launcher.
# Settings → Printers (M13) replaces CUPS's web page ("Manage Printing").
#
# One high-priority package holds a copy of each .desktop file with
# NoDisplay=true (Noctalia's launcher honours it; Handoff 14 step 0). The
# copy is read from the package at build time, so Exec, MimeType and the
# rest stay as the package has them, and a renamed file fails the build
# instead of silently showing again.
{ config, lib, pkgs, ... }:
let
  hide =
    [
      { package = pkgs.htop; file = "htop.desktop"; }
      # desktop/apps.nix installs it for Gimbal Files.
      { package = pkgs.baobab; file = "org.gnome.baobab.desktop"; }
    ]
    ++ lib.optional config.services.printing.enable
      { package = config.services.printing.package; file = "cups.desktop"; };
  hidden = pkgs.runCommand "gimbal-hidden-launchers" { } (''
    mkdir -p $out/share/applications
  '' + lib.concatMapStrings (h: ''
    sed -e '/^NoDisplay=/d' -e '/^\[Desktop Entry\]/a NoDisplay=true' \
      ${h.package}/share/applications/${h.file} > $out/share/applications/${h.file}
    grep -q '^NoDisplay=true$' $out/share/applications/${h.file}
  '') hide);
in
{
  environment.systemPackages = [ (lib.hiPrio hidden) ];
}
