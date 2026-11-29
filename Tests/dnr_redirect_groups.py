#!/usr/bin/env python3
"""A redirect rule whose regex has a choice, and whose substitution says \\1,
\\2… (#1776), in a hidden probe.

Build first (`./build.sh`), then `python3 Tests/dnr_redirect_groups.py`. A
small extension of its own sets one dynamic rule of the shape Clickbait
Remover for YouTube sets, against a server on this Mac:

    ^http://localhost:PORT/(vi|vi_webp)/(.*)/(default|hqdefault|mqdefault)(_custom_[0-9]+)?\\.jpg(.*)
    -> http://localhost:PORT/\\1-\\2-hq2.jpg\\5

WebKit refuses `|`. The shim splits such a pattern into one rule per choice
(idea 197), but took the choice's brackets away with it, so \\2 would have
named another part of the address: a redirect that counts groups was left
out, and WebKit refused it whole. Each choice now keeps its brackets, and
the rule redirects as in Chrome. One with a group inside a choice, which a
split would renumber, is still left whole (session_rules_kept.py).

Nothing leaves this Mac: the page and the pictures are both served here.
"""
import json
import os
import shutil
import subprocess
import sys
import tempfile
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import blocker_bench as b  # noqa: E402

b.W = "dnr-redirect-groups"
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
HOST = f"http://localhost:{PORT}"

RULE = {"id": 1, "priority": 1,
        "action": {"type": "redirect", "redirect": {"regexSubstitution": f"{HOST}/\\1-\\2-hq2.jpg\\5"}},
        "condition": {"regexFilter": f"^http://localhost:{PORT}/(vi|vi_webp)/(.*)/(default|hqdefault|mqdefault)(_custom_[0-9]+)?\\.jpg(.*)",
                      "resourceTypes": ["xmlhttprequest"]}}


def extension(folder):
    folder.mkdir(parents=True)
    (folder / "manifest.json").write_text(json.dumps({
        "manifest_version": 3, "name": "Redirect groups probe", "version": "1.0",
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
    b.cmd({"do": "eval", "id": tab, "js": "(() => { window.__b = ''; fetch(%s, { cache: 'no-store' }).then((r) => r.text()).then((t) => { window.__b = t; }, (e) => { window.__b = 'failed: ' + e; }); return 0; })()" % json.dumps(HOST + path)})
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


def main():
    global ext_id
    if not Path(b.APP).exists(): sys.exit(f"no {b.APP}, ./build.sh first")
    t = T()
    keep = Path(tempfile.mkdtemp(prefix="dnr-groups-"))
    try:
        for p in b.pids(): subprocess.run(["kill", p])
        b.wipe(); shutil.rmtree(CONTROLLER, ignore_errors=True)
        for k in ("bench", "welcomed"): b.defaults(k, "-bool", "true")
        b.defaults("shield", "-bool", "false")
        extension(keep / "ext")
        b.launch()
        ext_id = b.install_folder(keep / "ext")["id"]

        t.ok("before the rule, a picture is fetched as asked",
             until("/vi/abc/hqdefault.jpg", "/vi/abc/hqdefault.jpg") == "/vi/abc/hqdefault.jpg")
        answer = dnr("await dnr.updateDynamicRules({ addRules: [%s] }); return await dnr.getDynamicRules()" % json.dumps(RULE))
        t.ok("updateDynamicRules answers with no error", "e" not in answer, answer)
        listed = answer.get("v") or []
        # Listed once, under its own id, as any rule the shim splits; its
        # pattern reads as the first of the pieces (as for a split block
        # rule, in session_rules_kept.py).
        t.ok("the extension sees one rule, under its own id, with its redirect",
             [r["id"] for r in listed] == [1] and listed[0]["action"] == RULE["action"], listed)

        for asked, want in [
            ("/vi/abc/hqdefault.jpg?sqp=1", "/vi-abc-hq2.jpg?sqp=1"),
            ("/vi_webp/xyz/mqdefault_custom_3.jpg", "/vi_webp-xyz-hq2.jpg"),
            ("/vi/q/default.jpg", "/vi-q-hq2.jpg"),
        ]:
            got = until(asked, want)
            t.ok(f"{asked} goes to {want}", got == want, got)
        t.ok("an address the rule doesn't name is left alone", lands("/vi/abc/maxresdefault.jpg") == "/vi/abc/maxresdefault.jpg")
    finally:
        b.quit(); b.wipe(); shutil.rmtree(CONTROLLER, ignore_errors=True)
        shutil.rmtree(keep, ignore_errors=True)
    print(f"{t.passed} passed, {t.failed} failed")
    return 1 if t.failed else 0


if __name__ == "__main__":
    sys.exit(main())
