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
Buttons (ideas 2503, 2227), with the blocker on, each opening the other site:
- a button's window.open in the click, after a fetch of 1.5 s, as an empty
  window sent there afterwards, or by a form posted to _blank; an
  <a href="#"> and a role=button with words; an address written out with no
  link; a button in a frame of a third site: all open;
- a sheet over the page, with a role of button or not, a player's button over
  its video, a button with no words, a hidden one, a link to the site's own
  page that opens the ad beside it, a plain box: refused;
- once a page tried one from a plain box, its buttons are refused too.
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
# A third site, for a frame: the same server by another loopback name.
THIRD = f"http://third.localhost:{PORT}"

# name: the element, pressed by #name. data-how says how its window opens.
ASKED = {
    "button": '<button id=button>Log in to your site</button>',
    "fetched": '<button id=fetched data-how=fetch>Open dashboard</button>',
    "blank": '<button id=blank data-how=blank>Pay now</button>',
    "form": f'<form target=_blank method=post action="{OTHER}/opened-form"><button id=form data-how=none>Pay the bill</button></form>',
    "formjs": '<button id=formjs data-how=form>Pay by card</button>',
    "hash": '<a id=hash href="#">Manage</a>',
    "role": '<div id=role role=button><b>Open site</b></div>',
    "address": f'<div>Go to: <span id=address>{OTHER}/opened-address</span></div>',
    "centre": '<button id=centre style="position:absolute;left:150px;top:60px;width:200px;height:80px">Open wallet</button>',
    "submit": '<input id=submit type=button value="Visit site">',
    "slotted": '<div id=slotted style="width:200px">Open console</div><script>'
               'document.getElementById("slotted").attachShadow({mode: "open"}).innerHTML = "<button style=width:200px;height:60px><slot></slot></button>"</script>',
}
AD = {
    "sheet": '<div id=sheet role=button style="position:fixed;inset:0;height:auto;z-index:9">Play</div>',
    "glass": '<div id=glass style="position:fixed;inset:0;height:auto;z-index:9"></div>',
    "player": '<div style="position:relative;height:200px"><video style="width:300px;height:200px"></video>'
              '<button id=player style="position:absolute;left:100px;top:80px">Play</button></div>',
    "wordless": '<button id=wordless style="width:60px;height:60px"></button>',
    "unseen": '<button id=unseen style="opacity:0;width:200px;height:60px">Play</button>',
    "ownlink": f'<a id=ownlink href="{SITE}/episode-2">Next</a>',
    "box": '<div id=box>Watch</div>',
    "faint": '<button id=faint style="opacity:0.02;width:200px;height:60px">Play</button>',
    "clear": '<button id=clear style="color:transparent;background:none;border:0;width:200px;height:60px">Play</button>',
    "aria": '<button id=aria aria-label="Play" style="width:60px;height:60px"></button>',
    "reader": '<button id=reader style="background:none;border:0;width:200px;height:60px">'
              '<span style="position:absolute;width:1px;height:1px;overflow:hidden">Play</span></button>',
    "stretched": '<style>#stretched>button{position:absolute;left:0;top:0}#stretched>button::after{content:"";position:fixed;inset:0}</style>'
                 '<div id=stretched style="height:300px"><button>Play</button></div>',
    "address-glass": f'<div id=address-glass style="position:fixed;inset:0;color:transparent">{OTHER}/opened-x</div>',
}


def shape(name, body, then=""):
    """A page with one thing to press; the whole page listens, as a
    pop-under network's script does."""
    return f"""<!doctype html><meta charset=utf-8><title>{name}</title>
<style>div, a, button {{ font-size: 26px }} #box {{ height: 70px; background: #eee }}</style>
{body}{then}
<script>
const to = (n) => '{OTHER}/opened-' + n;
document.addEventListener('click', async (e) => {{
  const el = e.target.closest('[id]'); if (!el) return;
  const how = el.dataset.how;
  if (how === 'none') return;
  if (how === 'fetch') {{ await fetch('/slow'); window.open(to(el.id), '_blank'); return; }}
  if (how === 'blank') {{ const w = window.open('', '_blank'); await fetch('/slow'); w.location.href = to(el.id); return; }}
  if (how === 'form') {{
    const f = document.createElement('form'); f.method = 'post'; f.target = '_blank'; f.action = to(el.id);
    document.body.append(f); f.submit(); return;
  }}
  window.open(to(el.id), '_blank');
}});
</script>"""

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
    def do_POST(self):
        self.rfile.read(int(self.headers.get("Content-Length") or 0))
        self.do_GET()

    def do_GET(self):
        path = urlparse(self.path).path
        name = path.rpartition("/")[2]
        body = PAGE if path == "/page" else f"<!doctype html><title>{path}</title>{path}"
        if path == "/slow":
            time.sleep(1.5)
        elif path.startswith("/shape/"):
            body = shape(name, {**ASKED, **AD}[name])
        elif path == "/framed":
            body = f'<!doctype html><title>framed</title><iframe id=frame src="{THIRD}/shape/centre" width=500 height=200></iframe>'
        elif path == "/both":
            body = shape("both", AD["box"] + ASKED["button"])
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

        def visit(path):
            page = sv.cmd({"do": "split", "action": "open", "url": SITE + path})["resultID"]
            time.sleep(1.5)
            return page

        for name in ASKED:
            page = visit(f"/shape/{name}")
            press(page, f"#{name}")
            time.sleep(1.5)
            t.ok(f"asked for, {name}: opens", len(opened(name)) == 1, sv.cmd({"do": "popups", "id": page}))
        for name in AD:
            page = visit(f"/shape/{name}")
            press(page, f"#{name}")
            t.ok(f"pop-under, {name}: refused", not opened(name), opened(name))

        before = len(opened("centre"))
        page = visit("/framed")
        press(page, "#frame")
        t.ok("a button in a third site's frame: opens", len(opened("centre")) == before + 1,
             sv.cmd({"do": "popups", "id": page}))

        page = visit("/both")
        press(page, "#box")
        before = len(opened("button"))
        press(page, "#button")
        t.ok("a page that tried a pop-under: its buttons are refused too", len(opened("button")) == before)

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
