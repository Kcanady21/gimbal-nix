# What an imported app adds to the system (lib/imported-app.nix has the why).
#
#   imported-app.py PACKAGE OUT ID LASTING    fills OUT from PACKAGE
#   imported-app.py --test                    its own checks
#
# ID is the app's folder under OUT/libexec/gimbal-apps, LASTING the path the
# installed system has that folder at.
import os
import re
import sys
from pathlib import Path

STORE = "/nix/store/"
IMAGE = re.compile(r"[^.].*\.(png|svg|svgz|xpm)", re.S)


def real_file(path):
    """The file behind PATH, when it's a file in the Nix store: a link to
    /etc/shadow would only be followed on the person's computer."""
    real = os.path.realpath(path)
    return real if real.startswith(STORE) and os.path.isfile(real) else None


def names(folder):
    try:
        return sorted(n for n in os.listdir(folder) if not n.startswith("."))
    except (FileNotFoundError, NotADirectoryError):
        return []


# --- Exec lines ----------------------------------------------------------

def split_exec(value):
    """An Exec value's first word (quoted or not) and the rest as it is."""
    value = value.strip()
    if value.startswith('"'):
        m = re.match(r'"((?:[^"\\]|\\.)*)"', value, re.S)
        if not m:
            return "", ""
        return re.sub(r"\\(.)", r"\1", m.group(1)), value[m.end():]
    m = re.match(r"\S*", value)
    return m.group(0), value[m.end():]


class Programs:
    """The app's programs, all in PACKAGE/bin, where each starts in the
    app's room."""

    def __init__(self, package, found, lasting):
        self.package, self.found, self.lasting = str(package), set(found), lasting

    def own(self, word):
        """The app's own program an Exec word names, else None."""
        for prefix in (self.package + "/bin/", "/usr/bin/", ""):
            if word.startswith(prefix):
                name = word[len(prefix):]
                return name if name in self.found else None

    def path(self, name):
        """Where the installed system has the program, whatever else is
        called the same, as an Exec word."""
        path = f"{self.lasting}/{name}"
        if re.fullmatch(r"[A-Za-z0-9_@+=:,./-]+", path):
            return path
        return '"' + re.sub(r'([\\"`$])', r"\\\1", path).replace("%", "%%") + '"'


def key_of(line):
    key, eq, value = line.partition("=")
    return (key.strip(), value.strip()) if eq else (None, None)


def menu_entry(text, programs):
    """A menu entry whose lines naming the app's own programs name them by
    their lasting path. `env NAME=value program` keeps its env."""
    out = []
    for line in text.split("\n"):
        key, value = key_of(line)
        if key in ("Exec", "TryExec"):
            before, (word, rest) = "", split_exec(value)
            if key == "Exec" and os.path.basename(word) == "env":
                m = re.match(r"(\s+[A-Za-z_][A-Za-z0-9_]*=\S*)*\s+(?=[^\s-])", rest)
                if m:
                    before = word + m.group(0)
                    word, rest = split_exec(rest[m.end():])
            name = programs.own(word)
            if name is not None:
                line = f"{key}={before}{programs.path(name)}{rest}"
        out.append(line)
    return "\n".join(out)


def starts_itself(text, programs):
    """A file the desktop starts something from without a click: the same
    text with lasting paths, or None unless every Exec starts the app's own
    program directly. `env` isn't taken here: LD_PRELOAD would act outside
    the room."""
    if "\0" in text or "\\\n" in text:
        return None
    out, starts = [], 0
    for line in text.replace("\r", "\n").split("\n"):
        key, value = key_of(line)
        if key in ("Exec", "TryExec"):
            word, rest = split_exec(value)
            name = programs.own(word)
            if name is None:
                if key == "TryExec":
                    continue
                return None
            starts += key == "Exec"
            line = f"{key}={programs.path(name)}{rest}"
        elif key is not None and key.startswith("Exec"):
            return None
        out.append(line)
    return "\n".join(out) if starts else None


def bus_service(text, programs, filename):
    """A session bus service, written anew with its name and program only
    (SystemdService= would start a unit instead), or None. The file must be
    called after the name, so the system's file for a name always wins."""
    name = exec_line = None
    for line in text.replace("\r", "\n").split("\n"):
        key, value = key_of(line)
        if key == "Name":
            if name is not None:
                return None
            name = value
        elif key == "Exec":
            if exec_line is not None:
                return None
            exec_line = value
    if not name or not exec_line or filename != f"{name}.service":
        return None
    word, rest = split_exec(exec_line)
    program = programs.own(word)
    if program is None:
        return None
    return f"[D-BUS Service]\nName={name}\nExec={programs.path(program)}{rest}\n"


# --- The folders ---------------------------------------------------------

def fill(package, out, app, lasting):
    package, out = Path(package), Path(out)
    out.mkdir(parents=True, exist_ok=True)
    left = []

    def link(rel, to=None):
        dest = out / rel
        dest.parent.mkdir(parents=True, exist_ok=True)
        dest.symlink_to(to or package / rel)

    def write(rel, text):
        dest = out / rel
        dest.parent.mkdir(parents=True, exist_ok=True)
        dest.write_text(text, encoding="utf-8", errors="surrogateescape")

    def read(rel):
        real = real_file(package / rel)
        if real is None:
            return None
        return Path(real).read_text(encoding="utf-8", errors="surrogateescape")

    # Programs, on the PATH by name and in a folder of the app's own, where
    # no other program can have the name.
    found = [n for n in names(package / "bin")
             if real_file(package / "bin" / n) and os.access(package / "bin" / n, os.X_OK)]
    for n in found:
        link(f"bin/{n}")
        link(f"libexec/gimbal-apps/{app}/{n}", package / "bin" / n)
    programs = Programs(package, found, lasting)

    for n in names(package / "share/applications"):
        rel = f"share/applications/{n}"
        text = read(rel) if n.endswith(".desktop") else None
        if text is not None:
            write(rel, menu_entry(text, programs))

    # Files that are only read. (folder, which names)
    for folder, want in (
        ("share/pixmaps", IMAGE),
        ("share/mime/packages", re.compile(r".+\.xml", re.S)),
        ("share/metainfo", re.compile(r".+\.xml", re.S)),
        ("share/appdata", re.compile(r".+\.xml", re.S)),
        *((f"share/man/{d}", re.compile(r".+", re.S))
          for d in names(package / "share/man") if re.fullmatch(r"man[0-9]", d)),
    ):
        for n in names(package / folder):
            if want.fullmatch(n) and real_file(package / folder / n):
                link(f"{folder}/{n}")

    # Icons: THEME/SIZE/CONTEXT/NAME.png, images only (a theme's own
    # index.theme and cache stay the system's).
    def icons(rel, depth):
        for n in names(package / rel):
            inner = f"{rel}/{n}"
            if IMAGE.fullmatch(n):
                if real_file(package / inner):
                    link(inner)
            elif depth and os.path.isdir(package / inner):
                icons(inner, depth - 1)
    icons("share/icons", 4)

    # What the desktop starts without a click.
    for folder, ending, make in (
        ("share/dbus-1/services", ".service", bus_service),
        ("share/thumbnailers", ".thumbnailer", lambda t, p, _: starts_itself(t, p)),
        ("etc/xdg/autostart", ".desktop", lambda t, p, _: starts_itself(t, p)),
    ):
        for n in names(package / folder):
            text = read(f"{folder}/{n}") if n.endswith(ending) else None
            new = make(text, programs, n) if text is not None else None
            if new is None:
                left.append(f"{folder}/{n} (it doesn't start one of the app's own programs)")
            else:
                write(f"{folder}/{n}", new)

    # Gimbal Manager looks for the app's own updater beside its menu entry
    # (gm-system's deb_update::app_update_file). Not a folder the system
    # links.
    for pattern in ("opt/*", "lib/*", "share/*", "opt/*/*"):
        updates = [p for p in sorted(package.glob(f"{pattern}/resources/app-update.yml"))
                   if real_file(p)]
        if updates:
            link(f"opt/{app}/resources/app-update.yml", updates[0])
            break

    # For the build log: what the package has that the system doesn't get.
    taken = {"share/applications", "share/icons", "share/pixmaps", "share/mime",
             "share/metainfo", "share/appdata", "share/man", "share/thumbnailers",
             "share/dbus-1", "share/dbus-1/services", "etc/xdg", "etc/xdg/autostart"}
    for top in ("share", "share/dbus-1", "etc", "etc/xdg", "lib"):
        for n in names(package / top):
            if f"{top}/{n}" not in taken:
                left.append(f"{top}/{n}")
    for rel in left:
        print(f"imported-app: {app}: stays in the app's own package: {rel}")


# --- Its own checks ------------------------------------------------------

def test():
    p = Programs("/nix/store/x-app", ["app", "htop", "my app"], "/sw/app")

    def same(got, want):
        assert got == want, f"\n got: {got!r}\nwant: {want!r}"

    # Menu entries.
    m = lambda t: menu_entry(t, p)
    same(m("Exec=app --new %U\nTryExec=app"), "Exec=/sw/app/app --new %U\nTryExec=/sw/app/app")
    same(m("Exec=/nix/store/x-app/bin/htop"), "Exec=/sw/app/htop")
    same(m("Exec=/usr/bin/htop -d 5"), "Exec=/sw/app/htop -d 5")
    same(m('Exec="my app" %F'), 'Exec="/sw/app/my app" %F')
    same(m("Exec=env A=1 B=2 app %U"), "Exec=env A=1 B=2 /sw/app/app %U")
    same(m("Exec=env -u A app"), "Exec=env -u A app")
    same(m("Exec=xdg-open https://x\nName=app"), "Exec=xdg-open https://x\nName=app")
    same(m('Exec=app "claude://new?a=b&c=d"'), 'Exec=/sw/app/app "claude://new?a=b&c=d"')

    # Autostart entries and thumbnailers.
    s = lambda t: starts_itself(t, p)
    same(s("[Desktop Entry]\nExec=/usr/bin/app --bg\n"), "[Desktop Entry]\nExec=/sw/app/app --bg\n")
    same(s("Exec=app\nTryExec=other"), "Exec=/sw/app/app")
    for bad in ("Exec=sh -c app", "Exec=env LD_PRELOAD=/x app", "Exec=app\nExec=evil",
                "Exec=app\n Exec = evil", "Name=x", "X=\\\nExec=app", "Exec=app\rExec=evil",
                "Exec=/opt/x/app", "ExecStart=evil\nExec=app", "Exec=", "Exec=../bin/app",
                'Exec="app'):
        same(s(bad), None)

    # Session bus services.
    b = lambda t, f="a.b.service": bus_service(t, p, f)
    same(b("[D-BUS Service]\nName=a.b\nExec=/usr/bin/app --bus\nSystemdService=x.service"),
         "[D-BUS Service]\nName=a.b\nExec=/sw/app/app --bus\n")
    same(b("Name=org.freedesktop.secrets\nExec=app"), None)
    same(b("Name=a.b\nExec=/bin/sh -c evil"), None)
    same(b("Name=a.b\nExec=app\nExec=evil"), None)
    print("imported-app.py: ok")


if __name__ == "__main__":
    if sys.argv[1:] == ["--test"]:
        test()
    else:
        fill(*sys.argv[1:])
