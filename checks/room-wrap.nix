# M51 Part A: lib/room.nix, which makes a downloaded app start in its room.
#   nix build .#checks.x86_64-linux.room-wrap
#
# A small package with a program, a link to one outside bin/ and a link
# beside it, wrapped, then run here, where there's no gimbal-room: each
# starts plainly, with its arguments as they were. The scripts name
# gimbal-room and the app's id, and a bridged program is left alone.
{ pkgs, lib }:
let
  demo = pkgs.runCommandLocal "room-wrap-demo" { } ''
    mkdir -p "$out/bin" "$out/opt/demo"
    printf '#!${pkgs.runtimeShell}\necho "main:$#:$1"\n' > "$out/bin/demo"
    printf '#!${pkgs.runtimeShell}\necho "opt:$1"\n' > "$out/opt/demo/tool"
    printf '#!${pkgs.runtimeShell}\necho bridged\n' > "$out/bin/launcher"
    echo data > "$out/bin/notes.txt"
    chmod +x "$out"/bin/demo "$out"/bin/launcher "$out"/opt/demo/tool
    ln -s ../opt/demo/tool "$out/bin/tool"
    ln -s demo "$out/bin/demo-link"
    ${(import ../lib/room.nix { inherit (pkgs) lib stdenv; }).wrap { id = "demo-app"; bridge = [ "launcher" ]; }}
  '';
in
pkgs.runCommandLocal "room-wrap.txt" { } ''
  fail() { echo "FAIL: $1" >&2; exit 1; }
  [ "$(${demo}/bin/demo "a b" c)" = "main:2:a b" ] || fail "the program doesn't start plainly"
  [ "$(${demo}/bin/tool x)" = "opt:x" ] || fail "a link out of bin/ is broken"
  [ "$(${demo}/bin/demo-link y)" = "main:1:y" ] || fail "a link inside bin/ is broken"
  for p in demo tool demo-link; do
    grep -qF "\"\$room\" run demo-app -- \"${demo}/libexec/gimbal-room/$p\" \"\$@\"" ${demo}/bin/$p || fail "$p doesn't start in its room"
  done
  grep -q gimbal-room ${demo}/bin/launcher && fail "a bridged program was wrapped twice"
  [ "$(cat ${demo}/bin/notes.txt)" = data ] || fail "a file that isn't a program changed"
  echo "ok: programs start in their room, or plainly without gimbal-room" > $out
''
