#!/usr/bin/env python3
"""A link to a script, caught by a redirect rule of the shape Tampermonkey
sets (#1975), in a hidden probe.

Build first (`./build.sh`), then `python3 Tests/userjs_links.py`. A small
extension of its own sets three session rules against a server on this Mac:

    1  ^http://localhost:PORT/scripts/([^/-]+).*/.*\\.user\\.js(?:$|\\?|\\#)
       for requestDomains ["localhost"], to http://127.0.0.1:OTHER/installed#url=\\0
    2  the same redirect for /other/….user.js, for requestDomains ["example.com"]
    3  ^(?:https?|ftp)://[^\\#\\?]+/[^\\#\\?]+\\.(?:user|tamper)\\.js[^/]*$
       for every site but those, as Tampermonkey sets it in the same call

Tampermonkey 5.5.1 catches the install links of Greasy Fork, GitHub and
the other script sites with rules like 1, one per site. WebKit drops the
list of sites from a rule with a pattern and acts wherever the pattern
matches, so the shim leaves such a redirect out (#709), and every one of
Tampermonkey's went: a link showed the script as text. A pattern that
names its host, where that host is one the list names, now loses the list
instead, which changes nothing it matches. Rule 2's host isn't one its list
names, so it is still left out: in Chrome it never matches either.

WebKit can't load a pattern for all but some sites (3) beside other rules:
the whole call failed, and with it the rules it was setting. Rule 3 is now
left out, and the others load.

Nothing leaves this Mac: the pages are both served here.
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

b.W = "userjs-links"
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
    """Every address answers with its own path, so a tab says where it
    ended up."""
    def do_GET(self):
        body = self.path.encode()
        self.send_response(200); self.send_header("Content-Type", "text/plain")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers(); self.wfile.write(body)

    def log_message(self, *a):
        pass


def serve():
    server = ThreadingHTTPServer(("127.0.0.1", 0), Server)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    return server.server_port


PORT = serve()
HOST = f"http://localhost:{PORT}"
INSTALL = f"http://127.0.0.1:{serve()}/installed"

ACTION = {"type": "redirect", "redirect": {"regexSubstitution": INSTALL + "#url=\\0"}}
RULES = [
    {"id": 1, "priority": 3, "action": ACTION,
     "condition": {"requestDomains": ["localhost"], "requestMethods": ["get"], "resourceTypes": ["main_frame"],
                   "regexFilter": f"^http://localhost:{PORT}/scripts/([^/-]+).*/.*\\.user\\.js(?:$|\\?|\\#)"}},
    {"id": 2, "priority": 3, "action": ACTION,
     "condition": {"requestDomains": ["example.com"], "requestMethods": ["get"], "resourceTypes": ["main_frame"],
                   "regexFilter": f"^http://localhost:{PORT}/other/.*\\.user\\.js"}},
    # Tampermonkey's rule for any other script link, in the same call.
    {"id": 3, "priority": 3, "action": ACTION,
     "condition": {"excludedRequestDomains": ["localhost", "example.com"], "requestMethods": ["get"], "resourceTypes": ["main_frame"],
                   "regexFilter": "^(?:https?|ftp)://[^\\#\\?]+/[^\\#\\?]+\\.(?:user|tamper)\\.js[^/]*$"}},
]


def extension(folder):
    folder.mkdir(parents=True)
    (folder / "manifest.json").write_text(json.dumps({
        "manifest_version": 3, "name": "Script links probe", "version": "1.0",
        "permissions": ["declarativeNetRequestWithHostAccess"], "host_permissions": ["<all_urls>"],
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
    """Where a tab opened on `path` of the scripts' server ends up → (address, text)."""
    tab = b.cmd({"do": "open", "url": HOST + path})["id"][:8]
    b.cmd({"do": "wait", "id": tab, "seconds": 5})
    got = ("", "")
    for _ in range(30):
        answer = b.cmd({"do": "text", "id": tab})
        got = (answer.get("url", ""), answer.get("text", ""))
        if got[1]: break
        time.sleep(0.1)
    b.cmd({"do": "close", "id": tab})
    return got


def until(path, want, limit=20):
    t0 = time.monotonic()
    got = ("", "")
    while time.monotonic() - t0 < limit:
        got = lands(path)
        if got == want: break
        time.sleep(0.5)
    return got


def main():
    global ext_id
    if not Path(b.APP).exists(): sys.exit(f"no {b.APP}, ./build.sh first")
    t = T()
    keep = Path(tempfile.mkdtemp(prefix="userjs-links-"))
    try:
        for p in b.pids(): subprocess.run(["kill", p])
        b.wipe(); shutil.rmtree(CONTROLLER, ignore_errors=True)
        for k in ("bench", "welcomed"): b.defaults(k, "-bool", "true")
        b.defaults("shield", "-bool", "false")
        extension(keep / "ext")
        b.launch()
        ext_id = b.install_folder(keep / "ext")["id"]

        link = "/scripts/23661/Youtube%20HD.user.js"
        t.ok("before the rules, a script link shows the script",
             until(link, (HOST + link, link)) == (HOST + link, link))
        answer = dnr("await dnr.updateSessionRules({ addRules: %s }); return (await dnr.getSessionRules()).map((r) => r.id)" % json.dumps(RULES))
        t.ok("updateSessionRules answers with no error", "e" not in answer, answer)
        t.ok("the rule whose host its list names is there", 1 in (answer.get("v") or []), answer)

        # Only links without a query: WebKit puts the substitution in place
        # of the whole address, not only of what matched, so `?version=2`
        # past a pattern that stops at the `?` is lost.
        for asked in [link, "/scripts/7/a/b.user.js", "/scripts/7/a/b.user.js#top"]:
            want = INSTALL + "#url=" + HOST + asked.split("#")[0]
            got = until(asked, (want, "/installed"))
            t.ok(f"{asked} goes to the install page with its address", got == (want, "/installed"), got)
        t.ok("a link that isn't a script is left alone",
             lands("/scripts/23661/page.html") == (HOST + "/scripts/23661/page.html", "/scripts/23661/page.html"))
        t.ok("a rule whose list doesn't name the host acts nowhere, as in Chrome",
             lands("/other/a.user.js") == (HOST + "/other/a.user.js", "/other/a.user.js"))
    finally:
        b.quit(); b.wipe(); shutil.rmtree(CONTROLLER, ignore_errors=True)
        shutil.rmtree(keep, ignore_errors=True)
    print(f"{t.passed} passed, {t.failed} failed")
    return 1 if t.failed else 0


if __name__ == "__main__":
    sys.exit(main())
