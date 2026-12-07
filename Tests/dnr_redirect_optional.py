#!/usr/bin/env python3
"""A redirect rule whose regex has a choice and an optional part, as \\1, \\2…
name its groups (#1776, again with Clickbait Remover for YouTube 2.0).

Build first (`./build.sh`), then `python3 Tests/dnr_redirect_optional.py`. A
small extension of its own sets the four dynamic rules Clickbait Remover 2.0
sets, against a server on this Mac. Each of its three redirect rules is of
this shape (its landscape-cover rule, here):

    ^http://localhost:PORT/(vi|vi_webp)/([^/]+)/(?:default|hqdefault|mqdefault|sddefault|hq720)(?:_custom_[0-9]+)?\\.(jpg|webp)(.*)
    -> http://localhost:PORT/\\1/\\2/hq1.\\3\\4

The choices are split into one rule each, as before (dnr_redirect_groups.py).
The optional part is written `(?:…)?`, and a group that comes back as `(…)?`
is one more than the extension's, so \\3 and \\4 after it would name another
part of the address. Such a rule was left whole, for WebKit to take or
refuse, and WebKit refuses `|`: none of the three was kept, and no thumbnail
was redirected until the extension's setting was changed, which rewrites the
page's images itself.

The optional part now keeps its group and the substitution's numbers after
it move by one. Nothing else about the rule changes: each piece matches what
the pattern matched, and sends the address where it did.

Nothing leaves this Mac: the page and the pictures are both served here.
"""
import json
import os
import shutil
import sqlite3
import subprocess
import sys
import tempfile
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import blocker_bench as b  # noqa: E402

b.W = "dnr-redirect-optional"
b.SUPPORT = f"{b.HOME}/Library/Application Support/Search ({b.W})"
b.SUITE = f"com.officecommun.search.test.{b.W}"
b.SOCK = f"{b.SUPPORT}/bench.sock"


def fnv(name):
    h = 2166136261
    for c in name: h = ((h ^ ord(c)) * 16777619) & 0xFFFFFFFF
    return h


H = fnv(b.W)
# WebKit's own store for this world's extensions, rules included: emptied
# first, so no rule from an earlier run is there.
CONTROLLER = Path(os.path.expanduser(f"~/Library/WebKit/com.officecommun.search/WebExtensions/5E4C{H >> 16:04X}-{H & 0xFFFF:04X}-4000-8000-000000000002"))


class Server(BaseHTTPRequestHandler):
    """Every address answers with its own path, so a fetch says where it
    ended up."""
    def do_GET(self):
        body = b"<!doctype html><title>page</title>" if self.path == "/" else self.path.encode()
        self.send_response(200); self.send_header("Content-Type", "text/html" if self.path == "/" else "text/plain")
        self.send_header("Access-Control-Allow-Origin", "*"); self.send_header("Content-Length", str(len(body)))
        self.end_headers(); self.wfile.write(body)

    def log_message(self, *a):
        pass


def serve():
    server = ThreadingHTTPServer(("127.0.0.1", 0), Server)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    return server.server_port


PAGE = f"http://127.0.0.1:{serve()}/"
PORT = serve()
ROOT = f"^http://localhost:{PORT}/"
TO = f"http://localhost:{PORT}/"


def redirect(id, cover, frame):
    """One of Clickbait Remover's rules, on this Mac's server instead of
    i.ytimg.com."""
    return {"id": id, "priority": 1,
            "action": {"type": "redirect", "redirect": {"regexSubstitution": f"{TO}\\1/\\2/{frame}.\\3\\4"}},
            "condition": {"regexFilter": f"{ROOT}(vi|vi_webp)/([^/]+)/{cover}\\.(jpg|webp)(.*)",
                          "resourceTypes": ["xmlhttprequest"]}}


# background.js, thumbnailRedirectRules('1').
RULES = [
    redirect(1, "(?:default|hqdefault|mqdefault|sddefault|hq720)(?:_custom_[0-9]+)?", "hq1"),
    redirect(2, "(?:oardefault|sardefault|oar[23])(?:_custom_[0-9]+)?", "oar1"),
    redirect(3, "maxresdefault(?:_custom_[0-9]+)?", "maxres1"),
    {"id": 4, "priority": 2, "action": {"type": "allow"},
     "condition": {"regexFilter": f"{ROOT}(vi|vi_webp)/[^?]*\\?(.*&)?(v=|cbr_original)",
                   "resourceTypes": ["xmlhttprequest"]}},
]


def extension(folder):
    folder.mkdir(parents=True)
    (folder / "manifest.json").write_text(json.dumps({
        "manifest_version": 3, "name": "Redirect optional probe", "version": "1.0",
        "permissions": ["declarativeNetRequest"], "host_permissions": ["<all_urls>"],
        "background": {"service_worker": "worker.js"},
    }))
    (folder / "worker.js").write_text("chrome.runtime.onStartup.addListener(() => {});\n")
    (folder / "page.html").write_text("<!doctype html><title>probe</title>")


class T:
    def __init__(self): self.passed = self.failed = 0
    def ok(self, name, cond, extra=""):
        if cond: self.passed += 1; print("  ok  ", name)
        else: self.failed += 1; print("  FAIL", name, extra)


ext_id = None


def dnr(js):
    """Runs `js` (an async body with `dnr` in scope) in the extension's page."""
    tab = b.cmd({"do": "ext-page", "id": ext_id, "path": "page.html"})["id"][:8]
    b.cmd({"do": "wait", "id": tab, "seconds": 10})
    b.cmd({"do": "eval", "id": tab, "js": "(async () => { const dnr = chrome.declarativeNetRequest; try { window.__r = JSON.stringify({ v: await (async () => { %s })() }); } catch (e) { window.__r = JSON.stringify({ e: String(e) }); } })(); 0" % js})
    value = ""
    for _ in range(150):
        value = b.cmd({"do": "eval", "id": tab, "js": "window.__r || ''"}).get("value")
        if value: break
        time.sleep(0.1)
    b.cmd({"do": "close", "id": tab})
    return json.loads(value or '{"e": "no answer"}')


def lands(path):
    """Where a page's fetch of `path` on the pictures' server ends up."""
    tab = b.cmd({"do": "open", "url": PAGE})["id"][:8]
    b.cmd({"do": "wait", "id": tab, "seconds": 5})
    b.cmd({"do": "eval", "id": tab, "js": "(() => { window.__b = ''; fetch(%s, { cache: 'no-store' }).then((r) => r.text()).then((t) => { window.__b = t; }, (e) => { window.__b = 'failed: ' + e; }); return 0; })()" % json.dumps(TO.rstrip("/") + path)})
    said = ""
    for _ in range(50):
        said = b.cmd({"do": "eval", "id": tab, "js": "window.__b"}).get("value") or ""
        if said: break
        time.sleep(0.1)
    b.cmd({"do": "close", "id": tab})
    return said


def until(path, want, limit=20):
    t0 = time.monotonic()
    got = ""
    while time.monotonic() - t0 < limit:
        got = lands(path)
        if got == want: break
        time.sleep(0.5)
    return got


def stored():
    """The ids of the rules WebKit keeps for this world's extensions, read
    from its store (a copy, with the log beside it)."""
    ids = []
    for db in CONTROLLER.glob("*/DeclarativeNetRequestRules.db"):
        keep = Path(tempfile.mkdtemp(prefix="dnr-optional-"))
        for suffix in ("", "-wal", "-shm"):
            src = Path(str(db) + suffix)
            if src.exists(): shutil.copy(src, keep / src.name)
        try:
            rows = sqlite3.connect(f"file:{keep / db.name}?mode=ro", uri=True).execute("select id, rule from dynamic_rules").fetchall()
        except sqlite3.Error:
            rows = []
        shutil.rmtree(keep, ignore_errors=True)
        ids += sorted(r[0] for r in rows)
    return ids


def main():
    global ext_id
    if not Path(b.APP).exists(): sys.exit(f"no {b.APP}, ./build.sh first")
    t = T()
    keep = Path(tempfile.mkdtemp(prefix="dnr-optional-"))
    try:
        for p in b.pids(): subprocess.run(["kill", p])
        b.wipe(); shutil.rmtree(CONTROLLER, ignore_errors=True)
        for k in ("bench", "welcomed"): b.defaults(k, "-bool", "true")
        b.defaults("shield", "-bool", "false")
        extension(keep / "ext")
        b.launch()
        ext_id = b.install_folder(keep / "ext")["id"]

        t.ok("before the rules, a picture is fetched as asked",
             until("/vi/abc/hqdefault.jpg", "/vi/abc/hqdefault.jpg") == "/vi/abc/hqdefault.jpg")
        answer = dnr("await dnr.updateDynamicRules({ addRules: %s }); return await dnr.getDynamicRules()" % json.dumps(RULES))
        t.ok("updateDynamicRules answers with no error", "e" not in answer, answer)
        t.ok("the extension sees its four rules", sorted(r["id"] for r in answer.get("v") or []) == [1, 2, 3, 4], answer)
        t.ok("WebKit keeps a rule under each of the four ids", set([1, 2, 3, 4]) <= set(stored()), stored())

        for asked, want in [
            ("/vi/abc/hqdefault.jpg?sqp=1", "/vi/abc/hq1.jpg?sqp=1"),
            ("/vi_webp/xyz/hq720_custom_2.jpg", "/vi_webp/xyz/hq1.jpg"),
            # the extension and the query come after the optional group:
            # unmoved, \3 and \4 would name the optional group and the extension
            ("/vi/q/mqdefault.webp?rs=2", "/vi/q/hq1.webp?rs=2"),
            ("/vi/abc/oardefault.jpg", "/vi/abc/oar1.jpg"),
            ("/vi/abc/oar2_custom_1.webp", "/vi/abc/oar1.webp"),
            ("/vi/abc/maxresdefault.jpg", "/vi/abc/maxres1.jpg"),
        ]:
            got = until(asked, want)
            t.ok(f"{asked} goes to {want}", got == want, got)
        t.ok("a live stream's cover (v=) is left alone", lands("/vi/abc/hqdefault.jpg?v=x") == "/vi/abc/hqdefault.jpg?v=x")
        t.ok("a cover put back by the extension (cbr_original) is left alone", lands("/vi/abc/hq1.jpg?cbr_original") == "/vi/abc/hq1.jpg?cbr_original")
        t.ok("an address the rules don't name is left alone", lands("/vi/abc/hq1.jpg") == "/vi/abc/hq1.jpg")
    finally:
        b.quit(); b.wipe(); shutil.rmtree(CONTROLLER, ignore_errors=True)
        shutil.rmtree(keep, ignore_errors=True)
    print(f"{t.passed} passed, {t.failed} failed")
    return 1 if t.failed else 0


if __name__ == "__main__":
    sys.exit(main())
