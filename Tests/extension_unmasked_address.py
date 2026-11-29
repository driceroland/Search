#!/usr/bin/env python3
"""An extension's script in the page's own world reads its own address as in
Chrome, not webkit-masked-url://hidden/ (#1727), in a hidden probe.

Build first (`./build.sh`), then `python3 Tests/extension_unmasked_address.py`.
It runs a copy of build/Search.app under a bundle id of its own, in a world
of its own with split_view.py's harness, started hidden; the copy, its
WebKit folders and the world are removed afterwards.

FrankerFaceZ's content script adds <script src="<its address>/web/avalon.js">
to Twitch; that webpack bundle finds its other files from
document.currentScript.src, which WebKit gave the page masked, so its
stylesheets, font and chunks pointed nowhere. Served here: a page with no
policy, and one whose script-src refuses the extension (the browser runs the
script for it, ExtensionPageScript.swift). What is checked:

- the content script's web-accessible script, in the page's world, reads its
  own address from document.currentScript.src, and the stylesheet it adds
  from there applies;
- read again by the page later, the loaded element's src is the same (as in
  Chrome);
- a file of the extension's that isn't web-accessible (it never loads) stays
  masked to the page;
- a script element the page itself adds with the extension's address stays
  masked, and a page without the extension's script hears no answer;
- the same in a page whose policy refuses the script.
"""
import json
import shutil
import subprocess
import sys
import tempfile
import threading
import time
from http.server import ThreadingHTTPServer, BaseHTTPRequestHandler
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("ext-unmasked")
BUNDLE = "com.officecommun.search.extunmasked"
LSREGISTER = "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
work = Path(tempfile.mkdtemp(prefix="search-extunmasked-"))


class Site(BaseHTTPRequestHandler):
    def do_GET(self):
        body = b"<!doctype html><title>t</title><p id=styled>page</p><script nonce=abc>window.pageOwn = 1;</script>"
        self.send_response(200)
        self.send_header("Content-Type", "text/html")
        if self.path.startswith("/strict"):
            self.send_header("Content-Security-Policy", "script-src 'nonce-abc'")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *a):
        pass


FILES = {
    "manifest.json": json.dumps({
        "manifest_version": 3, "name": "Unmasked", "version": "1.0",
        "background": {"service_worker": "sw.js"},
        "content_scripts": [{"matches": ["http://127.0.0.1/*"], "js": ["cs.js"], "run_at": "document_idle"}],
        "web_accessible_resources": [{"resources": ["web/*"], "matches": ["http://127.0.0.1/*"]}],
    }),
    "sw.js": "chrome.runtime.onMessage.addListener(() => {});",
    # webpack's automatic public path, in short: the folder of
    # document.currentScript.src, and a stylesheet from there.
    "web/page.js": """
const here = document.currentScript.src;
document.documentElement.dataset.read = here;
const base = here.replace(/\\/[^\\/]+$/, "/");
const link = document.createElement("link");
link.rel = "stylesheet";
link.href = base + "style.css";
link.addEventListener("load", () => { document.documentElement.dataset.sheet = "load"; });
link.addEventListener("error", () => { document.documentElement.dataset.sheet = "error"; });
document.head.appendChild(link);
""",
    "web/style.css": "#styled { color: rgb(1, 2, 3); }",
    "hidden.js": "document.documentElement.dataset.hidden = 'ran';",
    "cs.js": """
const add = (file, tag) => {
  const s = document.createElement("script");
  s.src = chrome.runtime.getURL(file);
  s.id = "ext-" + tag;
  s.addEventListener("load", () => { document.documentElement.dataset["load" + tag] = "load"; });
  s.addEventListener("error", () => { document.documentElement.dataset["load" + tag] = "error"; });
  (document.head || document.documentElement).appendChild(s);
};
add("web/page.js", "One");
add("hidden.js", "Two");
""",
}

LOOK = "JSON.stringify(Object.assign({}, document.documentElement.dataset))"
COLOR = "getComputedStyle(document.getElementById('styled')).color"


def probe_copy():
    """build/Search.app under a bundle id of its own, signed ad hoc."""
    app = work / "Search.app"
    shutil.copytree(Path(sv.ROOT, "build", "Search.app"), app, symlinks=True)
    subprocess.run(["/usr/libexec/PlistBuddy", "-c", f"Set :CFBundleIdentifier {BUNDLE}", str(app / "Contents/Info.plist")], check=True)
    (app / "Contents/embedded.provisionprofile").unlink(missing_ok=True)
    subprocess.run(["codesign", "-f", "-s", "-", "--entitlements", str(Path(sv.ROOT, "Search.entitlements")), "--deep", str(app)],
                   check=True, capture_output=True)
    return str(app)


def loaded(match, within=60):
    end = time.time() + within
    while time.time() < end:
        ext = next((x for x in sv.cmd({"do": "extensions"})["extensions"] if match(x) and x["loaded"]), None)
        if ext:
            return ext
        time.sleep(0.5)
    return None


def look(tid, within=10, until=lambda d: False):
    end = time.time() + within
    found = {}
    while time.time() < end:
        found = json.loads(sv.ev(tid, LOOK) or "{}")
        if until(found):
            break
        time.sleep(0.3)
    return found


def check(t, tid, own, where):
    d = look(tid, within=20, until=lambda d: "loadOne" in d and "loadTwo" in d and "sheet" in d)
    t.ok(f"{where}: the page-world script reads its own address from currentScript.src",
         d.get("read") == own + "web/page.js", d)
    t.ok(f"{where}: the stylesheet it adds from there loads", d.get("sheet") == "load", d)
    color = sv.ev(tid, COLOR)
    t.ok(f"{where}: and its style applies", color == "rgb(1, 2, 3)", color)
    later = sv.ev(tid, "document.getElementById('ext-One').src")
    t.ok(f"{where}: the loaded element's src reads the same to the page later", later == own + "web/page.js", later)
    hidden = sv.ev(tid, "document.getElementById('ext-Two').src")
    t.ok(f"{where}: a file that isn't web-accessible never loads, and stays masked",
         d.get("loadTwo") == "error" and "hidden" not in d and hidden.startswith("webkit-masked-url:"), (d, hidden))
    mine = sv.ev(tid, "(() => { const s = document.createElement('script'); s.src = "
                      f"'{own}web/style.css'; s.type = 'text/plain'; document.body.appendChild(s); return s.src; }})()")
    t.ok(f"{where}: a script element the page adds itself with the address stays masked",
         mine.startswith("webkit-masked-url:"), mine)


def main():
    t = sv.T()
    site = ThreadingHTTPServer(("127.0.0.1", 0), Site)
    threading.Thread(target=site.serve_forever, daemon=True).start()
    base = f"http://127.0.0.1:{site.server_port}"
    folder = work / "ext"
    for name, body in FILES.items():
        (folder / name).parent.mkdir(parents=True, exist_ok=True)
        (folder / name).write_text(body)
    sv.APP = probe_copy()
    try:
        sv.setup()
        sv.launch()
        sv.cmd({"do": "ext-folder", "path": str(folder), "yes": True})
        ext = loaded(lambda x: x["name"] == "Unmasked", 15)
        t.ok("the extension loads", ext is not None)
        if not ext:
            return t
        own = f"chrome-extension://{ext['id']}/"

        tid = sv.sp("open", url=base + "/plain")["resultID"]
        time.sleep(4)
        check(t, tid, own, "no policy")

        tid = sv.sp("open", url=base + "/strict")["resultID"]
        time.sleep(4)
        check(t, tid, own, "a policy that refuses it")
    finally:
        sv.finish()
        site.shutdown()
        for kind in ("WebKit", "Caches", "HTTPStorages"):
            shutil.rmtree(Path.home() / "Library" / kind / BUNDLE, ignore_errors=True)
        subprocess.run([LSREGISTER, "-u", str(work / "Search.app")], capture_output=True)
        shutil.rmtree(work, ignore_errors=True)
    return t


if __name__ == "__main__":
    t = main()
    t.done()
    sys.exit(1 if t.failed else 0)
