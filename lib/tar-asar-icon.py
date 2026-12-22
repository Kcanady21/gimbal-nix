"""Bounded Electron ASAR single-file extractor for lib/tar-app.nix."""

import json
import struct
import sys

MAX_BYTES = 16 * 1024 * 1024


def main() -> None:
    if len(sys.argv) != 4:
        raise SystemExit("usage: tar-asar-icon.py ASAR PATH DEST")
    asar_path, wanted, dest = sys.argv[1], sys.argv[2], sys.argv[3]
    parts = [p for p in wanted.replace("\\", "/").split("/") if p and p != "."]
    if not parts or ".." in parts:
        raise SystemExit(f"tar-app: invalid asar icon path: {wanted}")
    with open(asar_path, "rb") as f:
        hdr = f.read(16)
        if len(hdr) < 16:
            raise SystemExit("tar-app: truncated asar header")
        _, json_outer, _, json_len = struct.unpack("<4I", hdr)
        if json_len == 0 or json_len > MAX_BYTES or json_outer < json_len:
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
        if size < 0 or size > MAX_BYTES or offset < 0:
            raise SystemExit(f"tar-app: invalid asar entry bounds for {wanted}")
        f.seek(8 + json_outer + offset)
        data = f.read(size)
        if len(data) != size:
            raise SystemExit(f"tar-app: truncated asar entry {wanted}")
    with open(dest, "wb") as out:
        out.write(data)


if __name__ == "__main__":
    main()
