#!/usr/bin/env python3
"""While a peek is up, extensions see it as the window's tab in front, with
its address (idea 1521): Bitwarden's popup asks
tabs.query({active: true, currentWindow: true}) for the page to suggest
logins for, and was given the page underneath. In a hidden probe, against a
local site, with a local extension.

Build first (`./build.sh`), then `python3 Tests/extension_peek_active.py`. A
copy of build/Search.app under a bundle id of its own, hidden, in a world of
its own; the copy, its WebKit folders and the world are removed afterwards.

Checked: with a peek in front, the popup's active tab in the current window
is the peek, with its URL, and it is listed in that window; the worker heard
tabs.onActivated for it; put away, the page underneath is the active tab
again, and the peek is gone from the window's tabs.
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

sv.use("extension-peek-active")
BUNDLE = "com.officecommun.search.peekactive"
work = Path(tempfile.mkdtemp(prefix="search-peek-active-"))

FILES = {
    "manifest.json": json.dumps({
        "manifest_version": 3, "name": "PeekActive", "version": "1.0",
        "permissions": ["tabs", "storage"],
        "background": {"service_worker": "sw.js"},
        "action": {"default_popup": "popup.html"},
    }),
    "sw.js": """
const heard = [];
chrome.tabs.onActivated.addListener((info) => {
  chrome.tabs.get(info.tabId).then((tab) => {
    heard.push({ id: info.tabId, windowId: info.windowId, url: tab.url || '' });
    chrome.storage.local.set({ heard });
  }, () => {});
});
""",
    "popup.js": """
(async () => {
  const [active] = await chrome.tabs.query({ active: true, currentWindow: true });
  const all = await chrome.tabs.query({ currentWindow: true });
  const { heard } = await chrome.storage.local.get('heard');
  window.got = { active: active ? { url: active.url || '', id: active.id, windowId: active.windowId, index: active.index } : null,
                 urls: all.map((t) => t.url || ''), heard: heard || [] };
})().catch((e) => { window.got = { error: String(e) }; });
""",
    "popup.html": "<!doctype html><title>Popup</title><body>popup<script src=popup.js></script></body>",
}


def probe_copy():
    app = work / "Search.app"
    shutil.copytree(Path(sv.ROOT, "build", "Search.app"), app, symlinks=True)
    subprocess.run(["/usr/libexec/PlistBuddy", "-c", f"Set :CFBundleIdentifier {BUNDLE}", str(app / "Contents/Info.plist")], check=True)
    (app / "Contents/embedded.provisionprofile").unlink(missing_ok=True)
    subprocess.run(["codesign", "-f", "-s", "-", "--entitlements", str(Path(sv.ROOT, "Search.entitlements")), "--deep", str(app)],
                   check=True, capture_output=True)
    return str(app)


def popup_state(id):
    """The popup opened afresh, and what its script found."""
    try:
        sv.cmd({"do": "ext-popup", "id": id, "js": "1"})
        sv.cmd({"do": "ext-press", "id": id})  # open from before: a press puts it away
        time.sleep(0.6)
    except RuntimeError:
        pass
    sv.cmd({"do": "ext-press", "id": id})
    for _ in range(40):
        time.sleep(0.25)
        try:
            got = sv.cmd({"do": "ext-popup", "id": id, "js": "window.got ? JSON.stringify(window.got) : ''"}).get("value")
        except RuntimeError:
            continue
        if got: return json.loads(got)
    return None


def main():
    t = sv.T()
    sv.APP = probe_copy()
    try:
        sv.setup()
        sv.launch()
        folder = work / "ext"
        for name, body in FILES.items():
            (folder / name).parent.mkdir(parents=True, exist_ok=True)
            (folder / name).write_text(body)
        sv.cmd({"do": "ext-answer", "answer": "yes"})
        sv.cmd({"do": "ext-folder", "path": str(folder), "yes": True})
        ext = None
        for _ in range(40):
            ext = next((x for x in sv.cmd({"do": "extensions"})["extensions"] if x["name"] == "PeekActive" and x["loaded"]), None)
            if ext: break
            time.sleep(0.5)
        t.ok("the extension loads", ext is not None)
        if not ext: return t
        under = sv.cmd({"do": "open", "url": f"{sv.BASE}/underneath"})["id"]
        sv.cmd({"do": "select", "id": under})
        time.sleep(1)
        before = popup_state(ext["id"])
        t.ok("no peek: the active tab is the page", before and before["active"] and before["active"]["url"].endswith("/underneath"), before)
        sv.cmd({"do": "peek", "url": f"{sv.BASE}/peeked"})
        time.sleep(1.5)
        during = popup_state(ext["id"])
        active = (during or {}).get("active") or {}
        t.ok("a peek up: the active tab in the current window is the peek, with its address",
             active.get("url", "").endswith("/peeked"), during)
        t.ok("…listed with the window's tabs, last", during and during["urls"] and during["urls"][-1].endswith("/peeked"), during)
        t.ok("…and the worker heard tabs.onActivated for it, in a window",
             during and any(h["url"].endswith("/peeked") and h["windowId"] > 0 for h in during["heard"]), during)
        sv.cmd({"do": "peek", "url": "close"})
        time.sleep(1)
        after = popup_state(ext["id"])
        t.ok("put away: the page underneath is the active tab again",
             after and after["active"] and after["active"]["url"].endswith("/underneath"), after)
        t.ok("…and the peek is no longer among the window's tabs",
             after and not any(u.endswith("/peeked") for u in after["urls"]), after)
        t.ok("…and the worker heard the page underneath activated again",
             after and after["heard"] and after["heard"][-1]["url"].endswith("/underneath"), after)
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
