#!/usr/bin/env python3
"""Spoof Mode › Stay active (SpoofPresence.swift), in the real app.

Build first (`./build.sh`), then `python3 Tests/spoof_presence.py`.

What it checks, on a local page that counts the pointer moves it hears:
- off for the site: nothing moves the pointer on its own;
- on: the page's own script moves it now and then (sooner, for the test);
- on, the window in front: the app's move arrives as a real one
  (isTrusted), as a hand's does;
- another app in front: the page's own moves go on (WebKit hands the page
  no real move while its window isn't key, see SpoofPresence);
- the feature switched off: the page's moves stop without a reload.

The app's window is shown and brought to the front for a while.
"""
import os
import subprocess
import sys
import threading
import time
from http.server import ThreadingHTTPServer, BaseHTTPRequestHandler
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("spoof-presence")


class Page(BaseHTTPRequestHandler):
    def do_GET(self):
        body = b"""<!doctype html><title>presence probe</title>
<style>html, body { margin: 0; height: 100%; }</style>
<script>
window.__moves = [];
document.addEventListener('mousemove', e => __moves.push(e.isTrusted ? 'real' : 'script'));
</script>
<div style="height: 100%"></div>"""
        self.send_response(200)
        self.send_header("Content-Type", "text/html")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *a):
        pass


server = ThreadingHTTPServer(("127.0.0.1", 0), Page)
threading.Thread(target=server.serve_forever, daemon=True).start()
PAGE = f"http://127.0.0.1:{server.server_port}/page"

failures = []


def check(name, ok, detail=""):
    print(("ok   " if ok else "FAIL ") + name + (f"  ({detail})" if detail and not ok else ""))
    if not ok:
        failures.append(name)


def ev(tab, js):
    return sv.cmd({"do": "eval", "id": tab, "js": js}).get("value")


def moves(tab):
    import json
    return json.loads(ev(tab, "JSON.stringify(window.__moves)") or "[]")


def launch_shown():
    """Started with its window shown and in front, as a Teams window left
    open while you are away: WebKit hands a hidden window's page no
    pointer moves at all, a hand's or the app's."""
    if os.path.exists(sv.SOCK):
        os.remove(sv.SOCK)
    before = sv.running()
    subprocess.run(["open", "-n", "--env", f"SEARCH_PROBE={sv.W}", sv.APP])
    for _ in range(150):
        if os.path.exists(sv.SOCK):
            break
        time.sleep(0.1)
    time.sleep(2)
    sv.started.update((sv.running() - before) & sv.holding())


def reloaded(tab):
    ev(tab, "window.__mark = 'before'; true")
    for _ in range(100):
        try:
            if ev(tab, "window.__mark") != "before":
                break
        except Exception:
            pass
        time.sleep(0.1)
    sv.cmd({"do": "wait", "id": tab, "seconds": 20})
    time.sleep(0.5)


try:
    sv.setup(**{"privacy.httpsFirst": False})
    launch_shown()
    sv.cmd({"do": "spoof", "site": "127.0.0.1", "on": False, "nudgeEvery": 400,
            "settings": {"stayActive": True}})
    tab = sv.cmd({"do": "open", "url": PAGE})["id"]
    sv.cmd({"do": "wait", "id": tab, "seconds": 20})
    time.sleep(1.5)
    check("off: nothing moves the pointer", moves(tab) == [], str(moves(tab)))

    ev(tab, "window.__mark = 'before'; true")
    sv.cmd({"do": "spoof", "site": "127.0.0.1", "on": True})
    reloaded(tab)
    time.sleep(1.5)
    heard = moves(tab)
    check("on: the page's own moves come", heard.count("script") >= 2, str(heard))

    ev(tab, "window.__moves = []; true")
    sv.cmd({"do": "window"})
    time.sleep(1)
    r = sv.cmd({"do": "spoof", "id": tab, "nudge": True})
    key = r.get("key") is True
    check("on: the app sent its move", r.get("nudged") is True, str(r.get("nudged")))
    for _ in range(20):
        heard = moves(tab)
        if "real" in heard:
            break
        time.sleep(0.1)
    if key:
        check("on: the app's move arrives as a real one", "real" in heard, str(heard))
    else:
        # macOS keeps a test run from taking the front; WebKit takes a real
        # move only into the key window, so this one can't be checked here.
        print("skip on: the app's move arrives as a real one  (the window isn't key in this run)")

    subprocess.run(["open", "-a", "Finder"])
    time.sleep(1.5)
    ev(tab, "window.__moves = []; true")
    time.sleep(1.5)
    heard = moves(tab)
    check("behind another app: the page's own moves go on", "script" in heard, str(heard))

    sv.cmd({"do": "spoof", "settings": {"stayActive": False}})
    time.sleep(0.6)
    ev(tab, "window.__moves = []; true")
    time.sleep(1.5)
    heard = moves(tab)
    check("switched off: the page's moves stop", "script" not in heard, str(heard))
    check("no page errors", ev(tab, "typeof window.__oasisActivityPrivacy_v2") == "object")
finally:
    try:
        sv.cmd({"do": "spoof", "site": "127.0.0.1", "on": False, "settings": {"stayActive": True}})
    except Exception:
        pass
    sv.finish()
    server.shutdown()

print("PASS" if not failures else f"FAILED: {', '.join(failures)}")
sys.exit(1 if failures else 0)
