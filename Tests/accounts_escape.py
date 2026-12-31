#!/usr/bin/env python3
"""Escape puts away the accounts under a sign-in box, and only that.

Build first (`./build.sh`), then `python3 Tests/accounts_escape.py`. A hidden
probe, the split suite's harness: no window made or shown. Keys are pressed
through the app's own event queue (bench `press`), so Search's key handling
has them before the page, as a real press.

One made-up account is kept for a local sign-in page under this world's own
keychain label and removed at the end. Checked: the list goes and the page
hears neither the press nor its release; the next Escape is the page's; a
scroll, a click in the box and a focus said again don't bring it back; ↓
does, and so does leaving the box and coming back, or going straight to the
password box; ↓ in a box with no account stays the page's; with Split View,
in the window's full screen, and in a site's sized pop-up window.
"""
import subprocess
import sys
import threading
import time
from http.server import ThreadingHTTPServer, BaseHTTPRequestHandler
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("accounts-escape")
LABEL = f"Search ({sv.W})"  # Vault's label in this world
PORT = 8867
USER = "ana@example.org"
ESC, DOWN = (53, "\u001b"), (125, "\uf701")

LOGIN = """<!doctype html><title>sign in</title><body style="height:3000px">
<form id="f" action="/done" method="post" style="margin-top:80px">
<input id="user" name="email" type="email" autocomplete="username">
<input id="pass" name="password" type="password" autocomplete="current-password">
<button type="submit">Sign in</button></form>
<input id="other" name="colour" type="text">
<script>window.keys = [];
['keydown', 'keyup'].forEach(function (k) { addEventListener(k, function (e) { keys.push(k + ':' + e.key); }, true); });
</script>"""
OPENER = """<!doctype html><title>opener</title>
<button id="sized" onclick="window.open('/login','_blank','width=480,height=600')">sign in</button>"""


class H(BaseHTTPRequestHandler):
    def do_GET(self):
        body = (LOGIN if self.path == "/login" else OPENER).encode()
        self.send_response(200); self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(body))); self.end_headers(); self.wfile.write(body)

    def log_message(self, *a): pass


def sweep():
    """This world's own items, by label, until none is left."""
    for _ in range(100):
        r = subprocess.run(["security", "delete-internet-password", "-l", LABEL], capture_output=True, text=True)
        if r.returncode == 44: return
        if r.returncode != 0: sys.exit(f"sweep: couldn't remove {LABEL!r}: {r.stderr.strip()}")


class Page:
    def __init__(self, tab, window=1): self.tab, self.window = tab, window
    def ev(self, js): return sv.cmd({"do": "eval", "id": self.tab, "js": js, "window": self.window}).get("value")
    def drawn(self): return sv.cmd({"do": "accounts", "window": self.window}).get("drawn") or []
    def state(self): return sv.cmd({"do": "accounts", "window": self.window})

    def press(self, key, *mods):
        """The key through the app, and what the page heard of it."""
        self.ev("keys = []; true")
        mods = list(mods) + (["arrow"] if key is DOWN else [])
        sv.cmd({"do": "press", "code": key[0], "chars": key[1], "mods": mods, "window": self.window}); time.sleep(0.5)
        return self.ev("keys.join(' ')") or ""

    def focus(self, box, leave=True):
        if leave: self.ev("document.activeElement && document.activeElement.blur(); true"); time.sleep(0.5)
        # Keys to the page's view, as a click in it gives them.
        sv.cmd({"do": "key", "id": self.tab, "text": "", "window": self.window})
        self.ev(f"document.getElementById('{box}').focus(); true")
        for _ in range(15):
            if self.drawn(): break
            time.sleep(0.15)
        return self.drawn()


def walk(t, name, p):
    r = p.focus("user")
    t.ok(f"{name}: the account hangs under the box", r == [USER], p.state())
    heard = p.press(ESC)
    t.ok(f"{name}: Escape puts it away", p.drawn() == [], p.state())
    t.ok(f"{name}: the page hears neither the press nor its release", "Escape" not in heard, heard)
    t.ok(f"{name}: the caret stays in the box", p.ev("document.activeElement.id") == "user")
    p.ev("scrollTo(0, 30); true"); time.sleep(0.4)
    p.ev("document.getElementById('user').dispatchEvent(new MouseEvent('mouseup', {bubbles: true})); true"); time.sleep(0.3)
    p.ev("document.getElementById('user').dispatchEvent(new FocusEvent('focusin', {bubbles: true})); true"); time.sleep(0.4)
    t.ok(f"{name}: a scroll, a click and a focus said again leave it away", p.drawn() == [], p.state())
    heard = p.press(DOWN)
    t.ok(f"{name}: ↓ brings it back, the page not hearing the press",
         p.drawn() == [USER] and "keydown:ArrowDown" not in heard, (heard, p.state()))
    p.press(ESC)
    heard = p.press(ESC)
    t.ok(f"{name}: the next Escape is the page's", "keydown:Escape" in heard and "keyup:Escape" in heard, heard)
    t.ok(f"{name}: straight to the password box, it is up again", p.focus("pass", leave=False) == [USER], p.state())
    p.press(ESC)
    t.ok(f"{name}: put away there too", p.drawn() == [], p.state())
    t.ok(f"{name}: out of the box and back, it is up again", p.focus("pass") == [USER], p.state())
    p.press(ESC)
    p.focus("other")
    heard = p.press(DOWN)
    t.ok(f"{name}: in a box with no account ↓ is the page's", "keydown:ArrowDown" in heard and p.drawn() == [], heard)


def main():
    t = sv.T()
    srv = ThreadingHTTPServer(("127.0.0.1", PORT), H)
    threading.Thread(target=srv.serve_forever, daemon=True).start()
    base = f"http://localhost:{PORT}"
    try:
        sweep()
        subprocess.run(["security", "add-internet-password", "-l", LABEL, "-s", "localhost", "-a", USER,
                        "-w", "made-up", "-r", "http", "-t", "form"], check=True, capture_output=True)
        for split in (False, True):
            sv.setup(sidebar=True, splitView=split, **{"tabs.popupWindows": True}); sv.launch()
            tab = sv.sp("open", url=f"{base}/login")["resultID"]
            sv.sp("select", id=tab); time.sleep(1.2)
            if split:
                other = sv.sp("open", url=f"{base}/")["resultID"]; time.sleep(0.7)
                sv.sp("pair", id=tab, **{"with": other}, side="right"); sv.sp("focus", id=tab); time.sleep(1)
            walk(t, "split view" if split else "a tab", Page(tab))
            if split:
                sv.quit(); continue

            # The window in full screen: the list first, the window stays.
            p = Page(tab)
            sv.cmd({"do": "seam", "fullScreen": True, "count": True})
            up = p.focus("user"); heard = p.press(ESC); s = sv.cmd({"do": "seam"})
            t.ok("full screen: Escape puts the list away, the window stays and the page isn't told",
                 up == [USER] and p.drawn() == [] and "Escape" not in heard and s["escapes"] == 0 and s["toggles"] == 0, (up, heard, s))
            sv.cmd({"do": "seam", "real": True})

            # A site's sized pop-up, a window of its own.
            opener = sv.sp("open", url=f"{base}/")["resultID"]
            sv.sp("select", id=opener); time.sleep(0.8)
            sv.cmd({"do": "tap", "id": opener, "selector": "#sized"}); time.sleep(1.8)
            there = sv.cmd({"do": "tabs", "window": 2}).get("tabs") or []
            t.ok("the sized pop-up opened in a window of its own", len(there) == 1, there)
            if there: walk(t, "a pop-up window", Page(there[0]["id"], 2))
            shown = [w for w in sv.cmd({"do": "windows"})["windows"] if w.get("shown")]
            t.ok("no probe window on a screen", not shown, shown)
            sv.quit()
    finally:
        try:
            sweep(); t.ok("this world's made-up item removed from the keychain", True)
        except SystemExit as e:
            t.ok("this world's made-up item removed from the keychain", False, e)
        srv.shutdown(); srv.server_close()
        t.done(); sv.finish()
    sys.exit(1 if t.failed else 0)


if __name__ == "__main__":
    main()
