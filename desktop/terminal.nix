# The default terminal: Gimbal Terminal since Dec 25, 2026, for Kyle to try.
# Ghostty (mango.nix) stays beside it until Kyle is happy with the new one
# (gimbal-terminal-prompts/SCOPE.md, M6).
#
# It is one setting, the desktops' common one: the first terminal in
# xdg-terminals.list that is installed. A person's own list wins, and counts at
# once:
#
#   echo com.mitchellh.ghostty.desktop > ~/.config/xdg-terminals.list
#
# Whatever opens a terminal here asks xdg-terminal-exec: Alt+T
# (mango/default-shortcuts.conf), Noctalia's launcher for programs that need
# one ($TERMINAL), GTK apps such as Gimbal Files (GLib looks for that command
# first), "Show details" on a snapshot's notification (storage.nix) and Maya's
# setup (packages/gimbal-maya).
{ lib, ... }:
let
  # gimbal-session names an app's scope after the command it was given.
  started = [ "gimbal-terminal" "xdg-terminal-exec" ];
in
{
  programs.gimbal-terminal.enable = true;

  xdg.terminal-exec = {
    enable = true;
    settings.default = [
      "io.github.kcanady21.GimbalTerminal.desktop"
      "com.mitchellh.ghostty.desktop"
    ];
  };
  environment.sessionVariables.TERMINAL = "xdg-terminal-exec";

  # Gimbal Terminal is one process with every window's shells below it, all in
  # one scope. When the kernel ends a program for taking too much memory,
  # systemd's default is to end the rest of its scope as well: every terminal
  # would close because of one command. This way only that command ends.
  systemd.user.units = lib.listToAttrs (map
    (name: lib.nameValuePair
      "app-gimbal-${lib.replaceStrings [ "-" ] [ "\\x2d" ] name}-.scope"
      {
        overrideStrategy = "asDropin";
        text = ''
          [Scope]
          OOMPolicy=continue
        '';
      })
    started);
}
