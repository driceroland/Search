#!/usr/bin/env python3
"""A tab a page opens while ⌘ is held goes behind (#1888).

Command palettes open their result for ⌘↵ by dispatching a ⌘-click on a
target="_blank" link they make; some rows open a window for a ⌘-click on
themselves. Safari puts those tabs behind, as it does a ⌘-clicked link's;
⇧ as well brings them forward. Build with ./build.sh debug, then
python3 Tests/command_window.py. Local fixture only, hidden world.
"""
import sys
import time
from http.server import BaseHTTPRequestHandler
from pathlib import Path
from urllib.parse import urlparse

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("command-window")


class H(BaseHTTPRequestHandler):
    def do_GET(self):
        path = urlparse(self.path).path
        if path == "/palette":
            body = """<input id="field" placeholder="Hold ⌘ and press Return">
            <div id="row" style="padding:40px;background:#ddd">Row</div>
            <a id="link" href="/linked" style="display:block;padding:40px">Link</a>
            <script>
            let n = 0;
            field.addEventListener('keydown', e => {
              if (e.key !== 'Enter' || !e.metaKey) return;
              e.preventDefault();
              const a = document.createElement('a');
              a.href = '/result' + (++n); a.target = '_blank'; a.rel = 'noopener';
              document.body.appendChild(a);
              a.dispatchEvent(new MouseEvent('click', {bubbles: true, cancelable: true, view: window,
                                                       metaKey: true, shiftKey: e.shiftKey}));
              a.remove();
            });
            row.addEventListener('click', e => { if (e.metaKey) { e.preventDefault(); window.open('/row'); } });
            </script>"""
        else:
            body = "opened " + path
        data = ("<!doctype html><meta charset=utf-8><title>t</title>" + body).encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def log_message(self, *args):
        pass


sv.srv.RequestHandlerClass = H


def tabs():
    return sv.cmd({"do": "tabs", "window": 1})["tabs"]


def active():
    return next(t for t in tabs() if t["active"])


def made(path):
    return [x for x in tabs() if urlparse(x["url"]).path == path]


def front(page):
    sv.cmd({"do": "select", "id": page, "window": 1})
    time.sleep(0.3)


def command_return(page, shift=False):
    front(page)
    sv.cmd({"do": "tap", "id": page, "selector": "#field", "window": 1})
    time.sleep(0.3)
    sv.cmd({"do": "press", "code": 36, "chars": "\r", "mods": ["cmd", "shift"] if shift else ["cmd"]})
    time.sleep(1.2)


def tap(page, selector, mods):
    front(page)
    sv.cmd({"do": "tap", "id": page, "selector": selector, "window": 1, "mods": mods})
    time.sleep(1.2)


def main():
    t = sv.T()
    try:
        sv.setup(); sv.launch()
        page = sv.page("palette")

        tap(page, "#link", ["cmd"])
        t.ok("a ⌘-clicked link opens one tab", len(made("/linked")) == 1, tabs())
        t.ok("behind, as before", active()["id"] == page, active())

        command_return(page)
        t.ok("⌘↵ in a palette opens one tab", len(made("/result1")) == 1, tabs())
        t.ok("behind, the page you were on still in front", active()["id"] == page, active())

        command_return(page, shift=True)
        t.ok("⇧⌘↵ opens one tab", len(made("/result2")) == 1, tabs())
        t.ok("in front", made("/result2") and active()["id"] == made("/result2")[0]["id"], active())

        tap(page, "#row", ["cmd"])
        t.ok("a ⌘-click on a row that opens a window opens one tab", len(made("/row")) == 1, tabs())
        t.ok("behind", active()["id"] == page, active())
    finally:
        sv.finish()
    t.done()
    return 1 if t.failed else 0


if __name__ == "__main__":
    sys.exit(main())
