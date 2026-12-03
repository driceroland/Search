#!/usr/bin/env python3
"""An extension's manifest shortcuts, pressed on a page, in a hidden probe.

Build first (`./build.sh debug`), then
`python3 Tests/extension_command_keys.py`. It runs a copy of
build/Search.app under a bundle id of its own, hidden, in a world of its own
with split_view.py's harness; the copy, its WebKit folders and the world are
removed afterwards.

A manifest's "Ctrl" is ⌘ on a Mac, as in Chrome, and WebKit reads it so.
Raindrop.io asks for Ctrl+Shift+S: ⇧⌘S, which is Search's Show Tabs in
Sidebar, so its Save page had no key at all, and neither ⇧⌘S nor ⌃⇧S saved
anything. The extension here asks for the same key and a few others; its
worker counts each command chrome.commands.onCommand hands it on the
button's badge. What is checked:

- Ctrl+Shift+S, taken by Search on ⌘, is ⌃⇧S, and ⌃⇧S runs it;
- ⇧⌘S stays Search's and doesn't run it;
- a free Ctrl key (Ctrl+Period) is ⌘. and runs it;
- Alt+Shift+J is ⌥⇧J, and MacCtrl+Shift+E (the "mac" key) ⌃⇧E; both run.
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

sv.use("extension-command-keys")
BUNDLE = "com.officecommun.search.commandkeys"
work = Path(tempfile.mkdtemp(prefix="search-commandkeys-"))
NAME = "Keys"

FILES = {
    "manifest.json": json.dumps({
        "manifest_version": 3, "name": NAME, "version": "1.0",
        "action": {},
        "background": {"service_worker": "background.js"},
        "commands": {
            "save_page": {"suggested_key": {"default": "Ctrl+Shift+S"}, "description": "Save"},
            "dot": {"suggested_key": {"default": "Ctrl+Period"}, "description": "Dot"},
            "free": {"suggested_key": {"default": "Alt+Shift+J"}, "description": "Free"},
            "mac": {"suggested_key": {"default": "Ctrl+Shift+E", "mac": "MacCtrl+Shift+E"}, "description": "Mac"},
        },
    }),
    "background.js": """
let count = 0;
chrome.commands.onCommand.addListener((command) => {
  count += 1;
  chrome.action.setBadgeText({ text: command.slice(0, 1) + count });
});
""",
}


def probe_copy():
    app = work / "Search.app"
    shutil.copytree(Path(sv.ROOT, "build", "Search.app"), app, symlinks=True)
    subprocess.run(["/usr/libexec/PlistBuddy", "-c", f"Set :CFBundleIdentifier {BUNDLE}", str(app / "Contents/Info.plist")], check=True)
    (app / "Contents/embedded.provisionprofile").unlink(missing_ok=True)
    subprocess.run(["codesign", "-f", "-s", "-", "--entitlements", str(Path(sv.ROOT, "Search.entitlements")), "--deep", str(app)],
                   check=True, capture_output=True)
    return str(app)


def ext():
    return next((x for x in sv.cmd({"do": "extensions"})["extensions"] if x["name"] == NAME and x["loaded"]), None)


def badge_after(press, within=4):
    before = (ext() or {}).get("badge", "")
    sv.cmd({"do": "press", **press})
    end = time.time() + within
    while time.time() < end:
        now = (ext() or {}).get("badge", "")
        if now != before: return now
        time.sleep(0.25)
    return before


def main():
    t = sv.T()
    folder = work / "ext"
    folder.mkdir()
    for name, body in FILES.items(): (folder / name).write_text(body)
    sv.APP = probe_copy()
    try:
        sv.setup()
        sv.launch()
        sv.cmd({"do": "ext-answer", "answer": "yes"})
        sv.cmd({"do": "ext-folder", "path": str(folder), "yes": True})
        end = time.time() + 60
        while time.time() < end and not ext(): time.sleep(0.25)
        e = ext()
        t.ok("the extension loads", e is not None)
        if not e: return t
        keys = {c["id"]: c["key"] for c in e.get("commands", [])}
        t.ok("Ctrl+Shift+S, Search's on ⌘, is ⌃⇧S", keys.get("save_page") == "⌃⇧S", keys)
        t.ok("Ctrl+Period is ⌘.", keys.get("dot") == "⌘.", keys)
        t.ok("Alt+Shift+J is ⌥⇧J", keys.get("free") == "⌥⇧J", keys)
        t.ok("MacCtrl+Shift+E is ⌃⇧E", keys.get("mac") == "⌃⇧E", keys)
        sv.page("site")
        time.sleep(1.5)
        b = badge_after({"code": 1, "chars": "s", "mods": ["ctrl", "shift"]})
        t.ok("⌃⇧S runs save_page in the worker", b.startswith("s"), b)
        b2 = badge_after({"code": 1, "chars": "s", "mods": ["cmd", "shift"]}, within=2)
        t.ok("⇧⌘S stays Search's", b2 == b, b2)
        sv.cmd({"do": "press", "code": 1, "chars": "s", "mods": ["cmd", "shift"]})  # the sidebar as it was
        b = badge_after({"code": 47, "chars": ".", "mods": ["cmd"]})
        t.ok("⌘. runs dot", b.startswith("d"), b)
        b = badge_after({"code": 38, "chars": "j", "mods": ["opt", "shift"]})
        t.ok("⌥⇧J runs free", b.startswith("f"), b)
        b = badge_after({"code": 14, "chars": "e", "mods": ["ctrl", "shift"]})
        t.ok("⌃⇧E runs mac", b.startswith("m"), b)
    finally:
        sv.finish()
        for kind in ("WebKit", "Caches", "HTTPStorages"):
            shutil.rmtree(Path.home() / "Library" / kind / BUNDLE, ignore_errors=True)
        shutil.rmtree(work, ignore_errors=True)
    return t


if __name__ == "__main__":
    result = main()
    result.done()
    sys.exit(1 if result.failed else 0)
