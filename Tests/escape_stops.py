#!/usr/bin/env python3
"""Settings › Keyboard & Mouse › Escape stops a page that is loading (#1950;
idea 1636).

Build first (`./build.sh`), then `python3 Tests/escape_stops.py` from a
worktree. Uses the split suite's harness: started hidden, in a world of its
own, no window made or shown, everything removed afterwards. Escape is
pressed on the app through its event queue (bench `press`), as a real press
reaches Search's own keys first.

A local server takes the connection and never answers, so the page stays
loading until it is stopped.
  off (as it ships): Escape leaves the page loading
  on: Escape stops it; with ⌘L's field up, the first Escape puts the field
      away and the page goes on loading, the second stops it
  a page done loading keeps Escape: the page's own listener sees it
"""
import socket
import sys
import threading
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("escape-stops")

hang = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
hang.bind(("127.0.0.1", 0)); hang.listen(16)
held = []


def take():
    while True:
        try: c, _ = hang.accept()
        except OSError: return
        held.append(c)


threading.Thread(target=take, daemon=True).start()
HANG = f"http://127.0.0.1:{hang.getsockname()[1]}/hangs"


def loading(id):
    return next(x for x in sv.cmd({"do": "tabs"})["tabs"] if x["id"] == id)["loading"]


def escape():
    sv.cmd({"do": "press", "code": 53, "chars": "\x1b"}); time.sleep(0.8)


def hanging():
    tab = sv.cmd({"do": "open", "url": HANG})["id"]; time.sleep(1.5)
    sv.sp("select", id=tab); time.sleep(0.5)
    return tab


t = sv.T()
try:
    sv.setup(); sv.launch()
    found = sv.cmd({"do": "settings", "find": "escape stop"})
    t.ok("found by Settings' search", any(i["id"] == "keys.escapeStops" for i in found["found"]), [i["id"] for i in found["found"]])
    t.ok("off by default", found["values"].get("keys.escapeStops") is False, found["values"].get("keys.escapeStops"))

    a = hanging()
    t.ok("the page is loading", loading(a), loading(a))
    escape()
    t.ok("off: Escape leaves it loading", loading(a), loading(a))

    sv.cmd({"do": "settings", "set": "keys.escapeStops", "value": True}); time.sleep(0.3)
    escape()
    t.ok("on: Escape stops it", not loading(a), loading(a))

    b = hanging()
    t.ok("another page loading", loading(b), loading(b))
    sv.cmd({"do": "press", "code": 37, "chars": "l", "mods": ["cmd"]}); time.sleep(0.8)
    escape()
    t.ok("with ⌘L's field up, Escape puts it away first", loading(b), loading(b))
    escape()
    t.ok("then Escape stops the page", not loading(b), loading(b))

    c = sv.page("done"); sv.sp("select", id=c); time.sleep(1)
    sv.cmd({"do": "tap", "id": c, "selector": "body"}); time.sleep(0.3)
    sv.ev(c, "window.__esc = 0; addEventListener('keydown', e => { if (e.key === 'Escape') window.__esc++ }); true")
    escape()
    t.ok("a page done loading keeps Escape", sv.ev(c, "window.__esc") == 1, sv.ev(c, "window.__esc"))
finally:
    sv.finish()
    hang.close()
    for c in held: c.close()
t.done()
sys.exit(1 if t.failed else 0)
