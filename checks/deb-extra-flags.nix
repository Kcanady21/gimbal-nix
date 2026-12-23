# M54 D: lib/deb-extra-flags.nix's options reach the program as they are.
#   nix build .#checks.x86_64-linux.deb-extra-flags
#
# A small .deb named like Vibe, whose program prints its arguments, built
# through `lib.trialApp` as an imported one is, then run here, where there's
# no gimbal-room. The first try passed the option with its quotes on, which
# Electron ignores without a word (Dec 23, 2026).
{ pkgs, lib, trialApp }:
let
  file = "vibe-args_1.0_amd64.deb";
  raw = ./fixtures/deb + "/${file}";
  sha256 = builtins.hashFile "sha256" raw;
  imported = builtins.path { path = raw; name = file; recursive = false; inherit sha256; };
  build = id: builtins.seq "${imported}" (trialApp {
    kind = "deb";
    app = { inherit id file sha256; version = "1.0"; mode = "patch"; depends = [ ]; };
  });
  flags = import ../lib/deb-extra-flags.nix;
  vibe = build "vibe";
  other = build "some-other-app";
in
pkgs.runCommandLocal "deb-extra-flags.txt" { } ''
  fail() { echo "FAIL: $1" >&2; exit 1; }
  got=$(${vibe}/bin/le-chat-desktop --mine "a b")
  want='${lib.concatMapStrings (f: "<${f}>") flags.vibe}<--mine><a b>'
  [ "$got" = "$want" ] || fail "vibe got $got, not $want"
  got=$(${other}/bin/le-chat-desktop --mine)
  [ "$got" = "<--mine>" ] || fail "an app without options got $got"
  echo "ok: the options reach the program whole, before the person's own" > $out
''
