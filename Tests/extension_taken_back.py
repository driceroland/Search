#!/usr/bin/env python3
"""A script an extension takes back stops running on new pages, in a hidden
probe with an extension of its own and the harness's page server.

Counts how many times a registered script ran in a page opened before and in
pages opened after: registered and unregistered over and over, from an
extension page and from the worker, updated, with a style, after the
extension is let into private tabs and reloaded, Search is opened again, and the extension is switched
off and removed. Its manifest's own script runs once throughout.

Build first (`./build.sh debug`), then, one probe at a time,
`python3 Tests/extension_taken_back.py [an app]`.
"""
import json
import secrets
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("extension-taken-back")
if len(sys.argv) > 1: sv.APP = sys.argv[1]
BUNDLE = "com.officecommun.search.takenback." + secrets.token_hex(3)
work = Path(tempfile.mkdtemp(prefix="search-taken-back-"))
SITE = f"http://127.0.0.1:{sv.srv.server_port}"


def counter(key): return f"(() => {{ const d = document.documentElement.dataset; d.{key} = +(d.{key} || 0) + 1; }})();"


FILES = {
    "manifest.json": json.dumps({
        "manifest_version": 3, "name": "Taken back", "version": "1", "permissions": ["scripting", "storage"],
        "host_permissions": ["<all_urls>"], "background": {"service_worker": "worker.js"},
        "content_scripts": [{"matches": ["<all_urls>"], "js": ["own.js"], "run_at": "document_start"}],
    }),
    "own.js": counter("own"), "a.js": counter("a"), "b.js": counter("b"),
    "c.css": "html { color: rgb(1, 2, 3) !important }",
    "page.html": "<!doctype html><title>page</title>",
    "worker.js": """
chrome.runtime.onMessage.addListener((m, sender, answer) => {
  if (!m.steps) return;
  (async () => { for (const [name, arg] of m.steps) await chrome.scripting[name](...(arg ? [arg] : [])); })()
    .then(() => answer('done'), (e) => answer(String(e)));
  return true;
});
""",
}
A = {"id": "a", "js": ["a.js"], "css": ["c.css"], "matches": ["<all_urls>"], "runAt": "document_start", "persistAcrossSessions": True}
ON, OFF = ["registerContentScripts", [A]], ["unregisterContentScripts", None]


def to(file): return ["updateContentScripts", [{"id": "a", "js": [file]}]]


def probe_copy():
    app = work / "Search.app"
    shutil.copytree(sv.APP, app, symlinks=True)
    subprocess.run(["/usr/libexec/PlistBuddy", "-c", f"Set :CFBundleIdentifier {BUNDLE}", str(app / "Contents/Info.plist")], check=True)
    (app / "Contents/embedded.provisionprofile").unlink(missing_ok=True)
    subprocess.run(["codesign", "-f", "-s", "-", "--entitlements", str(Path(sv.ROOT, "Search.entitlements")), "--deep", str(app)],
                   check=True, capture_output=True)
    return str(app)


def loaded():
    for _ in range(80):
        x = next((x for x in sv.cmd({"do": "extensions"})["extensions"] if x["name"] == "Taken back" and x["loaded"]), None)
        if x: return x["id"]
        time.sleep(0.25)


def wait(tab, js, within=8):
    sv.ev(tab, f"window.R = null; (async () => {{ {js} }})().then((v) => window.R = JSON.stringify(v ?? 'done'), (e) => window.R = 'error ' + e); 1")
    end = time.time() + within
    while time.time() < end:
        r = sv.ev(tab, "window.R")
        if r: return r
        time.sleep(0.1)
    return "no answer"


n = 0


def seen(tab):
    global n
    js = "(() => { const d = document.documentElement.dataset; return JSON.stringify({ own: +(d.own || 0), a: +(d.a || 0), b: +(d.b || 0), css: getComputedStyle(document.documentElement).color === 'rgb(1, 2, 3)' }); })()"
    if tab is None:
        n += 1
        tab = sv.cmd({"do": "open", "url": f"{SITE}/new-{n}"})["id"]
    else: sv.ev(tab, "location.reload(); 1")
    time.sleep(1.6)
    v = json.loads(sv.ev(tab, js) or "{}")
    return (v.get("own"), v.get("a"), v.get("b"), v.get("css"))


def main():
    t = sv.T()
    ext = work / "ext"
    ext.mkdir()
    for name, text in FILES.items(): (ext / name).write_text(text)
    sv.APP = probe_copy()
    NONE, GONE = (1, 0, 0, False), (0, 0, 0, False)
    try:
        sv.setup()
        sv.launch()
        sv.cmd({"do": "ext-answer", "answer": "yes"})
        sv.cmd({"do": "ext-folder", "path": str(ext), "yes": True})
        id = loaded()
        t.ok("loads", id is not None)
        time.sleep(1.5)

        def panel(): return sv.cmd({"do": "ext-page", "id": id, "path": "page.html"})["id"]
        tab = panel()
        time.sleep(1.5)
        here = lambda *steps: wait(tab, f"for (const [name, arg] of {json.dumps(steps)}) await chrome.scripting[name](...(arg ? [arg] : []))")
        worker = lambda *steps: wait(tab, f"return chrome.runtime.sendMessage({{ steps: {json.dumps(steps)} }})")

        def both(name, want):
            got = {"open": seen(old), "new": seen(None)}
            t.ok(name, got == {"open": want, "new": want}, got)

        old = sv.cmd({"do": "open", "url": f"{SITE}/old"})["id"]
        time.sleep(1)
        both("nothing registered", NONE)
        for who, do in (("page", here), ("worker", worker)):
            said = do(ON)
            both(f"{who}: registered, once with its style ({said})", (1, 1, 0, True))
            do(OFF)
            both(f"{who}: unregistered, gone with its style", NONE)
            for _ in range(4): do(ON, OFF)
            both(f"{who}: four more cycles, still gone", NONE)
            do(ON, to("b.js"), to("b.js"), to("a.js"), to("b.js"))
            both(f"{who}: updated four times, the last one once", (1, 0, 1, True))
            do(OFF, ON)
            both(f"{who}: registered again, once", (1, 1, 0, True))
            do(OFF)
        # At start then updated often, as Vimium, uBlock Origin Lite and Bitwarden do.
        for _ in range(8): worker(OFF, ON, to("b.js"))
        both("a worker's start, eight times", (1, 0, 1, True))
        # Let into private tabs: a new one, and one already open when it is.
        sv.cmd({"do": "ext-private", "id": id, "on": True})
        private = sv.cmd({"do": "open", "url": f"{SITE}/private", "private": True})["id"]
        time.sleep(1.6)
        got = seen(private)
        t.ok("a private tab it is let into", got == (1, 0, 1, True), got)
        sv.cmd({"do": "ext-private", "id": id, "on": False})
        got = seen(private)
        t.ok("shut out of private tabs", got == GONE, got)
        sv.cmd({"do": "ext-private", "id": id, "on": True})
        got = seen(private)
        t.ok("let in again, the private tab already open", got == (1, 0, 1, True), got)
        sv.cmd({"do": "ext-private", "id": id, "on": False})
        sv.cmd({"do": "ext-reload", "id": id})
        time.sleep(3)
        loaded()
        got = seen(None)
        t.ok("reloaded: what was registered at most once, never more", got[0] == 1 and got[1] == 0 and got[2] <= 1, got)
        tab = panel()
        time.sleep(1.5)
        here(OFF)
        here(ON)
        sv.quit()
        sv.launch()
        loaded()
        time.sleep(2.5)
        got = seen(None)
        t.ok("opened again: what was still registered, once", got == (1, 1, 0, True), got)
        tab = panel()
        time.sleep(1.5)
        here(OFF, ON, OFF)
        t.ok("opened again, then unregistered", seen(None) == NONE)
        sv.quit()
        sv.launch()
        loaded()
        time.sleep(2.5)
        got = seen(None)
        t.ok("opened again: what was unregistered stays gone", got == NONE, got)
        tab = panel()
        time.sleep(1.5)
        here(ON, OFF, ON)
        old = sv.cmd({"do": "open", "url": f"{SITE}/old2"})["id"]
        time.sleep(1)
        both("before switching off", (1, 1, 0, True))
        sv.cmd({"do": "ext-enable", "id": id, "on": False})
        time.sleep(1.5)
        both("switched off: nothing of it on any page", GONE)
        sv.cmd({"do": "ext-enable", "id": id, "on": True})
        loaded()
        time.sleep(2.5)
        tab = panel()
        time.sleep(1.5)
        here(OFF)
        here(ON, OFF, ON)
        sv.cmd({"do": "ext-remove", "id": id})
        time.sleep(1.5)
        both("removed: nothing of it on any page", GONE)
    finally:
        sv.finish()
        for kind in ("WebKit", "Caches", "HTTPStorages"): shutil.rmtree(Path.home() / "Library" / kind / BUNDLE, ignore_errors=True)
        shutil.rmtree(work, ignore_errors=True)
    t.done()
    return 1 if t.failed else 0


if __name__ == "__main__": sys.exit(main())
