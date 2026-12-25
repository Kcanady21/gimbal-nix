# Does a new Mesa still load in the programs Gimbal OS runs? Run with
#   nix build .#checks.x86_64-linux.rolling-mesa
#
# Mesa comes from unstable, but most programs that open its drivers are
# 26.11's: Mango, the stable apps, Steam's 32-bit side. By then they have
# 26.11's own C, C++, libdrm and X libraries loaded, and a driver has to make
# do with those. When unstable's libraries run ahead (a new glibc or GCC), a
# driver asks for something they don't have and doesn't load at all: with the
# Mesa of Dec 24, 2026 (26.3.2), NixOS 26.05's and 25.11's programs lost 16 of
# the 93 libraries, the AMD Vulkan driver among them ("version `GLIBC_2.44'
# not found"), so games had no graphics card.
#
# So: every driver library, 64-bit and 32-bit, and the Intel video drivers
# (desktop/video.nix), opened by 26.11's loader with 26.11's copy of each
# library it links to loaded first, and every symbol looked up. No graphics
# card is needed, and it takes seconds. What only a card shows (wrong
# colours, artifacts) it can't see. rolling-mesa-login (flake.nix) starts
# the whole desktop with the new Mesa besides.
#
# The weekly update holds Mesa back when a rolling-mesa* check fails
# (checks/os-weekly/run.sh). Every failure prints a line starting "FAIL:",
# which its report quotes.
{ pkgs, rolling }:
let
  inherit (pkgs) lib;
  # What a program may have loaded from its own release before it opens a
  # driver: everything Mesa links to but LLVM and its own parts.
  own = p: lib.concatMapStringsSep " " (l: "${lib.getLib l}/lib") [
    p.glibc
    p.stdenv.cc.cc
    p.libdrm
    p.libgbm
    p.libdisplay-info
    p.libpciaccess
    p.wayland
    p.systemdLibs
    p.elfutils
    p.expat
    p.libffi
    p.libxml2
    p.lm_sensors
    p.zlib
    p.zstd
    p.bzip2
    p.xz
    p.libx11
    p.libxcb
    p.libxau
    p.libxdmcp
    p.libxext
    p.libxfixes
    p.libxshmfence
    p.libxcb-keysyms
  ];
  p32 = pkgs.pkgsi686Linux;
in
pkgs.runCommandCC "rolling-mesa" { } ''
  # try WHAT LOADER "OWN FOLDERS" PACKAGE...
  try() {
    local what=$1 loader=$2 own=$3 count=0 bad=0 first="" driver name folder loaded out
    shift 3
    while read -r driver; do
      count=$((count + 1))
      loaded=""
      for name in $("$loader" --list "$driver" 2>/dev/null | awk '{ print $1 }' | sort -u); do
        for folder in $own; do
          if [ -e "$folder/$name" ]; then loaded+=":$folder/$name"; break; fi
        done
      done
      # LD_WARN and LD_BIND_NOW: name every symbol that isn't there (ldd -r).
      out=$(LD_WARN=yes LD_BIND_NOW=yes "$loader" --preload "''${loaded#:}" --list "$driver" 2>&1) || true
      if grep -qE 'not found|undefined symbol|symbol lookup error|cannot open|error while loading' <<<"$out"; then
        bad=$((bad + 1))
        out=$(grep -m1 -E 'not found|undefined symbol|symbol lookup error|cannot open|error while loading' <<<"$out")
        out=$(sed -E 's#/nix/store/[a-z0-9]{32}-##g; s/^[^:]*: //' <<<"$out")
        echo "  $(basename "$driver"): $out"
        [ -n "$first" ] || first="$(basename "$driver"): $out"
      elif ! grep -qF "''${own%% *}/libc.so.6" <<<"$out"; then
        echo "FAIL: this check didn't use NixOS ${lib.trivial.release}'s own libraries for $(basename "$driver")"
        exit 1
      fi
    done < <(find -L "$@" -name '*.so*' -type f | sort -u)
    echo "$what: $((count - bad)) of $count load"
    result="$bad of $count $what don't load in NixOS ${lib.trivial.release}'s programs ($first)"
    [ "$count" -gt 0 ] && [ "$bad" -eq 0 ]
  }

  # First that this check would notice: a driver that wants a newer libm.
  mkdir -p newer/lib wants/lib
  echo 'GLIBC_9.99 { global: from_the_future; };' > versions
  echo 'int from_the_future(void) { return 0; }' > newer.c
  echo 'int from_the_future(void); int driver(void) { return from_the_future(); }' > wants.c
  $CC -shared -fPIC newer.c -Wl,--version-script=versions,-soname,libm.so.6 -o newer/lib/libm.so.6
  $CC -shared -fPIC wants.c -Lnewer/lib -l:libm.so.6 -o wants/lib/libwants.so
  if try "made-up drivers" ${pkgs.glibc}/lib/ld-linux-x86-64.so.2 "${own pkgs}" "$PWD/wants"; then
    echo "FAIL: this check no longer notices a driver that needs a newer library"
    exit 1
  fi

  failed=()
  try "64-bit graphics driver libraries" ${pkgs.glibc}/lib/ld-linux-x86-64.so.2 "${own pkgs}" \
    ${rolling.mesa}/lib || failed+=("$result")
  try "32-bit graphics driver libraries" ${p32.glibc}/lib/ld-linux.so.2 "${own p32}" \
    ${rolling.pkgsi686Linux.mesa}/lib || failed+=("$result")
  try "Intel video driver libraries" ${pkgs.glibc}/lib/ld-linux-x86-64.so.2 "${own pkgs}" \
    ${rolling.intel-media-driver}/lib/dri ${rolling.intel-vaapi-driver}/lib/dri || failed+=("$result")
  if [ ''${#failed[@]} -gt 0 ]; then
    printf 'FAIL: %s\n' "$(printf '%s; ' "''${failed[@]}" | sed 's/; $//')"
    exit 1
  fi
  touch $out
''
