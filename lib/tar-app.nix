# Turns one apps.json `tars` entry (a tar archive imported by Gimbal Manager
# through gimbald) into a package (gimbal-manager-prompts/M52-apps-from-a-tar.md,
# T4, T5).
#
# The tar is already in the Nix store: gimbald added it with
# `nix-store --add-fixed sha256` under `app.file` and keeps it with a GC
# root, so `src` below finds it by name and hash without downloading.
#
# gimbald never opens the tar (T4): unpacking happens only here inside the
# Nix sandbox. The unpacked tree goes under $out/opt/<id>/, a desktop entry
# and icon (when `app.menu` is present) go under $out/share/, and then
# lib/prebuilt-app.nix does the same patching, FHS fallback, wrappers and room
# as lib/deb-app.nix.
{ lib, pkgs, stdenv, autoPatchelfHook, makeWrapper
, wrapGAppsHook3, buildFHSEnv, appimageTools, writeShellScript, xdg-utils
, gnutar, gzip, xz, bzip2, zstd, python3 }:
app:
let
  prebuilt = import ./prebuilt-app.nix {
    inherit lib pkgs stdenv autoPatchelfHook makeWrapper
      wrapGAppsHook3 buildFHSEnv appimageTools writeShellScript xdg-utils;
  };

  relOk = p:
    builtins.isString p
    && p != ""
    && !(lib.hasPrefix "/" p)
    && !(builtins.elem ".." (lib.splitString "/" p))
    && !(lib.hasInfix "\n" p)
    && !(lib.hasInfix "\r" p)
    && !(lib.hasInfix "\t" p);

  idOk = builtins.match "[A-Za-z0-9][A-Za-z0-9._+-]*" (app.id or "") != null;
  progOk = relOk (app.program or "");
  menu = app.menu or null;
  desktopName =
    if menu != null && (menu.desktopName or "") != ""
    then menu.desktopName
    else "${app.id}.desktop";
  desktopNameOk = builtins.match "[A-Za-z0-9][A-Za-z0-9._+-]*\\.desktop" desktopName != null;
  desktopSrc = if menu != null then (menu.desktop or "") else "";
  desktopSrcOk = desktopSrc == "" || relOk desktopSrc;
  iconPath = if menu != null then (menu.icon or "") else "";
  iconAsar = if menu != null then (menu.iconAsar or "") else "";
  iconOk = (iconPath == "" || relOk iconPath) && (iconAsar == "" || relOk iconAsar);
  # Command-line name for $out/bin/<binName>.
  binName =
    let
      base = builtins.baseNameOf (app.program or app.id);
      clean = lib.removeSuffix ".sh" base;
    in
    if builtins.match "[A-Za-z0-9][A-Za-z0-9._+-]*" clean != null then clean else app.id;

  checked =
    if !idOk then throw "apps.json: tar app ${app.id or "?"} has an invalid id"
    else if !progOk then throw "apps.json: tar app ${app.id}: invalid program path"
    else if menu != null && !desktopNameOk then throw "apps.json: tar app ${app.id}: invalid desktopName"
    else if menu != null && !desktopSrcOk then throw "apps.json: tar app ${app.id}: invalid desktop path"
    else if menu != null && !iconOk then throw "apps.json: tar app ${app.id}: invalid icon path"
    else app;

  # A fixed-output derivation for the stored tar file, matching deb-app.nix.
  src = stdenv.mkDerivation {
    name = checked.file;
    outputHashMode = "flat";
    outputHashAlgo = "sha256";
    outputHash = checked.sha256;
    preferLocalBuild = true;
    allowSubstitutes = false;
    dontUnpack = true;
    buildCommand = ''
      echo "${checked.file} (${checked.id} ${checked.version}) isn't in the Nix store. It was imported with Gimbal Manager; install it again from its tar file." >&2
      exit 1
    '';
  };

  # Unpack safely in the build sandbox, dropping Chromium's setuid
  # chrome-sandbox (same policy as deb-app.nix). Single top-level folders
  # (including ./foo) are unwrapped so `program` is always relative to the
  # app's own root.
  unpack = ''
    mkdir -p .tar-raw
    tar -xf "$src" -C .tar-raw --no-same-owner --exclude='*/chrome-sandbox' --exclude='chrome-sandbox'
    # Strip any lone top-level folder (skipping `.`).
    entries=()
    while IFS= read -r -d "" e; do
      entries+=("$e")
    done < <(find .tar-raw -mindepth 1 -maxdepth 1 -print0)
    if [ ''${#entries[@]} -eq 1 ] && [ -d "''${entries[0]}" ] && [ ! -L "''${entries[0]}" ]; then
      appSrc="''${entries[0]}"
    else
      appSrc=".tar-raw"
    fi
    prog="$appSrc/${checked.program}"
    if [ ! -e "$prog" ]; then
      echo "tar-app: named program ${checked.program} isn't in ${checked.file}" >&2
      exit 1
    fi
    mkdir -p .tar-app
    cp -a "$appSrc/." .tar-app/
    chmod -R u+w .tar-app || true
  '';

  # Small bounded ASAR extractor (header length, JSON index, checked offset)
  # used only when `menu.iconAsar` is set (e.g. Antigravity's resources/app.asar).
  extractAsarIcon = lib.optionalString (menu != null && iconAsar != "" && iconPath != "") ''
    asarFile="$appDir"/${lib.escapeShellArg iconAsar}
    iconDest=".tar-icon.$(basename ${lib.escapeShellArg iconPath})"
    ${python3}/bin/python3 - "$asarFile" ${lib.escapeShellArg iconPath} "$iconDest" <<'PY'
    import json, struct, sys

    asar_path, wanted, dest = sys.argv[1], sys.argv[2], sys.argv[3]
    parts = [p for p in wanted.replace("\\", "/").split("/") if p and p != "."]
    if not parts or ".." in parts:
        raise SystemExit(f"tar-app: invalid asar icon path: {wanted}")
    with open(asar_path, "rb") as f:
        hdr = f.read(16)
        if len(hdr) < 16:
            raise SystemExit("tar-app: truncated asar header")
        _, json_outer, _, json_len = struct.unpack("<4I", hdr)
        if json_len == 0 or json_len > 16 * 1024 * 1024 or json_outer < json_len:
            raise SystemExit("tar-app: invalid asar header sizes")
        index = json.loads(f.read(json_len).decode("utf-8"))
        node = index
        for p in parts:
            files = node.get("files")
            if not isinstance(files, dict) or p not in files:
                raise SystemExit(f"tar-app: {wanted} not found in asar")
            node = files[p]
        size = int(node.get("size", -1))
        offset = int(node.get("offset", -1))
        if size < 0 or size > 16 * 1024 * 1024 or offset < 0:
            raise SystemExit(f"tar-app: invalid asar entry bounds for {wanted}")
        f.seek(8 + json_outer + offset)
        data = f.read(size)
        if len(data) != size:
            raise SystemExit(f"tar-app: truncated asar entry {wanted}")
    with open(dest, "wb") as out:
        out.write(data)
    PY
  '';

  installIcon = lib.optionalString (menu != null && iconPath != "") ''
    iconSrc=${if iconAsar != "" then "\".tar-icon.$(basename ${lib.escapeShellArg iconPath})\"" else "\"$appDir\"/${lib.escapeShellArg iconPath}"}
    if [ -f "$iconSrc" ]; then
      case "$iconSrc" in
        *.svg|*.SVG)
          mkdir -p "$out/share/icons/hicolor/scalable/apps"
          cp "$iconSrc" "$out/share/icons/hicolor/scalable/apps/${checked.id}.svg"
          ;;
        *.xpm|*.XPM)
          mkdir -p "$out/share/icons/hicolor/32x32/apps"
          cp "$iconSrc" "$out/share/icons/hicolor/32x32/apps/${checked.id}.xpm"
          ;;
        *.png|*.PNG)
          b=$(od -An -tu1 -j16 -N8 "$iconSrc" || true)
          set -- $b
          placed=no
          if [ $# -eq 8 ]; then
            w=$(( ($1 << 24) + ($2 << 16) + ($3 << 8) + $4 ))
            h=$(( ($5 << 24) + ($6 << 16) + ($7 << 8) + $8 ))
            if [ "$w" -eq "$h" ]; then
              case " 16 22 24 32 48 64 96 128 192 256 512 " in
                *" $w "*)
                  mkdir -p "$out/share/icons/hicolor/''${w}x''${w}/apps"
                  cp "$iconSrc" "$out/share/icons/hicolor/''${w}x''${w}/apps/${checked.id}.png"
                  placed=yes
                  ;;
              esac
            fi
          fi
          if [ "$placed" = no ]; then
            mkdir -p "$out/share/pixmaps"
            cp "$iconSrc" "$out/share/pixmaps/${checked.id}.png"
          fi
          ;;
      esac
    fi
  '';

  installDesktop = lib.optionalString (menu != null) ''
    mkdir -p "$out/share/applications"
    desktopOut="$out/share/applications/${desktopName}"
    ${if desktopSrc != "" then ''
      srcDesktop="$appDir"/${lib.escapeShellArg desktopSrc}
      if [ -f "$srcDesktop" ]; then
        cp "$srcDesktop" "$desktopOut"
        chmod u+w "$desktopOut"
        # Rewrite the first Exec= token to /opt/${checked.id}/${checked.program}
        # so prebuilt-app.nix's desktopFix creates the wrapper and rewrites it
        # to the bare wrapper name. Keep any arguments (%U, etc.).
        ${python3}/bin/python3 - "$desktopOut" ${lib.escapeShellArg "/opt/${checked.id}/${checked.program}"} ${lib.escapeShellArg checked.id} ${lib.escapeShellArg (if iconPath != "" then checked.id else "")} ${lib.escapeShellArg (menu.name or checked.name)} <<'PY'
        import re, sys

        path, prog, app_id, icon, name = sys.argv[1:6]
        text = open(path, "r", encoding="utf-8", errors="replace").read()
        in_entry = False
        lines = []
        saw_icon = False
        for line in text.splitlines():
            s = line.strip()
            if s.startswith("["):
                if in_entry and icon and not saw_icon:
                    lines.append(f"Icon={icon}")
                in_entry = (s == "[Desktop Entry]")
                lines.append(line)
                continue
            if in_entry and line.startswith("Exec="):
                rest = line[5:]
                m = re.match(r'\s*("(?:[^"\\]|\\.)*"|\S+)(.*)', rest)
                tail = m.group(2) if m else ""
                qprog = f'"{prog}"' if " " in prog else prog
                lines.append(f"Exec={qprog}{tail}")
                continue
            if in_entry and line.startswith("TryExec="):
                continue
            if in_entry and line.startswith("Path="):
                continue
            if in_entry and line.startswith("Icon=") and icon:
                lines.append(f"Icon={icon}")
                saw_icon = True
                continue
            if in_entry and line.startswith("Name=") and name:
                lines.append(f"Name={name}")
                continue
            if not in_entry and line.startswith("Exec="):
                rest = line[5:]
                m = re.match(r'\s*("(?:[^"\\]|\\.)*"|\S+)(.*)', rest)
                tail = m.group(2) if m else ""
                qprog = f'"{prog}"' if " " in prog else prog
                lines.append(f"Exec={qprog}{tail}")
                continue
            lines.append(line)
        if in_entry and icon and not saw_icon:
            lines.append(f"Icon={icon}")
        open(path, "w", encoding="utf-8").write("\n".join(lines) + "\n")
        PY
      fi
    '' else ''
      cat > "$desktopOut" <<DESKTOP
      [Desktop Entry]
      Type=Application
      Name=${menu.name or checked.name}
      ${lib.optionalString ((checked.summary or "") != "") "Comment=${checked.summary}"}
      Exec=${if lib.hasInfix " " checked.program then "\"/opt/${checked.id}/${checked.program}\"" else "/opt/${checked.id}/${checked.program}"} %U
      ${lib.optionalString (iconPath != "") "Icon=${checked.id}"}
      Terminal=false
      Categories=Utility;
      DESKTOP
    ''}
  '';

  layout = ''
    appDir="$out/opt/${checked.id}"
    mkdir -p "$appDir" "$out/bin"
    cp -a .tar-app/. "$appDir/"
    chmod -R u+w "$appDir" || true
    # Make sure the named program is executable and linked into $out/bin.
    progFile="$appDir"/${lib.escapeShellArg checked.program}
    if [ -f "$progFile" ]; then
      chmod u+x "$progFile" || true
    fi
    ln -s "$progFile" "$out/bin/${binName}"
    ${extractAsarIcon}
    ${installIcon}
    ${installDesktop}
  '';

  extraEnv = lib.optionalString (menu != null && (menu.electron or false))
    "--set-default NIXOS_OZONE_WL 1 --set-default ELECTRON_OZONE_PLATFORM_HINT auto";
in
prebuilt {
  app = checked;
  inherit src unpack layout extraEnv;
  unpackNativeBuildInputs = [ gnutar gzip xz bzip2 zstd python3 ];
  sourceLabel = "tar-app";
}
