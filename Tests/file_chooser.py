#!/usr/bin/env python3
"""A page's file input asks for a file, in a hidden probe (#1899).

Build first (`./build.sh`), then `python3 Tests/file_chooser.py` from a
worktree. It uses the split suite's harness: started hidden, in a world of
its own, everything removed afterwards. No window is made or shown, and no
open panel either: a test run answers a page's file chooser as cancelled
and notes that it was asked (Dialogs.askedInTest), which is what is read.

Each page is clicked for real (the bench's `tap`, a trusted click):
  /plain   the input itself
  /button  a button calling click() on a hidden input, as most upload
           buttons do (Apple's among them)
  /label   a label for a hidden input
  /picker  a button calling showPicker()
and the ways upload areas of bigger sites are built (#1899, Apple
Business):
  /shadow    the input inside a custom element's shadow root, its button
             there too
  /made      an input made on the click, never put in the page, clicked
  /madeIn    the same, put in the page, clicked, taken out
  /dir       webkitdirectory, /accept a list of types, /multiple
  /dialog    a label in a modal <dialog>
  /pointer   click() on pointerdown rather than click
  /later     click() 300 ms after the click, /fetched after a fetch
  /frame     the button in a frame from another site
and, as a control, /script calls click() with no click at all, which
WebKit refuses: nothing asked.
"""
import sys
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
import threading

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("file-chooser")

PAGES = {
    "/plain": "<input type=file id=go style='display:block;width:300px;height:60px'>",
    "/button": "<input type=file id=f style='display:none'><button id=go style='width:300px;height:60px' onclick=\"document.getElementById('f').click()\">Upload</button>",
    "/label": "<input type=file id=f hidden><label id=go for=f style='display:block;width:300px;height:60px;background:#eee'>Upload</label>",
    "/picker": "<input type=file id=f style='display:none'><button id=go style='width:300px;height:60px' onclick=\"document.getElementById('f').showPicker()\">Upload</button>",
    "/shadow": "<up-load id=go style='display:block;width:300px;height:60px'></up-load><script>customElements.define('up-load', class extends HTMLElement { constructor() { super(); const r = this.attachShadow({mode: 'closed'}); r.innerHTML = \"<input type=file style='display:none'><button style='width:300px;height:60px'>Upload</button>\"; r.querySelector('button').onclick = () => r.querySelector('input').click() } })</script>",
    "/made": "<button id=go style='width:300px;height:60px' onclick=\"const i = document.createElement('input'); i.type = 'file'; i.click()\">Upload</button>",
    "/madeIn": "<button id=go style='width:300px;height:60px' onclick=\"const i = document.createElement('input'); i.type = 'file'; i.style.display = 'none'; document.body.append(i); i.click(); i.remove()\">Upload</button>",
    "/dir": "<input type=file webkitdirectory id=go style='display:block;width:300px;height:60px'>",
    "/accept": "<input type=file accept='.pdf,.png,.jpg,image/jpeg,application/pdf' id=go style='display:block;width:300px;height:60px'>",
    "/multiple": "<input type=file multiple id=go style='display:block;width:300px;height:60px'>",
    "/dialog": "<dialog id=d><input type=file id=f hidden><label id=go for=f style='display:block;width:300px;height:60px;background:#eee'>Upload</label></dialog><script>document.getElementById('d').showModal()</script>",
    "/pointer": "<input type=file id=f style='display:none'><div id=go style='width:300px;height:60px;background:#eee' onpointerdown=\"document.getElementById('f').click()\">Upload</div>",
    "/later": "<input type=file id=f style='display:none'><button id=go style='width:300px;height:60px' onclick=\"setTimeout(() => document.getElementById('f').click(), 300)\">Upload</button>",
    "/fetched": "<input type=file id=f style='display:none'><button id=go style='width:300px;height:60px' onclick=\"fetch('/ok').then(() => document.getElementById('f').click())\">Upload</button>",
    "/frame": "<iframe id=go src='FRAME/inner' style='width:320px;height:80px;border:0'></iframe>",
    "/inner": "<input type=file id=f style='display:none'><button style='position:fixed;inset:0;width:100%;height:100%' onclick=\"document.getElementById('f').click()\">Upload</button>",
    "/ok": "ok",
    "/script": "<input type=file id=f style='display:none'><script>setTimeout(function(){ document.getElementById('f').click() }, 300)</script>",
}


class H(BaseHTTPRequestHandler):
    def do_GET(self):
        page = PAGES.get(self.path, "").replace("FRAME", OTHER)
        body = ("<!doctype html><title>upload</title><body style='margin:40px'>" + page).encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/html")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *a): pass


srv = ThreadingHTTPServer(("127.0.0.1", 0), H)
threading.Thread(target=srv.serve_forever, daemon=True).start()
BASE = f"http://127.0.0.1:{srv.server_port}"
# Another site for the frame: the same server under another name.
OTHER = f"http://localhost:{srv.server_port}"


def asked():
    return [d for d in sv.cmd({"do": "probe"}).get("dialogs", []) if d.startswith("Choose a file")]


t = sv.T()
try:
    sv.setup(); sv.launch()
    for path in ["/plain", "/button", "/label", "/picker", "/shadow", "/made", "/madeIn", "/dir", "/accept",
                 "/multiple", "/dialog", "/pointer", "/later", "/fetched", "/frame"]:
        tab = sv.sp("open", url=BASE + path)["resultID"]; time.sleep(1.5)
        sv.sp("select", id=tab); time.sleep(0.5)
        before = len(asked())
        tapped = sv.cmd({"do": "tap", "id": tab, "selector": "#go"}); time.sleep(1.2)
        now = asked()
        t.ok(f"{path}: a click asks for a file", len(now) == before + 1, (tapped, now))
    before = len(asked())
    tab = sv.sp("open", url=BASE + "/script")["resultID"]; time.sleep(1.5)
    sv.sp("select", id=tab); time.sleep(1)
    t.ok("/script: no click, nothing asked", len(asked()) == before, asked())
finally:
    sv.finish()
    srv.shutdown()
t.done()
sys.exit(1 if t.failed else 0)
