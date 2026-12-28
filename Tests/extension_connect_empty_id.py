#!/usr/bin/env python3
"""An extension's page that opens a port to its own worker with an empty
extension id, runtime.connect("", {name}), hears what the worker posts as
the worker posted it. In a hidden probe, with a local extension.

Build first (`./build.sh`), then `python3 Tests/extension_connect_empty_id.py`.
A copy of build/Search.app under a bundle id of its own, hidden, in a world
of its own with split_view.py's harness; the copy, its WebKit folders and the
world are removed afterwards.

Chrome takes an empty id as the extension's own. LastPass's popup opens its
state port that way, and Search took "" for another extension's id: the
page's end was left plain while the worker's end, seeing a port from the
extension's own page, numbered what it posted. The popup was handed the
numbered wrapper instead of the message, threw on 'a.payload.forEach', and
never heard that the vault was open: it went back to its sign-in at once.

Checked, for a port opened with "", with the extension's own id and with no
id: the page hears the worker's message itself, nothing wrapped around it,
and the worker hears the page's.

And from a content script on a website, where Search's 1.0.30 put its own
key on the port's name: with null or undefined for the id, as webext-redux's
Store connects (Keeper's script on every page), the name went in the id's
place, WebKit threw, and the script stopped there.
"""
import json
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("extension-connect-empty-id")
BUNDLE = "com.officecommun.search.connectemptyid"
work = Path(tempfile.mkdtemp(prefix="search-connect-empty-id-"))

FILES = {
    "manifest.json": json.dumps({
        "manifest_version": 3, "name": "EmptyId", "version": "1.0",
        "background": {"service_worker": "sw.js"},
        "content_scripts": [{"matches": ["http://127.0.0.1/*"], "js": ["content.js"], "run_at": "document_end"}],
    }),
    "content.js": """
const heard = {};
const say = (name, value) => { heard[name] = value; document.documentElement.dataset.heard = JSON.stringify(heard); };
const open = (name, ...args) => {
  try {
    const port = chrome.runtime.connect(...args);
    port.onMessage.addListener((m) => say(name, m));
    const ask = () => { if (!heard[name]) { port.postMessage('hello'); setTimeout(ask, 400); } };
    setTimeout(ask, 300);
  } catch (e) { say(name, String(e)); }
};
open('null', null, { name: 'null' });
open('undefined', undefined, { name: 'undefined' });
open('empty', '', { name: 'empty' });
open('own', chrome.runtime.id, { name: 'own' });
open('none', { name: 'none' });
""",
    # Answers every message on a port with what it heard, as LastPass's
    # worker answers its popup with {type, payload}.
    "sw.js": """
chrome.runtime.onConnect.addListener((port) => {
  port.onMessage.addListener((message) => {
    port.postMessage({ type: 'echo', payload: [port.name, message] });
  });
});
""",
    "page.js": """
window.__heard = {};
const open = (name, ...args) => {
  const port = chrome.runtime.connect(...args);
  port.onMessage.addListener((m) => { window.__heard[name] = m; });
  const ask = () => { if (!window.__heard[name]) { port.postMessage('hello'); setTimeout(ask, 400); } };
  setTimeout(ask, 300);
};
open('empty', '', { name: 'empty' });
open('own', chrome.runtime.id, { name: 'own' });
open('none', { name: 'none' });
""",
    "page.html": '<!doctype html><html><head><script src="page.js"></script></head><body></body></html>',
}


def probe_copy():
    """build/Search.app under a bundle id of its own, signed ad hoc."""
    app = work / "Search.app"
    shutil.copytree(sv.APP, app, symlinks=True)
    subprocess.run(["/usr/libexec/PlistBuddy", "-c", f"Set :CFBundleIdentifier {BUNDLE}", str(app / "Contents/Info.plist")], check=True)
    (app / "Contents/embedded.provisionprofile").unlink(missing_ok=True)
    subprocess.run(["codesign", "-f", "-s", "-", "--entitlements", str(Path(sv.ROOT, "Search.entitlements")), "--deep", str(app)],
                   check=True, capture_output=True)
    return str(app)


def heard(tid, within=12, js="JSON.stringify(window.__heard || {})", count=3):
    end = time.time() + within
    got = {}
    while time.time() < end:
        got = json.loads(sv.ev(tid, js) or "{}")
        if len(got) == count:
            break
        time.sleep(0.25)
    return got


def main():
    t = sv.T()
    folder = work / "ext"
    for name, body in FILES.items():
        (folder / name).parent.mkdir(parents=True, exist_ok=True)
        (folder / name).write_text(body)
    sv.APP = probe_copy()
    try:
        sv.setup()
        sv.launch()
        sv.cmd({"do": "ext-folder", "path": str(folder), "yes": True})
        ext = None
        for _ in range(60):
            ext = next((x for x in sv.cmd({"do": "extensions"})["extensions"] if x["name"] == "EmptyId" and x["loaded"]), None)
            if ext:
                break
            time.sleep(0.25)
        t.ok("the extension loads", ext is not None)
        if not ext:
            return t

        tid = sv.cmd({"do": "ext-page", "id": ext["id"], "path": "page.html"})["id"]
        got = heard(tid)
        for name, how in (("empty", 'connect("", {name})'), ("own", "connect(its own id, {name})"), ("none", "connect({name})")):
            m = got.get(name)
            t.ok(f"{how}: the page hears the worker's message, nothing wrapped around it",
                 m == {"type": "echo", "payload": [name, "hello"]}, m)

        tid = sv.page("site")
        got = heard(tid, js="document.documentElement.dataset.heard || '{}'", count=5)
        for name, how in (("null", "connect(null, {name})"), ("undefined", "connect(undefined, {name})"), ("empty", 'connect("", {name})'),
                          ("own", "connect(its own id, {name})"), ("none", "connect({name})")):
            m = got.get(name)
            t.ok(f"a content script's {how}: it hears the worker, under the port's own name",
                 m == {"type": "echo", "payload": [name, "hello"]}, m)
    finally:
        sv.finish()
        for kind in ("WebKit", "Caches", "HTTPStorages"):
            shutil.rmtree(Path.home() / "Library" / kind / BUNDLE, ignore_errors=True)
        shutil.rmtree(work, ignore_errors=True)
    return t


if __name__ == "__main__":
    t = main()
    t.done()
    sys.exit(1 if t.failed else 0)
