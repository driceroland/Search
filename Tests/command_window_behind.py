#!/usr/bin/env python3
"""A tab a page opens for a click or key with ⌘ held goes behind (#1888).

A command palette opens its result for ⌘↵ by clicking a target=_blank link
of its own; WebKit tells Search no key was held for that click, and the tab
came to the front, where Safari leaves it behind as for a ⌘-click on a link.
With ⇧ as well it comes forward. Build with ./build.sh debug, then
python3 Tests/command_window_behind.py. Local fixture only, hidden world.
"""
import sys
import time
from http.server import BaseHTTPRequestHandler
from pathlib import Path
from urllib.parse import urlparse

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("command-window-behind")


class H(BaseHTTPRequestHandler):
    def do_GET(self):
        path = urlparse(self.path).path
        if path == "/palette":
            body = """<div id="row" style="padding:40px;background:#ddd">Result</div>
            <input id="field" placeholder="⌘↵">
            <a id="link" href="/link" target="_blank" style="display:block;padding:40px">Link</a>
            <script>
            let n = 0;
            function open(path, e) {
              const a = document.createElement('a');
              a.href = path + '-' + (++n); a.target = '_blank'; a.rel = 'noopener';
              document.body.appendChild(a);
              a.dispatchEvent(new MouseEvent('click', {bubbles: true, cancelable: true, view: window,
                                                       metaKey: e.metaKey, shiftKey: e.shiftKey}));
              a.remove();
            }
            row.addEventListener('click', e => open('/row', e));
            field.addEventListener('keydown', e => { if (e.key === 'Enter' && e.metaKey) { e.preventDefault(); open('/field', e); } });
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


def tap(tab, selector, **options):
    sv.cmd({"do": "select", "id": tab, "window": 1})
    time.sleep(0.2)
    sv.cmd({"do": "tap", "id": tab, "selector": selector, "window": 1, **options})
    time.sleep(1)


def active():
    return next(t for t in tabs() if t["active"])


def opened(prefix):
    return [x for x in tabs() if urlparse(x["url"]).path.startswith(prefix)]


def check(t, what, prefix, count, behind, page):
    made = opened(prefix)
    t.ok(f"{what}: one tab", len(made) == count, [x["url"] for x in tabs()])
    front = active()["id"]
    t.ok(f"{what}: " + ("behind, the page stays in front" if behind else "in front"),
         front == page if behind else (made and front == made[-1]["id"]), active()["url"])


def main():
    t = sv.T()
    try:
        sv.setup(); sv.launch()
        page = sv.page("palette")
        tap(page, "#row", mods=["cmd"])
        check(t, "a row the page opens for a ⌘-click", "/row", 1, True, page)
        tap(page, "#row", mods=["cmd", "shift"])
        check(t, "with ⇧ as well", "/row", 2, False, page)
        tap(page, "#row")
        check(t, "a plain click", "/row", 3, False, page)
        tap(page, "#field")
        k = sv.cmd({"do": "keyeq", "chars": "\r", "code": 36})
        time.sleep(1)
        check(t, f"⌘↵ in the page's own field ({k.get('firstPass')})", "/field", 1, True, page)
        tap(page, "#link")
        check(t, "a plain click on a target=_blank link", "/link", 1, False, page)
        tap(page, "#link", mods=["cmd"])
        check(t, "a ⌘-click on it", "/link", 2, True, page)
    finally:
        sv.finish()
    t.done()
    return 1 if t.failed else 0


if __name__ == "__main__":
    sys.exit(main())
