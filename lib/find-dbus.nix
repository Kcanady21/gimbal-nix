# libdbus for an app that looks for it only while it runs. Rust apps that
# use the `rfd` library for their file dialogs do: without libdbus in reach
# their Choose button does nothing and says nothing. A project's own recipe
# easily leaves it out, because it works where libdbus is in /usr/lib
# (PengVIn, Dec 21, 2026).
#
# `add { package, dbusLib }`: shell for an install phase, run once $out/bin
# links to `package`'s programs and before lib/room.nix wraps them. When a
# program or library of the package names libdbus-1.so without being linked
# to it, the package's programs start with `dbusLib` at the end of
# LD_LIBRARY_PATH; the folders the app sets itself come first. Any other
# package stays as it is.
# `dbusLib` must come from the package set the app was built from: a newer
# one can need a newer C library than the app's. Null: nothing is done.
{ lib, stdenv, patchelf }:
{
  add = { package, dbusLib }: lib.optionalString (dbusLib != null) ''
    findsDbus() {
      local file
      while read -r file; do
        ${patchelf}/bin/patchelf --print-needed "$file" 2>/dev/null > needed.txt || continue
        grep -q '^libdbus-1\.so' needed.txt || return 0
      done < <(grep -RlF libdbus-1.so ${package}/ 2>/dev/null)
      return 1
    }
    if [ -d "$out/bin" ] && findsDbus; then
      for program in "$out"/bin/*; do
        [ -L "$program" ] && [ -f "$program" ] && [ -x "$program" ] || continue
        real=$(readlink "$program")
        case "$real" in /*) ;; *) continue ;; esac
        rm "$program"
        cat > "$program" <<WRAP
    #!${stdenv.shell}
    export LD_LIBRARY_PATH="\''${LD_LIBRARY_PATH:+\$LD_LIBRARY_PATH:}${dbusLib}/lib"
    exec "$real" "\$@"
    WRAP
        chmod +x "$program"
      done
    fi
    rm -f needed.txt
  '';
}
