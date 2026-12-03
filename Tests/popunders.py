#!/usr/bin/env python3
"""Pop-unders refused wherever Block Ads and Trackers is on (#2025), in a
hidden probe.

Build first (`./build.sh`), then `python3 Tests/popunders.py`. The app
starts hidden in a world of its own (see split_view.use), is driven through
./bench's socket, and is quit; its world is removed afterwards. Local pages
only. Clicks are `tap`'s trusted ones; the page's windows are opened by its
own click handlers, as a pop-under network's are.

Pages on http://localhost:PORT are "the site"; http://127.0.0.1:PORT is
another site, the ad's.

With the blocker on:
- a click on nothing in particular that opens a tab for another site: refused,
  and the tab's sign keeps it, to open from there;
- a click that opens a page on the site itself: opens;
- a link to the other site, target=_blank: opens;
- a link whose own handler opens its address with window.open: opens;
- a window opened with a size (a sign-in window): opens;
- the same pop-under on a site allowed pop-ups (Always Allow): opens.
With the blocker off in Settings, or paused for the site, the pop-under
opens, as before.
"""
import subprocess
import sys
import time
from http.server import BaseHTTPRequestHandler
from pathlib import Path
from urllib.parse import urlparse

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("popunders")
PORT = sv.srv.server_port
SITE = f"http://localhost:{PORT}"
OTHER = f"http://127.0.0.1:{PORT}"

PAGE = f"""<!doctype html><meta charset=utf-8><title>video</title>
<style>div, a {{ display: block; height: 70px; margin: 6px; font-size: 30px; background: #eee }}</style>
<div id=video data-open="{OTHER}/opened-ad">the video</div>
<div id=own data-open="{SITE}/opened-own">more from this site</div>
<a id=link target=_blank href="{OTHER}/opened-link">a link to another site</a>
<a id=scripted href="{OTHER}/opened-scripted">a link opened by its own script</a>
<div id=signin data-open="{OTHER}/opened-signin" data-size="width=480,height=600">sign in with another site</div>
<script>
for (const el of document.querySelectorAll('[data-open]')) {{
  el.addEventListener('click', () => window.open(el.dataset.open, '_blank', el.dataset.size || ''));
}}
document.getElementById('scripted').addEventListener('click', (e) => {{
  e.preventDefault(); window.open(e.currentTarget.href, '_blank');
}});
</script>"""


class H(BaseHTTPRequestHandler):
    def do_GET(self):
        path = urlparse(self.path).path
        body = PAGE if path == "/page" else f"<!doctype html><title>{path}</title>{path}"
        data = body.encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/html")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def log_message(self, *args):
        pass


sv.srv.RequestHandlerClass = H


def opened(name):
    return [t for t in sv.cmd({"do": "tabs"})["tabs"] if urlparse(t["url"]).path == f"/opened-{name}"]


def press(page, selector):
    sv.cmd({"do": "select", "id": page})
    time.sleep(0.4)
    sv.cmd({"do": "tap", "id": page, "selector": selector})
    time.sleep(1.5)


def fresh():
    page = sv.cmd({"do": "split", "action": "open", "url": f"{SITE}/page"})["resultID"]
    time.sleep(1.5)
    return page


def main():
    t = sv.T()
    try:
        sv.setup(shield=True); sv.launch()

        page = fresh()
        press(page, "#video")
        st = sv.cmd({"do": "popups", "id": page})
        t.ok("a click on the video opens no tab for another site", not opened("ad"))
        t.ok("the tab's sign keeps it", st["blocked"] == [f"{OTHER}/opened-ad"], st)
        sv.cmd({"do": "popups", "id": page, "action": "open", "index": 0})
        time.sleep(1.5)
        t.ok("Open from the sign opens it", len(opened("ad")) == 1)

        for selector, name, what in [
            ("#own", "own", "a click opening a page on the site itself"),
            ("#link", "link", "a link to another site, target=_blank"),
            ("#scripted", "scripted", "a link whose own script opens its address"),
        ]:
            page = fresh()
            press(page, selector)
            t.ok(f"{what}: opens", len(opened(name)) == 1, sv.cmd({"do": "popups", "id": page}))

        # A window with a size opens in a window of its own (Settings ›
        # pop-up windows), or a small window, not a tab of this one.
        page = fresh()
        press(page, "#signin")
        ws = sv.cmd({"do": "windows"})
        anywhere = ws.get("littles", []) + [u for w in ws.get("windows", []) for u in w.get("tabs", [])]
        t.ok("a window opened with a size (a sign-in window): opens",
             any(urlparse(u).path == "/opened-signin" for u in anywhere),
             (anywhere, sv.cmd({"do": "popups", "id": page})))

        # Always Allow for the site: its pop-unders open too.
        page = fresh()
        sv.cmd({"do": "popups", "id": page, "action": "allow"})
        before = len(opened("ad"))
        press(page, "#video")
        t.ok("on a site allowed pop-ups, it opens", len(opened("ad")) == before + 1)
        sv.quit()

        sv.setup(shield=False); sv.launch()
        page = fresh()
        press(page, "#video")
        t.ok("with the blocker off, it opens as before", len(opened("ad")) == 1)
        sv.quit()

        sv.setup(shield=True)
        subprocess.run(["defaults", "write", sv.SUITE, "shield.paused", "-array", "localhost"], check=True)
        sv.launch()
        page = fresh()
        press(page, "#video")
        t.ok("with the blocker paused for the site, it opens as before", len(opened("ad")) == 1)
        sv.quit()
    finally:
        t.done(); sv.finish()
    return 1 if t.failed else 0


if __name__ == "__main__":
    if sys.platform != "darwin":
        sys.exit("Tests/popunders.py requires macOS and a built Search.app")
    sys.exit(main())
