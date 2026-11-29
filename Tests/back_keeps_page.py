#!/usr/bin/env python3
"""Back returns to the page as it was left, without loading it again (idea 948).

Reported on x.com (idea 948): going back reloaded the timeline, where Safari
returns to it as it was. Every way back checked here behaves as a plain
WKWebView does, so this guards Search's part of it: nothing of Search's turns
a step back into a load. Build first (`./build.sh`), then
`python3 Tests/back_keeps_page.py`. Uses the split suite's harness: started
hidden, no window made or shown, everything removed afterwards. Back is ⌘[
pressed on the app (Search's own Tab.back(), as the button and the swipe);
HOW = "key" below sends ⌫ to the page instead, WebKit's own back.

Each page counts how often the server was asked for it:
  /spa        moves with history.pushState; back is a popstate, same document
  /router     the same from a real click on a link a router takes, as X's
  /cached     left for another page (location.href) and gone back to: the
              back-forward cache brings it back, pageshow.persisted, no request
  /nostore    the same, served Cache-Control: no-store, as x.com serves its HTML
  /crosssite  the same, left for another site: back from another process
"""
import sys
import threading
import time
from collections import Counter
from http.server import ThreadingHTTPServer, BaseHTTPRequestHandler
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("back-keeps-page")
t = sv.T()
BS = "\x7f"
hits = Counter()

PAGE = """<!doctype html><title>%s</title>
<script>
window.__mark = Math.random();
window.__shown = [];
window.__pops = 0;
addEventListener('pageshow', function (e) { __shown.push(e.persisted); });
addEventListener('popstate', function () { __pops++; });
// A router's link, as React Router's: the page moves itself, unless the
// click was already taken or isn't a plain one.
addEventListener('click', function (e) {
  var a = e.target.closest && e.target.closest('a[data-router]');
  if (!a || e.defaultPrevented || e.button !== 0 || e.metaKey || e.altKey || e.ctrlKey || e.shiftKey) return;
  e.preventDefault();
  history.pushState({}, '', a.getAttribute('href'));
  window.__routed = (window.__routed || 0) + 1;
});
</script><a data-router id=post href='/router/status/1' style='display:block;padding:20px'>a post</a>
<div style='height:6000px'>%s</div>"""


class H(BaseHTTPRequestHandler):
    def do_GET(self):
        path = self.path.split("?")[0]
        hits[path] += 1
        body = (PAGE % (path, path)).encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/html")
        if path.startswith("/nostore"):
            self.send_header("Cache-Control", "no-cache, no-store, must-revalidate")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *a): pass


srv = ThreadingHTTPServer(("127.0.0.1", 0), H)
threading.Thread(target=srv.serve_forever, daemon=True).start()
BASE = f"http://127.0.0.1:{srv.server_port}"


# ⌘[ through the app, as the Back command (Search's own Tab.back()); ⌫
# straight to the page, WebKit's own back.
HOW = "cmd"


def back(id):
    if HOW == "cmd":
        sv.cmd({"do": "press", "code": 33, "chars": "[", "mods": ["cmd"]})
    else:
        sv.cmd({"do": "key", "id": id, "text": BS, "code": 51, "mods": []})
    time.sleep(1.5)


def at(id): return sv.url(sv.sp("state"), id)


def left_and_back(name, away=None):
    id = sv.sp("open", url=f"{BASE}/{name}")["resultID"]; time.sleep(1.5)
    sv.sp("select", id=id); time.sleep(0.5)
    mark = sv.ev(id, "window.scrollTo(0, 2400); window.__mark")
    # WebKit keeps where a page was only once the scroll has settled: left
    # within a few dozen milliseconds of it, a plain WKWebView comes back at
    # the top too. A hand never leaves that fast.
    time.sleep(0.5)
    # `away`: another site, so WebKit moves the page to another process
    # and keeps this one suspended for the way back.
    sv.ev(id, f"location.href = '{away or BASE}/elsewhere-{name}'; true"); time.sleep(1.5)
    t.ok(f"{name}: left for another page", at(id).endswith(f"/elsewhere-{name}"), at(id))
    back(id)
    t.ok(f"{name}: back on it", at(id).endswith(f"/{name}"), at(id))
    t.ok(f"{name}: not asked for again", hits[f"/{name}"] == 1, dict(hits))
    t.ok(f"{name}: the same document", sv.ev(id, "window.__mark") == mark, (mark, sv.ev(id, "window.__mark")))
    t.ok(f"{name}: shown from the cache", sv.ev(id, "JSON.stringify(window.__shown)") == "[false,true]",
         sv.ev(id, "JSON.stringify(window.__shown)"))
    t.ok(f"{name}: where it was left", sv.ev(id, "window.scrollY") == 2400, sv.ev(id, "window.scrollY"))


try:
    sv.setup(**{"keys.backspaceBack": True}); sv.launch()

    # An app that moves with pushState: back is the page's own popstate.
    a = sv.sp("open", url=f"{BASE}/spa")["resultID"]; time.sleep(1.5)
    sv.sp("select", id=a); time.sleep(0.5)
    mark = sv.ev(a, "window.__mark")
    sv.ev(a, "history.pushState({}, '', '/spa/status/1'); true"); time.sleep(1)
    t.ok("spa: moved with pushState", at(a).endswith("/spa/status/1"), at(a))
    back(a)
    t.ok("spa: back on the timeline", at(a).endswith("/spa"), at(a))
    t.ok("spa: a popstate, no load", sv.ev(a, "window.__pops") == 1 and hits["/spa"] == 1, (sv.ev(a, "window.__pops"), dict(hits)))
    t.ok("spa: the same document", sv.ev(a, "window.__mark") == mark, (mark, sv.ev(a, "window.__mark")))

    # The same with a real click on a router's link, as on X's timeline.
    b = sv.sp("open", url=f"{BASE}/router")["resultID"]; time.sleep(1.5)
    sv.sp("select", id=b); time.sleep(0.5)
    mark = sv.ev(b, "window.__mark")
    sv.cmd({"do": "tap", "id": b, "selector": "#post"}); time.sleep(1.5)
    t.ok("router: the click moved the page itself", at(b).endswith("/router/status/1") and sv.ev(b, "window.__routed") == 1,
         (at(b), sv.ev(b, "window.__routed"), dict(hits)))
    back(b)
    t.ok("router: back where it was", at(b).endswith("/router"), at(b))
    t.ok("router: a popstate, no load", sv.ev(b, "window.__pops") == 1 and hits["/router"] == 1 and hits["/router/status/1"] == 0,
         (sv.ev(b, "window.__pops"), dict(hits)))
    t.ok("router: the same document", sv.ev(b, "window.__mark") == mark, (mark, sv.ev(b, "window.__mark")))

    left_and_back("cached")
    left_and_back("nostore")
    left_and_back("crosssite", away=BASE.replace("127.0.0.1", "localhost"))
finally:
    sv.finish()
    srv.shutdown()
t.done()
sys.exit(1 if t.failed else 0)
