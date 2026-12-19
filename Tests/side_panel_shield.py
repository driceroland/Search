#!/usr/bin/env python3
"""The blocker in the side panel, as in a tab (#2660), in a hidden probe.

Build first (`./build.sh`), then `python3 Tests/side_panel_shield.py`. It uses
the split suite's harness in a world of its own (side-panel-shield): started
hidden, no window shown, everything removed afterwards.

A page of its own server asks for a resource your own filter blocks
(`blocked-audit-resource`, as in the report), and the server counts who got
through: a tab, a website in the side panel, and the panel again once the
blocker is paused for the site. Before the fix the panel's page was never
given the blocker's lists, and loaded what every tab blocked.
"""
import subprocess
import sys
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("side-panel-shield")
t = sv.T()
hits = {}


class Site(BaseHTTPRequestHandler):
    def do_GET(self):
        path, _, query = self.path.partition("?")
        if path in ("/blocked-audit-resource", "/control"):
            key = query if path == "/blocked-audit-resource" else "control-" + query
            hits[key] = hits.get(key, 0) + 1
            body, kind = b"ok", "text/plain"
        else:
            who = query or "page"
            body = (f"<!doctype html><title>shield</title><p>{who}</p>"
                    f"<img src='/control?{who}'><img src='/blocked-audit-resource?{who}'>").encode()
            kind = "text/html"
        self.send_response(200); self.send_header("Content-Type", kind)
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", str(len(body))); self.end_headers(); self.wfile.write(body)

    def log_message(self, *a): pass


server = ThreadingHTTPServer(("127.0.0.1", 0), Site)
threading.Thread(target=server.serve_forever, daemon=True).start()
SITE = f"http://127.0.0.1:{server.server_port}"


def panel(action="state", **f): return sv.cmd({"do": "sidepanel", "action": action, **f})
def loaded(who, wait=6):
    """Whether who's page asked the server for the blocked resource, once its page is in."""
    for _ in range(int(wait / 0.25)):
        if hits.get(who): return True
        time.sleep(0.25)
    return False


try:
    sv.setup(sidebar=True, shield=True, **{"panel.sites": True, "shield.custom": True})
    subprocess.run(["defaults", "write", sv.SUITE, "shield.myFilters", "-string", "||127.0.0.1^*blocked-audit-resource"])
    sv.launch(); time.sleep(3)

    # A tab first: the filter at work at all.
    sv.cmd({"do": "open", "url": f"{SITE}/?tab"}); time.sleep(3)
    t.ok("a tab's page loads (its control image came)", loaded("control-tab"), hits)
    t.ok("a tab doesn't load what your filter blocks", not loaded("tab", wait=2), hits)

    panel("site", url=f"{SITE}/?panel")
    time.sleep(1)
    st = panel()
    t.ok("the site is in the side panel", st.get("content", {}).get("kind") == "site", st)
    t.ok("the panel's page loads (its control image came)", loaded("control-panel"), hits)
    t.ok("the side panel doesn't load what your filter blocks either", not loaded("panel", wait=2), hits)

    # Going on to another page there: tuned for it as well.
    panel("eval", js=f"location.href = '{SITE}/?onward'; 1")
    t.ok("the panel's next page loads", loaded("control-onward"), hits)
    t.ok("nor does the panel's next page", not loaded("onward", wait=2), hits)
finally:
    sv.finish()
    t.done()
    server.shutdown()
    sys.exit(1 if t.failed else 0)
