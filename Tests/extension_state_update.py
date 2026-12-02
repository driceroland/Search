#!/usr/bin/env python3
"""What an extension keeps, across a relaunch and across an update, in a
hidden probe.

Build first (`./build.sh debug`), then
`python3 Tests/extension_state_update.py`. It runs a copy of
build/Search.app under a bundle id of its own, hidden, in a world of its own
with split_view.py's harness; the copy, its WebKit folders and the world are
removed afterwards.

A password manager (Dashlane) had to be signed into again after every update
of Search, not after an ordinary relaunch. An update differs from a relaunch
in three ways this can play: the app is another build (another version,
signed again), the shim Search writes into each extension changes (its
stamp no longer matches, so every package is prepared again), and the list
of what extensions run changes with it (`extensions.workers`), which clears
the service workers WebKit remembers. A small extension writes to every
place an extension keeps something — storage.local, its pages'
localStorage, IndexedDB from a page and from its worker — and each is read
back, with what runtime.onInstalled said, after a plain relaunch, then after each of the three
alone, then after all three together. (Cache Storage is left out: WebKit
refuses it at a chrome-extension:// address on every launch alike.)

No CryptoKey is stored: WebKit seals one in IndexedDB with a key it keeps in
the login keychain, which a probe never touches.
"""
import json
import plistlib
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("extension-state-update")
BUNDLE = "com.officecommun.search.stateupdate"
work = Path(tempfile.mkdtemp(prefix="search-stateupdate-"))
NAME = "Keeps"

BACKGROUND = """
chrome.runtime.onInstalled.addListener(async (details) => {
  const { heard = [] } = await chrome.storage.local.get("heard");
  heard.push(details.reason + (details.previousVersion ? " " + details.previousVersion : ""));
  await chrome.storage.local.set({ heard });
});
const put = (name, value) => new Promise((done) => {
  const open = indexedDB.open(name, 1);
  open.onupgradeneeded = () => open.result.createObjectStore("s");
  open.onsuccess = () => { const tx = open.result.transaction("s", "readwrite"); tx.objectStore("s").put(value, "k"); tx.oncomplete = () => done(true); tx.onerror = () => done(false); };
  open.onerror = () => done(false);
});
const get = (name) => new Promise((done) => {
  const open = indexedDB.open(name, 1);
  open.onupgradeneeded = () => open.result.createObjectStore("s");
  open.onsuccess = () => { const r = open.result.transaction("s").objectStore("s").get("k"); r.onsuccess = () => done(r.result ?? null); r.onerror = () => done(null); };
  open.onerror = () => done(null);
});
chrome.runtime.onMessage.addListener((message, sender, reply) => {
  if (message === "worker-write") { put("worker", "kept").then(reply); return true; }
  if (message === "worker-read") { get("worker").then(reply); return true; }
});
"""

PAGE = "<!doctype html><title>keeps</title><script src='page.js'></script>"
PAGE_JS = """
window.put = (name, value) => new Promise((done) => {
  const open = indexedDB.open(name, 1);
  open.onupgradeneeded = () => open.result.createObjectStore("s");
  open.onsuccess = () => { const tx = open.result.transaction("s", "readwrite"); tx.objectStore("s").put(value, "k"); tx.oncomplete = () => done(true); tx.onerror = () => done(false); };
  open.onerror = () => done(false);
});
window.get = (name) => new Promise((done) => {
  const open = indexedDB.open(name, 1);
  open.onupgradeneeded = () => open.result.createObjectStore("s");
  open.onsuccess = () => { const r = open.result.transaction("s").objectStore("s").get("k"); r.onsuccess = () => done(r.result ?? null); r.onerror = () => done(null); };
  open.onerror = () => done(null);
});
window.writeAll = async () => {
  await chrome.storage.local.set({ local: "kept" });
  localStorage.setItem("ls", "kept");
  await put("page", "kept");
  const notes = [];
  try { const ok = await chrome.runtime.sendMessage("worker-write"); if (!ok) notes.push("worker: " + ok); } catch (e) { notes.push("worker: " + e); }
  return notes.length ? notes.join("; ") : "written";
};
window.readAll = async () => {
  const out = {};
  out.storageLocal = (await chrome.storage.local.get("local")).local ?? null;
  out.heard = (await chrome.storage.local.get("heard")).heard ?? [];
  out.localStorage = localStorage.getItem("ls");
  out.pageIndexedDB = await get("page");
  try { out.workerIndexedDB = await chrome.runtime.sendMessage("worker-read"); } catch (e) { out.workerIndexedDB = "error: " + e; }
  return out;
};
"""

KINDS = ["storageLocal", "localStorage", "pageIndexedDB", "workerIndexedDB"]


def write(folder):
    folder.mkdir(exist_ok=True)
    (folder / "manifest.json").write_text(json.dumps({
        "manifest_version": 3, "name": NAME, "version": "1.0",
        "permissions": ["storage"],
        "background": {"service_worker": "background.js"},
    }))
    (folder / "background.js").write_text(BACKGROUND)
    (folder / "page.html").write_text(PAGE)
    (folder / "page.js").write_text(PAGE_JS)


def sign(app):
    subprocess.run(["codesign", "-f", "-s", "-", "--entitlements", str(Path(sv.ROOT, "Search.entitlements")), "--deep", str(app)],
                   check=True, capture_output=True)


def probe_copy():
    app = work / "Search.app"
    shutil.copytree(Path(sv.ROOT, "build", "Search.app"), app, symlinks=True)
    subprocess.run(["/usr/libexec/PlistBuddy", "-c", f"Set :CFBundleIdentifier {BUNDLE}", str(app / "Contents/Info.plist")], check=True)
    (app / "Contents/embedded.provisionprofile").unlink(missing_ok=True)
    sign(app)
    return app


def another_build(app, n):
    """The copy as the next update would be: another version and build,
    signed again (a new code hash)."""
    info = app / "Contents/Info.plist"
    with open(info, "rb") as f: plist = plistlib.load(f)
    plist["CFBundleVersion"] = f"9999{n:02d}"
    plist["CFBundleShortVersionString"] = f"9.9.{n}"
    with open(info, "wb") as f: plistlib.dump(plist, f)
    sign(app)


def new_shim(id):
    """What a newer shim does at the next launch: its stamp no longer
    matches, so the package is prepared again."""
    stamp = Path(sv.SUPPORT, "Extensions", id, ".search-shim")
    stamp.unlink(missing_ok=True)
    return not stamp.exists()


def workers_changed():
    """What a newer shim changes in the list (Extensions.workersKey): the
    launch clears the service workers WebKit remembers."""
    subprocess.run(["defaults", "delete", sv.SUITE, "extensions.workers"], capture_output=True)


def loaded():
    for _ in range(80):
        ext = next((x for x in sv.cmd({"do": "extensions"})["extensions"] if x["name"] == NAME and x["loaded"]), None)
        if ext: return ext
        time.sleep(0.25)
    return None


def run(id, call):
    page = sv.cmd({"do": "ext-page", "id": id, "path": "page.html"})["id"]
    time.sleep(1.5)
    js = f"(() => {{ if (!window.__go) {{ window.__go = 1; {call}().then((r) => window.__r = r, (e) => window.__r = {{ error: String(e) }}); }} return JSON.stringify(window.__r ?? null); }})()"
    value = None
    for _ in range(60):
        value = json.loads(sv.cmd({"do": "eval", "id": page, "js": js}).get("value") or "null")
        if value is not None: break
        time.sleep(0.25)
    sv.cmd({"do": "close", "id": page})
    return value


def relaunch(t, label, id):
    sv.quit(); time.sleep(1.5)
    sv.launch()
    t.ok(f"{label}: loads again", loaded() is not None)
    time.sleep(2)
    got = run(id, "readAll") or {}
    for kind in KINDS:
        t.ok(f"{label}: {kind} kept", got.get(kind) == "kept", got.get(kind))
    # An extension told "install" again starts over as a fresh one (a
    # password manager signs out); Chrome says nothing on a browser update.
    t.ok(f"{label}: no onInstalled heard", got.get("heard") == ["install"], got.get("heard"))
    return got


def main():
    t = sv.T()
    folder = work / "ext"
    write(folder)
    app = probe_copy()
    sv.APP = str(app)
    try:
        sv.setup()
        sv.launch()
        sv.cmd({"do": "ext-answer", "answer": "yes"})
        sv.cmd({"do": "ext-folder", "path": str(folder), "yes": True})
        ext = loaded()
        t.ok("the extension loads", ext is not None)
        if not ext: return t
        id = ext["id"]
        time.sleep(1)
        wrote = run(id, "writeAll")
        t.ok("everything written", wrote == "written", wrote)
        got = run(id, "readAll") or {}
        t.ok("everything reads back at once", all(got.get(k) == "kept" for k in KINDS), got)

        relaunch(t, "relaunch", id)
        sv.quit(); time.sleep(1)
        another_build(app, 1)
        relaunch(t, "another build", id)
        sv.quit(); time.sleep(1)
        t.ok("stamp removed", new_shim(id))
        relaunch(t, "new shim", id)
        sv.quit(); time.sleep(1)
        workers_changed()
        relaunch(t, "workers cleared", id)
        sv.quit(); time.sleep(1)
        another_build(app, 2)
        new_shim(id)
        workers_changed()
        relaunch(t, "a whole update", id)
    finally:
        sv.finish()
        shutil.rmtree(work, ignore_errors=True)
        subprocess.run(["/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister",
                        "-u", str(app)], capture_output=True)
    return t


if __name__ == "__main__":
    t = main()
    t.done()
    sys.exit(1 if t.failed else 0)
