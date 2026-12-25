"""behind.py with faked answers (HANDOFF-27 C): every source silent, some,
none. Run by checks.x86_64-linux.os-weekly-behind; no network."""
import contextlib
import io
import json
import os
import socket
import sys
import tempfile
import threading
import time
import unittest
import urllib.error
from unittest import mock

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import behind as b


def package(attr, stable, unstable, gimbal=None, **more):
    return dict({"attr": attr, "group": "login", "repology": attr, "stable": stable, "unstable": unstable,
                 "gimbal": gimbal or stable, "notes": [{"url": f"https://notes.example/{attr}"}]}, **more)


WATCH = [
    package("same", "1.0", "1.0"),
    package("wireplumber", "0.5.19", "0.5.21"),
    package("wpa_supplicant", "2.12", "2.12.2", notes=[{"github": "w1/hostap"}]),
    package("everywhere-old", "3.0", "3.0"),
    package("noctalia", "5.6.0", "5.8.0", "5.8.0", rolling="noctalia"),
]
NEWEST = {"same": "1.0", "wireplumber": "0.5.21", "wpa_supplicant": "2.12.2", "everywhere-old": "3.1",
          "noctalia": "5.8.0"}


class Clock:
    """Time that passes only where the test says so."""

    def __init__(self):
        self.now = 1000.0

    def monotonic(self):
        return self.now

    def sleep(self, seconds):
        self.now += seconds


class Faked(unittest.TestCase):
    def setUp(self):
        self.clock, self.asked, self.down = Clock(), [], lambda host, n: False
        for name, value in (("time", self.clock), ("get", self.get), ("_last_repology", [0.0])):
            patch = mock.patch.object(b, name, value)
            patch.start()
            self.addCleanup(patch.stop)
        patch = mock.patch.object(b.shutil, "which", lambda _: None)
        patch.start()
        self.addCleanup(patch.stop)

    def get(self, url, accept=None):
        host = url.split("/")[2]
        self.asked.append(host)
        if self.down(host, self.asked.count(host)):
            self.clock.now += 2 * b.TRY_SECONDS  # both of its addresses
            raise urllib.error.URLError(TimeoutError("timed out"))
        self.clock.now += 0.2
        if host == b.REPOLOGY:
            version = NEWEST.get(url.rsplit("/", 1)[1])
            return json.dumps([{"version": version, "status": "newest"}] if version else [])
        if host == "api.github.com":
            return json.dumps([{"tag_name": "v2.12.2", "body": "Fixes CVE-2026-1234"}])
        return "<h1>0.5.21</h1> <p>a sandbox fix</p> <h1>3.1</h1> <p>nothing much</p>"

    def report(self, watch=WATCH):
        began = self.clock.now
        with tempfile.NamedTemporaryFile("w", suffix=".json") as f:
            json.dump(watch, f)
            f.flush()
            out = io.StringIO()
            with mock.patch.object(b, "SOURCES", b.Sources()), mock.patch.object(sys, "argv", ["behind.py", f.name]), \
                    contextlib.redirect_stdout(out):
                b.main()
        self.took = self.clock.now - began
        return out.getvalue()

    def test_everything_answers(self):
        text = self.report()
        self.assertIn("**Newer on unstable: 2** of the 4 packages Gimbal takes from 26.11: "
                      "wireplumber (0.5.19 -> 0.5.21), wpa_supplicant (2.12 -> 2.12.2).", text)
        self.assertIn("newest release: 5 of 5.**", text)
        self.assertIn("Of the 5 checked: 2 stuck on 26.11 (unstable is newer), 1 behind in all of nixpkgs, 0 following", text)
        self.assertIn("name a CVE for 2 of the 3 packages known to be behind.", text)
        self.assertNotIn("couldn't", text)

    def test_nothing_answers(self):
        self.down = lambda host, n: True
        # As many packages as the real list, and its many sources of notes.
        many = WATCH + [package(f"p{i}", "1", "2", notes=[{"url": f"https://n{i}.example/"}]) for i in range(45)]
        text = self.report(many)
        self.assertIn("**Newer on unstable: 47** of the 49 packages", text)
        self.assertIn("newest release: 0 of 50.** **50 couldn't be checked** (repology.org didn't answer (timed out)", text)
        self.assertIn("**newer on unstable**, upstream not checked", text)
        self.assertNotIn("Of the 0 checked", text)
        self.assertNotRegex(text, r"\b0 (stuck|behind)")
        self.assertIn("For 47 of them the notes couldn't be read.", text)
        self.assertLessEqual(self.asked.count(b.REPOLOGY), b.GIVE_UP_TRIES)
        self.assertLessEqual(self.took, b.TOTAL_SECONDS + 60)

    def test_a_silent_repology_costs_a_minute(self):
        self.down = lambda host, n: host == b.REPOLOGY
        text = self.report()
        self.assertLessEqual(self.took, 60)
        self.assertIn("newest release: 0 of 5.**", text)
        # The notes up to unstable's version are still read.
        self.assertIn("**yes**: 0.5.21: sandbox (up to unstable's 0.5.21)", text)
        self.assertIn("CVE-2026-1234", text)
        self.assertIn("name a CVE for 2 of the 2 packages known to be behind.", text)

    def test_some_answers_fail(self):
        self.down = lambda host, n: host == b.REPOLOGY and n == 2
        text = self.report()
        self.assertEqual(self.asked.count(b.REPOLOGY), 5)
        self.assertIn("newest release: 4 of 5.** **1 couldn't be checked**", text)
        self.assertIn("Of the 4 checked: 1 stuck", text)

    def test_a_project_repology_doesnt_have_is_said_apart(self):
        text = self.report(WATCH + [package("unheard-of", "1", "1")])
        self.assertIn("newest release: 5 of 6.** 1 have no newest release on Repology.", text)
        self.assertNotIn("couldn't be checked", text)

    def test_a_missing_page_isnt_a_silent_source(self):
        sources = b.Sources()

        def missing():
            raise urllib.error.HTTPError("u", 404, "no", None, None)
        for _ in range(10):
            with self.assertRaises(urllib.error.HTTPError):
                sources.ask("a.example", missing)
        self.assertEqual(sources.ask("a.example", lambda: 1), 1)


class RealSockets(unittest.TestCase):
    """`get` against a server that takes the connection and then stalls."""

    def serve(self, talk):
        server = socket.create_server(("127.0.0.1", 0))
        self.addCleanup(server.close)

        def run():
            with contextlib.suppress(OSError):
                conn, _ = server.accept()
                with conn:
                    talk(conn)
        threading.Thread(target=run, daemon=True).start()
        return f"http://127.0.0.1:{server.getsockname()[1]}/"

    def fails_soon(self, url):
        began = time.monotonic()
        with mock.patch.object(b, "TRY_SECONDS", 0.5), mock.patch.object(b, "READ_SECONDS", 1), \
                self.assertRaises((TimeoutError, urllib.error.URLError)):
            b.get(url)
        self.assertLess(time.monotonic() - began, 5)

    def test_silence(self):
        self.fails_soon(self.serve(lambda conn: time.sleep(10)))

    def test_a_trickle(self):
        def talk(conn):
            conn.sendall(b"HTTP/1.0 200 OK\r\n\r\n")
            for _ in range(100):
                conn.sendall(b"x")
                time.sleep(0.1)
        self.fails_soon(self.serve(talk))


if __name__ == "__main__":
    unittest.main()
