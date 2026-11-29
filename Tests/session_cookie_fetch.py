#!/usr/bin/env python3
"""A session cookie a single-page app's fetch sets after its page has loaded
(no page load after it) is kept through ⌘Q and a relaunch, in a store made
by identifier — a space's or profile's own, as a probe's is — where WebKit
announces no cookie change (SessionCookies.swift). Hidden probe, https on
127.0.0.1 with a certificate made for the run (loopback is taken on trust).

Build first (`./build.sh debug`), then `python3 Tests/session_cookie_fetch.py`.
Each case signs in by fetch 1.5 s after the page loaded (past the save that
the page load itself asks for), then quits 1, 3 or 10 s later, or is killed
8 s later (only the reading every few seconds can have kept it then), and
starts the same world again: the tab brought back and a fresh page must send
the cookie. Then Sign out of everything must take the file with it.
Cookie values are the run's own; only names are looked at.
"""
import os
import ssl
import subprocess
import sys
import tempfile
import threading
import time
from http.server import ThreadingHTTPServer, BaseHTTPRequestHandler
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("session-fetch")
LOGIN_DELAY = 1500
SIGNED = {"on": False}
GETS = []


class H(BaseHTTPRequestHandler):
    def log_message(self, *a): pass

    def names(self):
        return sorted(p.split("=", 1)[0].strip() for p in (self.headers.get("Cookie") or "").split(";") if "=" in p)

    def out(self, code, body=b"", headers=()):
        self.send_response(code)
        for k, v in headers: self.send_header(k, v)
        self.send_header("Content-Length", str(len(body))); self.end_headers(); self.wfile.write(body)

    def do_GET(self):
        GETS.append((time.time(), self.path, self.names()))
        if self.path.startswith("/spa"):
            js = f"""<!doctype html><title>spa</title><script>
window.result = null;
(async () => {{
  await new Promise(r => setTimeout(r, {LOGIN_DELAY}));
  await fetch('/login', {{method: 'POST', credentials: 'include', body: '{{}}'}});
  document.cookie = 'jsid=' + 'j'.repeat(20) + '; path=/; secure';
  window.result = 'signed';
}})();
</script>"""
            return self.out(200, js.encode(), [("Content-Type", "text/html")])
        if self.path.startswith("/check"):
            body = f"<!doctype html><title>check</title><script>window.got = {sv.json.dumps(','.join(self.names()))}</script>"
            return self.out(200, body.encode(), [("Content-Type", "text/html")])
        return self.out(404)

    def do_POST(self):
        self.rfile.read(int(self.headers.get("Content-Length") or 0))
        if self.path == "/login":
            # Once a run: a tab brought back that signs in again proves nothing.
            if SIGNED["on"]: return self.out(200, b"{}")
            SIGNED["on"] = True
            return self.out(200, b"{}", [("Content-Type", "application/json"),
                                         ("Set-Cookie", f"sid={'s' * 40}; Path=/; HttpOnly; Secure; SameSite=Lax")])
        return self.out(404)


folder = tempfile.mkdtemp()
key, crt = f"{folder}/k.pem", f"{folder}/c.pem"
subprocess.run(["openssl", "req", "-x509", "-newkey", "rsa:2048", "-nodes", "-keyout", key, "-out", crt, "-days", "1",
                "-subj", "/CN=127.0.0.1", "-addext", "subjectAltName=IP:127.0.0.1"], check=True, capture_output=True)
srv = ThreadingHTTPServer(("127.0.0.1", 0), H)
ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER); ctx.load_cert_chain(crt, key)
srv.socket = ctx.wrap_socket(srv.socket, server_side=True)
threading.Thread(target=srv.serve_forever, daemon=True).start()
BASE = f"https://127.0.0.1:{srv.server_port}"


def wait(id, js, within=15):
    until = time.time() + within
    while time.time() < until:
        try: got = sv.ev(id, js)
        except RuntimeError: got = None
        if got: return got
        time.sleep(0.2)
    return None


def kept_files():
    return sorted(p.name for p in Path(sv.SUPPORT).glob("session-cookies-*.json"))


def stop(how):
    if how == "quit": return sv.quit()
    for p in sv.pids(): subprocess.run(["kill", "-KILL", p])
    for _ in range(50):
        if not sv.pids(): break
        time.sleep(0.2)


def case(t, after, how="quit", expect=True, forget=False):
    tag = f"{how} {after}s: "
    SIGNED["on"] = False
    sv.setup(); sv.launch()
    id = sv.cmd({"do": "open", "url": f"{BASE}/spa"})["id"]
    t.ok(tag + "signed in by fetch", wait(id, "window.result") == "signed")
    jar = {c["name"]: c for c in sv.cmd({"do": "cookies"})["cookies"]}
    t.ok(tag + "sid is a session cookie in the jar", jar.get("sid", {}).get("session") is True, sorted(jar))
    time.sleep(after)
    stop(how)
    launched = time.time()
    sv.launch()
    # The tab brought back: its first load after the relaunch.
    time.sleep(1.5)
    first = next((names for at, path, names in GETS if at >= launched and path.startswith("/spa")), None)
    fresh = wait(sv.cmd({"do": "open", "url": f"{BASE}/check"})["id"], "window.got") or ""
    jar = {c["name"]: c for c in sv.cmd({"do": "cookies"})["cookies"]}
    sent = set(fresh.split(","))
    if expect:
        t.ok(tag + "a fresh page sends sid and jsid", {"sid", "jsid"} <= sent, fresh)
        t.ok(tag + "sid is back as a session cookie, HttpOnly, Secure",
             jar.get("sid", {}).get("session") is True and jar["sid"].get("httpOnly") and jar["sid"].get("secure"), jar.get("sid"))
        if first is not None:
            t.ok(tag + "the tab brought back sent sid with its first load", "sid" in first, first)
        else:
            print(f"  ..   {tag}no tab was brought back to load /spa")
    else:
        print(f"  ..   {tag}(not asserted) a fresh page sends {sorted(sent)}")
    if forget:
        t.ok(tag + "a file is kept for the store", len(kept_files()) == 1, kept_files())
        sv.cmd({"do": "ui", "clearsites": True})
        time.sleep(1)
        t.ok(tag + "Sign out of everything removes the file", kept_files() == [], kept_files())
        sv.quit(); sv.launch()
        fresh = wait(sv.cmd({"do": "open", "url": f"{BASE}/check"})["id"], "window.got", within=5) or ""
        t.ok(tag + "after signing out and a relaunch, nothing comes back", "sid" not in fresh.split(","), fresh)


t = sv.T()
try:
    only = os.environ.get("ONLY")
    plan = [(1, "quit", True, False), (3, "quit", True, False), (10, "quit", True, True), (8, "kill", True, False),
            (0.5, "kill", False, False)]
    for after, how, expect, forget in plan:
        if only and f"{how}{after}" not in only.split(","): continue
        case(t, after, how, expect, forget)
finally:
    t.done(); sv.finish()
sys.exit(1 if t.failed else 0)
