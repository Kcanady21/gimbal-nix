#!/usr/bin/env python3
"""HANDOFF-21 T5: "Core desktop packages behind their developer's release",
a section of the weekly report (checks/os-weekly/run.sh).

    behind.py VERSIONS.json [--docker VERSIONS.txt] [--pins PIN.json ...] [--today YYYY-MM-DD]

VERSIONS.json is watch-versions.nix's output: watch.nix's list with each
package's version on 26.11 (stable), unstable and in Gimbal OS. For each
package this asks Repology for the developer's newest release (about one
request a second), and for anything Gimbal is behind on, reads the notes
of the releases in between for "security" or a CVE, where the project
keeps them (watch.nix: GitHub or GitLab releases, or a changelog page).

--docker: the rolling-docker check's docker/versions.txt, the containerd
and runc Docker actually brings (its package pins its own).

--pins: tools Gimbal pins outside nixpkgs (AI8c: packages/firecrawl/pin.json,
{name, version, github, pinned, how}); each is compared with its GitHub
repository's newest tag. Moving a pin is a gimbal-nix change by hand.

Prints Markdown. Never fails the weekly update: what can't be read says so,
and is counted: "couldn't check" is never a zero (HANDOFF-27; Repology drops
this computer's connections since Dec 18, 2026, and six days of reports said
"0 stuck"). 26.11 against unstable needs no network, so that's always there.
A source that stops answering is given up on within about a minute, and all
of them together within TOTAL_SECONDS.
"""
import json
import os
import re
import shutil
import subprocess
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from datetime import date
from html import unescape

UA = "gimbal-os-weekly-report/1"
SECURITY = re.compile(
    r"\bCVE-\d{4}-\d{3,}\b|\bGHSA-[0-9a-z-]+|\bsecurity\b|vulnerab|sandbox|privilege escalation"
    r"|use-after-free|buffer overflow|out-of-bounds|\bbypass", re.I)
CVE = re.compile(r"\bCVE-\d{4}-\d{3,}\b", re.I)
GROUPS = [
    ("login", "Login and passwords"),
    ("screen", "Screen and clipboard"),
    ("network", "Network and devices"),
    ("apps", "Apps and web content"),
    ("containers", "Containers"),
]


def vkey(v):
    """A sortable version: numbers compare as numbers, words before them
    ("1.0rc1" < "1.0" isn't modelled; nixpkgs and Repology rarely differ
    there)."""
    if v is None:
        return None
    v = str(v).lower().lstrip("v")
    out = []
    for tok in re.findall(r"\d+|[a-z]+", v):
        out.append((1, int(tok)) if tok.isdigit() else (0, tok))
    return tuple(out)


def cmp(a, b):
    ka, kb = vkey(a), vkey(b)
    if ka is None or kb is None:
        return None
    return (ka > kb) - (ka < kb)


# How long an unanswering source may cost. A connection tries each address of
# a server in turn (IPv6, then IPv4), so one try can take twice TRY_SECONDS.
TRY_SECONDS = 8
READ_SECONDS = 20
GIVE_UP_TRIES = 3  # failures in a row
GIVE_UP_SECONDS = 40  # or this long spent on failures
TOTAL_SECONDS = 300  # everything asked over the network, together


class GaveUp(Exception):
    """Not asked: the source didn't answer before, or time is up."""


class Sources:
    """Which servers still answer."""

    def __init__(self):
        self.began = time.monotonic()
        self.failed = {}  # host -> [failures in a row, seconds spent on failures]
        self.silent = {}  # host -> why it's not asked any more

    def ask(self, host, question):
        if host in self.silent:
            raise GaveUp(self.silent[host])
        if time.monotonic() - self.began > TOTAL_SECONDS:
            raise GaveUp(f"the list's {TOTAL_SECONDS // 60} minutes were up")
        began = time.monotonic()
        row = self.failed.setdefault(host, [0, 0.0])
        try:
            answer = question()
        except Exception as e:
            if isinstance(e, urllib.error.HTTPError) and e.code in (404, 410):
                row[0] = 0  # an answer: there's no such page
                raise
            row[0] += 1
            row[1] += time.monotonic() - began
            if row[0] >= GIVE_UP_TRIES or row[1] >= GIVE_UP_SECONDS:
                self.silent[host] = f"{host} didn't answer ({reason(e)}), given up on after {row[1]:.0f} s"
            raise
        row[0] = 0
        return answer


def reason(e):
    if isinstance(e, urllib.error.HTTPError):
        return f"HTTP {e.code}"
    if isinstance(e, urllib.error.URLError):
        e = e.reason
    return "timed out" if isinstance(e, (TimeoutError, subprocess.TimeoutExpired)) else type(e).__name__


SOURCES = Sources()


def get(url, accept=None):
    req = urllib.request.Request(url, headers={"User-Agent": UA})
    if accept:
        req.add_header("Accept", accept)
    end = time.monotonic() + READ_SECONDS
    parts = []
    with urllib.request.urlopen(req, timeout=TRY_SECONDS) as r:
        while part := r.read1(1 << 16):
            parts.append(part)
            if time.monotonic() > end:
                raise TimeoutError(url)
    return b"".join(parts).decode("utf-8", "replace")


def fetch(url, accept=None):
    return SOURCES.ask(urllib.parse.urlparse(url).netloc, lambda: get(url, accept))


REPOLOGY = "repology.org"
_last_repology = [0.0]


def repology(project):
    """(the newest release, None), or (None, why it isn't known)."""
    if REPOLOGY not in SOURCES.silent:
        wait = 1.1 - (time.monotonic() - _last_repology[0])
        if wait > 0:
            time.sleep(wait)
        _last_repology[0] = time.monotonic()
    try:
        data = json.loads(fetch(f"https://{REPOLOGY}/api/v1/project/{urllib.parse.quote(project)}"))
        newest = sorted({p["version"] for p in data if p.get("status") == "newest"}, key=vkey)
    except Exception:
        return None, "unanswered"
    return (newest[-1], None) if newest else (None, "unlisted")


def github(path):
    """GitHub's API: `gh api` when it's there (signed in, so no rate
    limit), else the public one."""
    def question():
        gh = shutil.which("gh")
        if gh:
            try:
                out = subprocess.run([gh, "api", path], capture_output=True, text=True, timeout=15)
                if out.returncode == 0:
                    return out.stdout
            except (OSError, subprocess.TimeoutExpired):
                pass
        return get(f"https://api.github.com/{path}", "application/vnd.github+json")
    return json.loads(SOURCES.ask("api.github.com", question))


def github_releases(repo):
    """[(tag, body)], newest first."""
    data = github(f"repos/{repo}/releases?per_page=40")
    return [(r.get("tag_name", ""), r.get("body") or "") for r in data]


def github_newest_tag(repo):
    """The newest tag's name."""
    data = github(f"repos/{repo}/tags?per_page=1")
    return data[0]["name"] if data else None


def pinned_section(paths):
    """Markdown lines for the pinned tools (AI8c)."""
    lines = ["## Pinned tools behind their developer's release", "",
             "Tools Gimbal pins outside nixpkgs. Moving a pin is a gimbal-nix change by hand.", "",
             "| Tool | Gimbal | Upstream | Pinned on | Status |", "| --- | --- | --- | --- | --- |"]
    for path in paths:
        try:
            pin = json.load(open(path))
        except Exception:
            lines.append(f"| {path} | ? | ? | ? | couldn't read the pin |")
            continue
        try:
            newest = github_newest_tag(pin["github"])
        except Exception:
            newest = None
        have = pin.get("version")
        if newest is None:
            status = "upstream not checked"
        elif cmp(have, newest) == -1:
            status = f"behind; to move it: {pin.get('how', '')}"
        else:
            status = "up to date"
        lines.append(f"| {pin.get('name', path)} | {have} | {(newest or '?').lstrip('v')} | {pin.get('pinned', '?')} | {status} |")
    return lines


def gitlab_releases(where):
    host, project = where.split("/", 1)
    url = f"https://{host}/api/v4/projects/{urllib.parse.quote(project, safe='')}/releases?per_page=40"
    data = json.loads(fetch(url))
    return [(r.get("tag_name", ""), r.get("description") or "") for r in data]


def page_text(url):
    text = fetch(url)
    text = re.sub(r"(?is)<(script|style)[^>]*>.*?</\1>", " ", text)
    text = re.sub(r"<[^>]+>", " ", text)
    return re.sub(r"[ \t\r\f\v]+", " ", unescape(text))


def tag_version(tag):
    m = re.search(r"\d+(?:[._]\d+)+(?:[a-z]+\d*)?", tag.lower())
    return m.group(0).replace("_", ".") if m else None


def words_in(text):
    """What a piece of release notes says about security: its CVE ids, else
    the words that matched."""
    cves = sorted(set(c.upper() for c in CVE.findall(text)))
    if cves:
        return cves
    return sorted(set(m.group(0).lower() for m in SECURITY.finditer(text)))


def security_between(entry, have, newest):
    """What the notes of the releases after `have`, up to `newest`, say
    about security: (found, words)."""
    found = {}  # version -> words
    read, missed = False, []
    in_range = lambda v: v is not None and cmp(v, have) == 1 and cmp(v, newest) != 1
    for src in entry.get("notes", []):
        where = src.get("github") or src.get("gitlab") or urllib.parse.urlparse(src["url"]).netloc
        try:
            if "github" in src or "gitlab" in src:
                rels = github_releases(src["github"]) if "github" in src else gitlab_releases(src["gitlab"])
                for tag, body in rels:
                    tv = tag_version(tag)
                    if not in_range(tv):
                        continue
                    read = True
                    if SECURITY.search(body):
                        found.setdefault(tv, set()).update(words_in(body))
                if not read:
                    missed.append(f"{where} has no release notes for {newest}")
            else:
                text = page_text(src["url"].replace("{version}", newest))
                m = re.search(r"(?<![\d.])" + re.escape(newest) + r"(?![\d])", text)
                if m:
                    end = text.find(have, m.end())
                    section = text[m.start():end if end > 0 else m.start() + 6000]
                    read = True
                    if SECURITY.search(section):
                        found.setdefault(newest, set()).update(words_in(section))
                    continue
                # A bulletins page lists advisories, not releases: a version
                # in between near security words counts.
                hits = [h for h in re.finditer(r"\d+\.\d+(?:\.\d+)*", text) if in_range(h.group(0))]
                for h in hits:
                    window = text[max(0, h.start() - 600): h.end() + 600]
                    if SECURITY.search(window):
                        found.setdefault(h.group(0), set()).update(words_in(window))
                if hits:
                    read = True
                else:
                    missed.append(f"{where} doesn't mention {newest}")
        except Exception as e:
            missed.append(f"couldn't read {where} ({e if isinstance(e, GaveUp) else reason(e)})")
    if found:
        return True, "**yes**: " + "; ".join(
            f"{v}: {', '.join(sorted(w)[:5])}" for v, w in sorted(found.items(), key=lambda i: vkey(i[0])))
    if read:
        return False, "no mention"
    return None, "notes not read" + (f" ({'; '.join(missed)})" if missed else "")


def docker_parts(path):
    parts = {}
    if path and os.path.exists(path):
        for line in open(path):
            name, _, version = line.strip().partition(" ")
            parts[name.lower()] = version
    v = lambda s: tag_version(s or "") or s
    return {
        "containerd": v(parts.get("containerd")),
        "runc": v(parts.get("runc")),
        "docker-compose": v(parts.get("compose")),
    }


def summary(total, counts, from_stable, ahead, uncompared):
    """The paragraphs above the tables. Every number says out of how many."""
    line = (f"**Newer on unstable: {len(ahead)}** of the {from_stable} packages Gimbal takes from 26.11"
            + (": " + ", ".join(ahead) if ahead else "") + ".")
    if uncompared:
        line += f" {len(uncompared)} couldn't be compared: {', '.join(uncompared)}."
    yield line + " (Read from NixOS's package sets, so this needs no network.)"

    unknown = counts["unanswered"] + counts["unlisted"]
    checked = total - unknown
    line = f"**Checked against their developer's newest release: {checked} of {total}.**"
    if counts["unanswered"]:
        why = SOURCES.silent.get(REPOLOGY, "no usable answer from Repology")
        line += (f" **{counts['unanswered']} couldn't be checked** ({why}), so this list can't say "
                 "whether they're up to date.")
    if counts["unlisted"]:
        line += f" {counts['unlisted']} have no newest release on Repology."
    yield line
    if checked:
        yield (f"Of the {checked} checked: {counts['stuck']} stuck on 26.11 (unstable is newer), "
               f"{counts['behind']} behind in all of nixpkgs, {counts['rolling-behind']} following unstable "
               "(or Docker) but behind upstream.")
    if counts["read-for"]:
        line = (f"Security: the notes of the releases in between say security or name a CVE for "
                f"{counts['security']} of the {counts['read-for']} packages known to be behind.")
        if counts["notes-unread"]:
            line += f" For {counts['notes-unread']} of them the notes couldn't be read."
        yield line
    yield "A report only: moving a package to unstable is Kyle's decision (D19)."


def main():
    args = sys.argv[1:]
    docker_file, today = None, date.today()
    if "--docker" in args:
        i = args.index("--docker"); docker_file = args[i + 1]; del args[i:i + 2]
    pins = []
    if "--pins" in args:
        i = args.index("--pins"); del args[i]
        while i < len(args) and not args[i].startswith("--"):
            pins.append(args.pop(i))
    if "--today" in args:
        i = args.index("--today"); today = date.fromisoformat(args[i + 1]); del args[i:i + 2]
    watch = json.load(open(args[0]))
    brought = docker_parts(docker_file)

    rows, flags = {g: [] for g, _ in GROUPS}, []
    counts = {"stuck": 0, "behind": 0, "rolling-behind": 0, "security": 0,
              "read-for": 0, "notes-unread": 0, "unanswered": 0, "unlisted": 0}
    from_stable, ahead, uncompared = 0, [], []  # 26.11 against unstable
    for w in watch:
        stable, unstable, gimbal = w.get("stable"), w.get("unstable"), w.get("gimbal")
        note = ""
        if w["attr"] in brought and brought[w["attr"]]:
            gimbal = brought[w["attr"]]
            note = " (Docker's own)"
        newest, why = repology(w["repology"])
        if why:
            counts[why] += 1
        newer_on_unstable = cmp(unstable, stable) == 1
        if not note and not w.get("rolling"):
            from_stable += 1
            if newer_on_unstable:
                ahead.append(f"{w['attr']} ({stable} -> {unstable})")
            elif cmp(unstable, stable) is None:
                uncompared.append(w["attr"])
        unchecked = {"unanswered": "upstream not checked", "unlisted": "upstream not listed"}.get(why)
        if note:
            # Docker's package pins its own copy (pkgs/applications/
            # virtualization/docker): 26.11's or unstable's doesn't matter.
            status = "comes with Docker"
        elif w.get("rolling"):
            status = "follows unstable"
        elif stable is None:
            status = "26.11's version unknown"
        elif newest is None:
            status = ("**newer on unstable**, " if newer_on_unstable else "") + unchecked
        elif cmp(stable, newest) >= 0:
            status = "up to date"
        elif newer_on_unstable:
            status = "**stuck on 26.11**"
            counts["stuck"] += 1
        else:
            status = "behind in nixpkgs"
            counts["behind"] += 1
        behind = newest is not None and gimbal is not None and cmp(gimbal, newest) == -1
        if (w.get("rolling") or note) and behind:
            status += ", behind upstream"
            counts["rolling-behind"] += 1
        elif (w.get("rolling") or note) and unchecked:
            status += ", " + unchecked
        # Without the developer's newest release, unstable's is one to read
        # up to.
        upto = newest if behind else None
        if newest is None and not note and cmp(unstable, gimbal) == 1:
            upto = unstable
        if upto:
            sec, words = security_between(w, gimbal, upto)
            counts["read-for"] += 1
            counts["security"] += sec is True
            counts["notes-unread"] += sec is None
            if upto != newest:
                words += f" (up to unstable's {unstable})"
        else:
            words = "not checked" if unchecked else "–"
        rows[w["group"]].append(
            f"| {w['attr']} | {stable or '?'} | {unstable or '?'} | {gimbal or '?'}{note} | {newest or '?'} | {status} | {words} |"
        )
        f = w.get("flag")
        if f and today >= date.fromisoformat(f["after"]) and stable and cmp(stable, f["below"]) == -1:
            flags.append(f"**{w['attr']} {stable}:** {f['text']}")

    print("## Core desktop packages behind their developer's release")
    print()
    for line in summary(len(watch), counts, from_stable, ahead, uncompared):
        print(line)
        print()
    for f in flags:
        print(f"- {f}")
    if flags:
        print()
    print("\"Gimbal\" is what Gimbal OS ships: 26.11's, or unstable's for the packages that follow it "
          "(HANDOFF-21). \"Upstream\" is Repology's newest. Security notes are read only where Gimbal is behind it, "
          "or behind unstable where Repology's newest isn't known.")
    for g, title in GROUPS:
        if not rows[g]:
            continue
        print()
        print(f"### {title}")
        print()
        print("| Package | 26.11 | unstable | Gimbal | Upstream | Status | Security in the newer releases |")
        print("| --- | --- | --- | --- | --- | --- | --- |")
        for r in rows[g]:
            print(r)
    if pins:
        print()
        for line in pinned_section(pins):
            print(line)


if __name__ == "__main__":
    main()
