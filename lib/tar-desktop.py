"""Rewrite a shipped .desktop entry for lib/tar-app.nix.

Points Exec= at the safe bare launcher name in $out/bin (so spaces or special
characters in the program path never break Exec=), drops TryExec= and Path=,
sets Icon= when an icon was installed, and sets Name= with desktop escaping.

`tar-desktop.py --test` checks the Exec= rules.
"""

import re
import sys

WORD = re.compile(r'\s*("(?:[^"\\]|\\.)*"|\S+)')
SETTING = re.compile(r'"?[A-Za-z_][A-Za-z0-9_]*=')
FIELD_CODE = re.compile(r"(?<!%)%[fFuU]")


def desktop_escape(value: str) -> str:
    cleaned = value.replace("\r", "").replace("\n", " ").replace("\0", "")
    return cleaned.replace("\\", "\\\\")


def base_name(word: str) -> str:
    return word.strip('"').rsplit("/", 1)[-1]


def rewrite_exec(value: str, launcher: str, program: str) -> str:
    """The new value of an Exec= line.

    The line keeps its arguments, and `env NAME=value` in front, only when it
    starts the program itself. Through a shell or another program the
    arguments aren't the app's, so just the file or link placeholder stays
    (M52 r2 G9). gm_core::tarapp::exec_program_name reads the same lines.
    """
    m = WORD.match(value)
    env = ""
    if m and base_name(m.group(1)) == "env":
        env = "env "
        m = WORD.match(value, m.end())
        while m and SETTING.match(m.group(1)):
            env += m.group(1) + " "
            m = WORD.match(value, m.end())
    names = {program, program.removesuffix(".sh"), launcher}
    if m and base_name(m.group(1)) in names:
        return f"{env}{launcher}{value[m.end():]}"
    code = FIELD_CODE.search(value)
    return f"{launcher} {code.group(0)}" if code else launcher


def rewrite(text: str, launcher: str, program: str, icon: str, name: str) -> str:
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
        key, eq, value = line.partition("=")
        key = key.strip() if eq else ""
        if key == "Exec":
            lines.append(f"Exec={rewrite_exec(value.strip(), launcher, program)}")
            continue
        if in_entry and key in ("TryExec", "Path"):
            continue
        if in_entry and key == "Icon" and icon:
            lines.append(f"Icon={icon}")
            saw_icon = True
            continue
        if in_entry and key == "Name" and name:
            lines.append(f"Name={desktop_escape(name)}")
            continue
        lines.append(line)
    if in_entry and icon and not saw_icon:
        lines.append(f"Icon={icon}")
    return "\n".join(lines) + "\n"


def test() -> None:
    for value, program, want in [
        ("demo %U", "demo", "run %U"),
        ("/opt/old/demo --flag %f", "demo", "run --flag %f"),
        ('"/opt/e/My Demo" --flag %U', "My Demo", "run --flag %U"),
        ("demo.sh %U", "demo.sh", "run %U"),
        ("run --new", "x", "run --new"),
        ("env FOO=1 demo %U", "demo", "env FOO=1 run %U"),
        ("/usr/bin/env A=1 B=2 /opt/demo --x", "demo", "env A=1 B=2 run --x"),
        ('env "A=b c" demo %u', "demo", 'env "A=b c" run %u'),
        ("env demo", "demo", "env run"),
        ("env -u X demo %U", "demo", "run %U"),
        ("env A=1", "demo", "run"),
        ("sh -c 'exec demo \"$@\"' x %U", "demo", "run %U"),
        ("bash -c demo", "demo", "run"),
        ("other --server 50%% %F", "demo", "run %F"),
        ("", "demo", "run"),
    ]:
        got = rewrite_exec(value, "run", program)
        assert got == want, f"{value!r}: got {got!r}, want {want!r}"
    text = "[Desktop Entry]\nName = Old\nExec = demo %U\nTryExec=demo\nPath=/x\n"
    got = rewrite(text, "run", "demo", "ic", "New")
    assert got == "[Desktop Entry]\nName=New\nExec=run %U\nIcon=ic\n", got


def main() -> None:
    if sys.argv[1:] == ["--test"]:
        test()
        return
    if len(sys.argv) != 6:
        raise SystemExit("usage: tar-desktop.py DESKTOP LAUNCHER PROGRAM ICON NAME")
    path, launcher, program, icon, name = sys.argv[1:6]
    with open(path, "r", encoding="utf-8", errors="replace") as f:
        text = f.read()
    with open(path, "w", encoding="utf-8") as f:
        f.write(rewrite(text, launcher, program, icon, name))


if __name__ == "__main__":
    main()
