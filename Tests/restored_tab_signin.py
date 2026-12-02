#!/usr/bin/env python3
"""A tab brought back at launch is sent the sign-in it had at quit, on its
very first request (idea 1518).

cookies_survive_quit.py opens a new page after the relaunch; a restored tab
is loaded by the launch itself, which is where a session cookie set back
from the file a moment late would be missed: the site then answers its
signed-out page, and may clear the rest of the sign-in with it.

Build first (`./build.sh debug`), then `python3 Tests/restored_tab_signin.py`.
Hidden probe, local test server, made-up cookie values only.
"""
import sys
import threading
import time
from http.server import ThreadingHTTPServer, BaseHTTPRequestHandler
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("restored-signin")

seen = []  # (path, Cookie header) of every /app request, in order


class H(BaseHTTPRequestHandler):
    def do_GET(self):
        head = []
        if self.path.startswith("/set"):
            mark = self.path.split("?", 1)[1]
            # LinkedIn-like: a long-lived sign-in and a session one.
            head = [("Set-Cookie", f"keep={mark}; Max-Age=31536000; Path=/; HttpOnly"),
                    ("Set-Cookie", f"sess={mark}; Path=/; HttpOnly")]
            body = "<!doctype html><title>set</title>signed in"
        else:
            seen.append((self.path, self.headers.get("Cookie") or ""))
            body = "<!doctype html><title>app</title><p>feed</p>"
        self.send_response(200)
        self.send_header("Content-Type", "text/html")
        self.send_header("Cache-Control", "no-store")
        for k, v in head: self.send_header(k, v)
        self.end_headers(); self.wfile.write(body.encode())

    def log_message(self, *a): pass


srv = ThreadingHTTPServer(("127.0.0.1", 0), H)
threading.Thread(target=srv.serve_forever, daemon=True).start()
BASE = f"http://127.0.0.1:{srv.server_port}"


def wait_for(cond, within=15):
    until = time.time() + within
    while time.time() < until:
        got = cond()
        if got: return got
        time.sleep(0.1)
    return None


def case(t, mark, after):
    sv.setup()
    sv.launch()
    # Tabs of the session (not the bench's own, which aren't kept), the
    # last in front at quit, as the LinkedIn tab was: the one loaded at launch.
    id = sv.sp("open", url=f"{BASE}/set?{mark}")["resultID"]
    wait_for(lambda: sv.ev(id, "document.title") == "set")
    sv.sp("open", url=f"{BASE}/app?{mark}")
    t.ok(f"{mark}: the page was sent the sign-in before quitting",
         wait_for(lambda: any(p == f"/app?{mark}" and f"sess={mark}" in c for p, c in seen)), seen)
    time.sleep(after)
    sv.sp("save")
    sv.quit()
    seen.clear()
    sv.launch()
    first = wait_for(lambda: next((s for s in seen if s[0] == f"/app?{mark}"), None), within=20)
    t.ok(f"{mark}: the restored tab loaded at launch", first is not None,
         [(x["url"], x["loading"]) for x in sv.cmd({"do": "tabs"})["tabs"]])
    if first:
        t.ok(f"{mark}: its first request carried the session cookie", f"sess={mark}" in first[1], first)
        t.ok(f"{mark}: and the long-lived one", f"keep={mark}" in first[1], first)


def main():
    t = sv.T()
    try:
        case(t, "slow", 8)
        case(t, "fast", 0)
    finally:
        t.done(); sv.finish()
    sys.exit(1 if t.failed else 0)


if __name__ == "__main__":
    main()
