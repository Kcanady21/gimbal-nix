"""Rewrite a shipped .desktop entry for lib/tar-app.nix.

Points Exec= at the safe bare launcher name in $out/bin (so spaces or special
characters in the program path never break Exec=), drops TryExec= and Path=,
sets Icon= when an icon was installed, and sets Name= with desktop escaping.
"""

import re
import sys


def desktop_escape(value: str) -> str:
    cleaned = value.replace("\r", "").replace("\n", " ").replace("\0", "")
    return cleaned.replace("\\", "\\\\")


def rewrite_exec(rest: str, launcher: str) -> str:
    m = re.match(r'\s*("(?:[^"\\]|\\.)*"|\S+)(.*)', rest)
    tail = m.group(2) if m else ""
    return f"Exec={launcher}{tail}"


def main() -> None:
    if len(sys.argv) != 5:
        raise SystemExit("usage: tar-desktop.py DESKTOP LAUNCHER ICON NAME")
    path, launcher, icon, name = sys.argv[1:5]
    with open(path, "r", encoding="utf-8", errors="replace") as f:
        text = f.read()
    in_entry = False
    saw_icon = False
    lines = []
    for line in text.splitlines():
        s = line.strip()
        if s.startswith("["):
            if in_entry and icon and not saw_icon:
                lines.append(f"Icon={icon}")
            in_entry = s == "[Desktop Entry]"
            lines.append(line)
            continue
        if line.startswith("Exec="):
            lines.append(rewrite_exec(line[5:], launcher))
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
            lines.append(f"Name={desktop_escape(name)}")
            continue
        lines.append(line)
    if in_entry and icon and not saw_icon:
        lines.append(f"Icon={icon}")
    with open(path, "w", encoding="utf-8") as f:
        f.write("\n".join(lines) + "\n")


if __name__ == "__main__":
    main()
