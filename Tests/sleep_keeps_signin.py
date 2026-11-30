#!/usr/bin/env python3
"""A tab put to sleep and woken keeps what a site needs to stay signed in
(idea 1518) — in a hidden probe, against a local site, no real account.

Build first (`./build.sh`), then `python3 Tests/sleep_keeps_signin.py`.

The local site signs in the way many do: /login answers with a session
cookie (no expiry, HttpOnly) and a persistent one, its script sets a session
cookie of its own, sessionStorage and localStorage, then goes to /app. /app
writes into the page which cookies its request carried. The tab is put to
sleep from behind another tab (its view torn down, as after half an hour),
left asleep a while, and woken by selecting it: the woken /app must still be
sent the cookies, and still read them and its storage.
"""
import json
import subprocess
import sys
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("sleep-signin")


class Site(BaseHTTPRequestHandler):
    def do_GET(self):
        sent = sorted(p.split("=", 1)[0].strip() for p in (self.headers.get("Cookie") or "").split(";") if "=" in p)
        extra = []
        if self.path == "/login":
            extra = [("Set-Cookie", "probe_session=made-up-1; Path=/; HttpOnly"),
                     ("Set-Cookie", "probe_kept=made-up-2; Path=/; Max-Age=3600")]
            body = ("<!doctype html><title>login</title><script>"
                    "document.cookie = 'probe_js=made-up-3; path=/';"
                    "sessionStorage.setItem('probe', 'in-session'); localStorage.setItem('probe', 'kept');"
                    "location.replace('/app');</script>")
        elif self.path == "/app":
            body = (f"<!doctype html><title>app</title><script>window.serverSaw = {json.dumps(sent)};"
                    "window.loadedAt = Date.now();</script><p>app")
        else:
            body = f"<!doctype html><title>{self.path.strip('/')}</title><p>{self.path}"
        data = body.encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/html")
        self.send_header("Cache-Control", "no-store")
        for k, v in extra: self.send_header(k, v)
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def log_message(self, *a): pass


srv = ThreadingHTTPServer(("127.0.0.1", 0), Site)
threading.Thread(target=srv.serve_forever, daemon=True).start()
SITE = f"http://127.0.0.1:{srv.server_port}"

STATE = ("JSON.stringify({url: location.pathname, server: window.serverSaw || null, loadedAt: window.loadedAt || 0,"
         " cookies: document.cookie.split(';').map(p => p.split('=')[0].trim()).filter(Boolean).sort(),"
         " session: sessionStorage.getItem('probe'), local: localStorage.getItem('probe')})")


def state(id):
    for _ in range(40):
        try:
            got = json.loads(sv.ev(id, STATE) or "null")
            if got and got["url"] == "/app" and got["loadedAt"]: return got
        except Exception:
            pass
        time.sleep(0.25)
    return None


def main():
    t = sv.T()
    try:
        sv.setup()
        # Tabs of the session, not the bench's: a bench tab never sleeps.
        Path(sv.SUPPORT).mkdir(parents=True, exist_ok=True)
        json.dump({"tabs": [{"url": f"{SITE}/login", "title": "login"}, {"url": f"{SITE}/elsewhere", "title": "elsewhere"}],
                   "active": 1}, open(f"{sv.SUPPORT}/session.json", "w"))
        sv.launch()
        tabs = sv.cmd({"do": "tabs"})["tabs"]
        a = next(x["id"] for x in tabs if x["url"].endswith("/login"))
        b = next(x["id"] for x in tabs if x["url"].endswith("/elsewhere"))
        sv.cmd({"do": "select", "id": a})
        before = state(a)
        t.ok("signed in: /app was sent both cookies the site set, and the script's", before and
             {"probe_session", "probe_kept", "probe_js"} <= set(before["server"]), before)
        t.ok("…and has its sessionStorage and localStorage", before and before["session"] == "in-session" and before["local"] == "kept", before)
        sv.cmd({"do": "select", "id": b})
        time.sleep(1)
        slept = sv.cmd({"do": "sleep", "id": a})
        t.ok("the signed-in tab sleeps", slept.get("asleep") is True, slept)
        cookies = sv.cmd({"do": "cookies"})["cookies"]
        t.ok("while it sleeps, the store still holds the session cookies",
             {"probe_session", "probe_js"} <= {c["name"] for c in cookies if c["session"]}, [c["name"] for c in cookies])
        time.sleep(20)
        sv.cmd({"do": "select", "id": a})
        after = state(a)
        t.ok("woken, it loaded /app again (a new page)", after and before and after["loadedAt"] != before["loadedAt"], after)
        t.ok("woken, /app was sent the session cookie, the kept one and the script's", after and
             {"probe_session", "probe_kept", "probe_js"} <= set(after["server"]), after)
        t.ok("…its script still reads its cookies", after and {"probe_kept", "probe_js"} <= set(after["cookies"]), after)
        t.ok("…and its localStorage", after and after["local"] == "kept", after)
        t.ok("…and its sessionStorage", after and after["session"] == "in-session", after)
        # WebKit's network process, which holds session cookies in memory
        # only, ending under the app (a crash, or the system taking it back
        # under memory pressure): WebKit starts another. This probe's own,
        # read from its page's store, checked by name before it is ended.
        net = sv.cmd({"do": "perfwatch", "seconds": 0.05}).get("network") or 0
        name = subprocess.run(["ps", "-o", "comm=", "-p", str(net)], capture_output=True, text=True).stdout.strip() if net else ""
        t.ok("the probe's network process is found", net > 0 and "WebKit.Networking" in name, (net, name))
        if net > 0 and "WebKit.Networking" in name:
            subprocess.run(["kill", "-9", str(net)])
            time.sleep(3)
            sv.cmd({"do": "select", "id": b})
            time.sleep(1)
            sv.cmd({"do": "sleep", "id": a})
            time.sleep(1)
            sv.cmd({"do": "select", "id": a})
            again = state(a)
            t.ok("after the network process ended, /app is still sent the session cookie", again and
                 {"probe_session", "probe_js"} <= set(again["server"]), again)
            t.ok("…and the kept one", again and "probe_kept" in again["server"], again)
    finally:
        sv.finish()
    return t


if __name__ == "__main__":
    t = main()
    t.done()
    sys.exit(1 if t.failed else 0)
