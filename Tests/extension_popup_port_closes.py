#!/usr/bin/env python3
"""An extension's worker hears its popup close, in a hidden probe.

Build first (`./build.sh`), then `python3 Tests/extension_popup_port_closes.py`.
It runs a copy of build/Search.app under a bundle id of its own, hidden, in
a world of its own with split_view.py's harness; the copy, its WebKit
folders and the world are removed afterwards.

Proton Pass's worker keeps the ports open to it by name, and lets one go on
its onDisconnect. While a popup's is there it asks its server every 30
seconds, saving its whole cache each time, and every 30 minutes otherwise.
WebKit never told it the popup had closed: after one press of its button it
wrote 25 GB a day (#2858). A local extension that keeps count the same way:

- the popup's port goes when its button closes it, when it closes itself,
  when it disconnects, and with the page when it is loaded again;
- so does the port of the extension's page in a tab, or in the side panel,
  closed, and what the worker does only for an open popup stops;
- what the popup says as it goes, down to unload, arrives before that;
- both ends see the name the popup gave, and messages go both ways, once;
- the worker's own disconnect reaches the popup;
- a website's content scripts keep their ports through all of it.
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

sv.use("extension-popup-port")
BUNDLE = "com.officecommun.search.popupport"
work = Path(tempfile.mkdtemp(prefix="search-popupport-"))

FILES = {
    "manifest.json": json.dumps({
        "manifest_version": 3, "name": "Popup Port", "version": "1.0",
        "description": "A worker that counts the popups open.",
        "action": {"default_popup": "popup.html"},
        "side_panel": {"default_path": "panel.html"},
        "permissions": ["storage", "sidePanel"],
        "background": {"service_worker": "worker.js"},
        "host_permissions": ["http://127.0.0.1/*"],
        "content_scripts": [{"matches": ["http://127.0.0.1/*"], "js": ["content.js"]}],
    }),
    # Proton Pass's message broker, as far as ports go.
    "worker.js": """
const ports = new Map(), log = [];
// Its poll: quick, and its cache saved each time, while a popup is open.
let saves = 0;
setInterval(() => {
  if ([...ports.keys()].some((n) => n.startsWith('popup'))) chrome.storage.local.set({ cache: ++saves + 'x'.repeat(10000) });
}, 200);
chrome.runtime.onConnect.addListener((port) => {
  ports.set(port.name, port);
  port.onMessage.addListener((m) => {
    log.push(port.name + ' ' + m);
    if (m === 'ping') port.postMessage('pong');
    if (m === 'close me') { port.disconnect(); ports.delete(port.name); }
  });
  port.onDisconnect.addListener(({ name }) => { ports.delete(name); log.push(name + ' gone'); });
});
chrome.runtime.onMessage.addListener((m, sender, reply) => {
  if (m === 'panel') chrome.sidePanel.setPanelBehavior({ openPanelOnActionClick: true }).then(() => reply(true), (e) => reply(String(e)));
  if (m === 'panel') return true;
  if (m === 'state') reply({ saves, open: [...ports.keys()].filter((n) => !n.startsWith('content')),
                             content: [...ports.keys()].filter((n) => n.startsWith('content')).length, log });
});
""",
    # Many, so that some share the number WebKit gives the popup's.
    "content.js": """
let gone = 0;
for (let i = 0; i < 30; i++) {
  chrome.runtime.connect({ name: 'content-' + i }).onDisconnect.addListener(() => {
    document.documentElement.setAttribute('data-gone', ++gone);
  });
}
""",
    "popup.html": "<!doctype html><title>popup</title><body style='width:200px;height:100px'>popup<script src=page.js></script></body>",
    "tab.html": "<!doctype html><title>tab</title><body>tab<script src=page.js></script></body>",
    "panel.html": "<!doctype html><title>panel</title><body>panel<script src=page.js></script></body>",
    "page.js": """
const heard = [];
let closed = 0;
const port = chrome.runtime.connect(chrome.runtime.id, { name: document.title + '-' + Math.random().toString(36).slice(2, 8) });
port.onMessage.addListener((m) => heard.push(m));
port.onDisconnect.addListener(() => closed++);
for (const last of ['pagehide', 'unload']) addEventListener(last, () => port.postMessage(last));
port.postMessage('ping');
""",
    "asker.html": "<!doctype html><title>asker</title>",
}


def probe_copy():
    app = work / "Search.app"
    shutil.copytree(Path(sv.ROOT, "build", "Search.app"), app, symlinks=True)
    subprocess.run(["/usr/libexec/PlistBuddy", "-c", f"Set :CFBundleIdentifier {BUNDLE}", str(app / "Contents/Info.plist")], check=True)
    (app / "Contents/embedded.provisionprofile").unlink(missing_ok=True)
    subprocess.run(["codesign", "-f", "-s", "-", "--entitlements", str(Path(sv.ROOT, "Search.entitlements")), "--deep", str(app)],
                   check=True, capture_output=True)
    return str(app)


def state(asker):
    """What the worker has: the ports open to it, and what it heard."""
    sv.ev(asker, "window.__o = null; chrome.runtime.sendMessage('state').then((v) => window.__o = JSON.stringify(v)); 1")
    for _ in range(50):
        got = sv.ev(asker, "window.__o")
        if isinstance(got, str): return json.loads(got)
        time.sleep(0.1)
    return {"open": ["no answer"], "content": 0, "log": []}


def settled(asker, within=6):
    """The worker's state once no page's port is open to it, or at the end."""
    end = time.time() + within
    while True:
        now = state(asker)
        if not now["open"] or time.time() > end: return now
        time.sleep(0.25)


def popup(id, js):
    try:
        return sv.cmd({"do": "ext-popup", "id": id, "js": js}).get("value")
    except RuntimeError:
        return None


def opened(id):
    """The button pressed: the popup's port, by its name, once the worker has answered on it."""
    sv.cmd({"do": "ext-press", "id": id})
    for _ in range(60):
        if popup(id, "typeof heard === 'object' && heard.length"): break
        time.sleep(0.1)
    time.sleep(0.5)
    return popup(id, "port.name")


def main():
    t = sv.T()
    folder = work / "ext"
    folder.mkdir()
    for name, body in FILES.items(): (folder / name).write_text(body)
    sv.APP = probe_copy()
    try:
        sv.setup(sidebar=True)
        sv.launch()
        sv.cmd({"do": "ext-answer", "answer": "yes"})
        sv.cmd({"do": "ext-folder", "path": str(folder), "yes": True})
        ext = None
        for _ in range(80):
            ext = next((x for x in sv.cmd({"do": "extensions"})["extensions"] if x["name"] == "Popup Port" and x["loaded"]), None)
            if ext: break
            time.sleep(0.25)
        t.ok("the extension loads", ext is not None)
        if not ext: return t
        id = ext["id"]
        sv.cmd({"do": "ext-pin", "id": id, "on": True})
        site = sv.page("site")
        asker = sv.cmd({"do": "ext-page", "id": id, "path": "asker.html"})["id"]
        time.sleep(1.5)
        t.ok("the website's content script has its ports", state(asker)["content"] == 30, state(asker))

        name = opened(id)
        now = state(asker)
        t.ok("the worker has the popup's port, under the name it gave", name and now["open"] == [name], (name, now["open"]))
        t.ok("messages go both ways, once", popup(id, "JSON.stringify(heard)") == '["pong"]' and now["log"] == [f"{name} ping"],
             (popup(id, "JSON.stringify(heard)"), now["log"]))
        sv.cmd({"do": "ext-press", "id": id})
        busy = state(asker)["saves"]
        now = settled(asker)
        t.ok("closed by its button, its port goes", now["open"] == [], now["open"])
        time.sleep(2)
        still = state(asker)["saves"]
        t.ok("… and the cache, saved while it was open, isn't saved any more", busy > 0 and still - now["saves"] <= 1,
             (busy, now["saves"], still))
        t.ok("… after all it said as it went", now["log"] == [f"{name} {m}" for m in ("ping", "pagehide", "unload", "gone")], now["log"])

        opened(id)
        popup(id, "setTimeout(() => window.close(), 50); 1")
        now = settled(asker)
        t.ok("closed by itself, its port goes", now["open"] == [], now["open"])

        opened(id)
        popup(id, "port.disconnect(); 1")
        now = settled(asker)
        t.ok("disconnected, its port goes", now["open"] == [], now["open"])
        t.ok("… and its own end hears nothing of it", popup(id, "closed") == 0, popup(id, "closed"))
        sv.cmd({"do": "ext-press", "id": id}); time.sleep(1)

        first = opened(id)
        popup(id, "location.reload(); 1"); time.sleep(2)
        now = state(asker)
        t.ok("loaded again, only the new page's port is open", len(now["open"]) == 1 and first not in now["open"], (first, now["open"]))
        popup(id, "port.postMessage('close me'); 1"); time.sleep(1)
        t.ok("the worker's disconnect reaches the popup, once", popup(id, "closed") == 1, popup(id, "closed"))
        sv.cmd({"do": "ext-press", "id": id}); time.sleep(1)

        tab = sv.cmd({"do": "ext-page", "id": id, "path": "tab.html"})["id"]; time.sleep(2)
        t.ok("the extension's page in a tab has its port", len(state(asker)["open"]) == 1, state(asker)["open"])
        sv.cmd({"do": "close", "id": tab})
        now = settled(asker)
        t.ok("the tab closed, its port goes", now["open"] == [], now["open"])

        two = [opened(id)]
        sv.cmd({"do": "select", "id": site}); time.sleep(0.5)
        if popup(id, "1") is not None: sv.cmd({"do": "ext-press", "id": id})
        two.append(opened(id))
        now = state(asker)
        t.ok("opened again from another tab, only that one's port is open", now["open"] == two[1:], (two, now["open"]))
        sv.cmd({"do": "ext-press", "id": id}); settled(asker)

        sv.ev(asker, "chrome.runtime.sendMessage('panel'); 1"); time.sleep(1)
        sv.cmd({"do": "select", "id": site}); sv.cmd({"do": "ext-press", "id": id}); time.sleep(2.5)
        now = state(asker)
        t.ok("the side panel's page has its port", len(now["open"]) == 1 and now["open"][0].startswith("panel"), now["open"])
        sv.cmd({"do": "sidepanel", "action": "close"})
        now = settled(asker)
        t.ok("the side panel closed, its port goes", now["open"] == [], now["open"])

        gone = sv.cmd({"do": "eval", "id": site, "js": "document.documentElement.getAttribute('data-gone') || ''"}).get("value")
        t.ok("the content script's ports are all still open", state(asker)["content"] == 30 and gone == "", (state(asker)["content"], gone))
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
