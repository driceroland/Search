#!/usr/bin/env python3
"""Scripts an extension takes out and puts back as they were don't make the
main process grow, in a hidden probe (#2780).

Build first (`./build.sh debug`), then
`python3 Tests/extension_reregister_memory.py`. It runs a copy of
build/Search.app under a bundle id of its own, hidden, in a world of its own
with split_view.py's harness; the copy, its WebKit folders and the world are
removed afterwards. Local pages only.

React Developer Tools does it at each start of its worker, and WebKit then
sent every open tab its scripts again and kept the copies. Here TABS tabs are
open and an extension's worker goes round ROUNDS times, twice over:

- as it starts, where Search keeps the scripts in place;
- the same some seconds later, when they do reach WebKit, as they all did.

The main process's memory is read before and after each. The first must stay
flat; the second is printed to compare. Afterwards the scripts are still
registered, once each, and run in a tab opened then.
"""
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("extension-reregister-memory")
BUNDLE = "com.officecommun.search.reregister"
TABS = int(os.environ.get("TABS", "18"))
ROUNDS = int(os.environ.get("ROUNDS", "60"))
STARTS = int(os.environ.get("STARTS", "4"))
work = Path(tempfile.mkdtemp(prefix="search-reregister-"))

WORKER = """
const born = Date.now();
const list = [
  { id: "proxy", js: ["proxy.js"], matches: ["<all_urls>"], persistAcrossSessions: true, runAt: "document_start", world: "ISOLATED" },
  { id: "hook", js: ["hook.js"], matches: ["<all_urls>"], persistAcrossSessions: true, runAt: "document_start", world: "MAIN" },
  { id: "more", js: ["proxy.js"], matches: ["<all_urls>"], persistAcrossSessions: true, runAt: "document_end", world: "ISOLATED" },
];
async function round() {
  await chrome.scripting.unregisterContentScripts();
  await chrome.scripting.registerContentScripts(list);
}
let done = 0;
const early = (async () => {
  await round();
  while (done < ROUNDS && Date.now() - born < 4000) { await round(); done++; }
  return done;
})();
chrome.runtime.onMessage.addListener((m, s, reply) => {
  (async () => {
    await early;
    if (m === "late") {
      await new Promise((r) => setTimeout(r, Math.max(0, 6000 - (Date.now() - born))));
      for (let n = 0; n < ROUNDS; n++) await round();
    }
    const now = await chrome.scripting.getRegisteredContentScripts();
    return { born, done, ids: now.map((s) => s.id).sort() };
  })().then(reply, (e) => reply({ error: String(e) }));
  return true;
});
""".replace("ROUNDS", str(ROUNDS))


def probe_copy():
    """build/Search.app under a bundle id of its own, signed ad hoc."""
    app = work / "Search.app"
    shutil.copytree(Path(sv.ROOT, "build", "Search.app"), app, symlinks=True)
    subprocess.run(["/usr/libexec/PlistBuddy", "-c", f"Set :CFBundleIdentifier {BUNDLE}", str(app / "Contents/Info.plist")], check=True)
    (app / "Contents/embedded.provisionprofile").unlink(missing_ok=True)
    subprocess.run(["codesign", "-f", "-s", "-", "--entitlements", str(Path(sv.ROOT, "Search.entitlements")), "--deep", str(app)],
                   check=True, capture_output=True)
    return str(app)


def weight():
    """The main process's physical footprint in MB, once it has settled."""
    time.sleep(6)
    out = subprocess.run(["footprint", "-p", str(sv.pids()[0])], capture_output=True, text=True).stdout
    found = re.search(r"Footprint: ([\d.]+) (KB|MB|GB)", out)
    if not found:
        raise RuntimeError("no footprint: " + out[:300])
    return float(found[1]) * {"KB": 1 / 1024, "MB": 1, "GB": 1024}[found[2]]


def ask(page, message, within=90):
    sv.ev(page, "window.__o = null; chrome.runtime.sendMessage(%s).then((r) => window.__o = JSON.stringify(r ?? null),"
                " (e) => window.__o = JSON.stringify({ error: String(e) })); 1" % json.dumps(message))
    end = time.time() + within
    while time.time() < end:
        got = sv.ev(page, "window.__o")
        if isinstance(got, str):
            return json.loads(got) or {}
        time.sleep(0.25)
    return {}


def loaded():
    for _ in range(120):
        ext = next((e for e in sv.cmd({"do": "extensions"})["extensions"] if e["name"] == "Again" and e["loaded"]), None)
        if ext:
            return ext["id"]
        time.sleep(0.25)
    return None


def main():
    t = sv.T()
    folder = work / "Again"
    folder.mkdir()
    (folder / "manifest.json").write_text(json.dumps({
        "manifest_version": 3, "name": "Again", "version": "1.0", "permissions": ["scripting", "storage"],
        "host_permissions": ["<all_urls>"], "background": {"service_worker": "sw.js"},
    }))
    (folder / "sw.js").write_text(WORKER)
    (folder / "proxy.js").write_text("document.documentElement && (document.documentElement.dataset.proxy = Number(document.documentElement.dataset.proxy || 0) + 1);\n")
    (folder / "hook.js").write_text("window.__hook = (window.__hook || 0) + 1;\n")
    (folder / "page.html").write_text("<!doctype html><p>page</p>")
    sv.APP = probe_copy()
    try:
        sv.setup()
        sv.launch()
        sv.cmd({"do": "ext-folder", "path": str(folder), "yes": True})
        id = loaded()
        t.ok("the extension loads", id is not None)
        if not id:
            return t
        for n in range(TABS):
            sv.page(f"t{n}")

        def look(message):
            page = sv.cmd({"do": "ext-page", "id": id, "path": "page.html"})["id"]
            time.sleep(1)
            got = ask(page, message)
            sv.cmd({"do": "close", "id": page})
            return got

        got = look("how")
        t.ok("its worker runs", got.get("ids") == ["hook", "more", "proxy"], got)

        def grown(message):
            """The growth over STARTS idle unloads and starts of the worker."""
            before, rounds, born = weight(), 0, set()
            for _ in range(STARTS):
                time.sleep(40)
                got = look(message)
                born.add(got.get("born"))
                rounds += got.get("done", 0) + (ROUNDS if message == "late" else 0)
            after = weight()
            print(f"       {message}: {before:.0f} to {after:.0f} MB over {rounds} rounds, {len(born)} starts, {TABS} tabs")
            return after - before, rounds, len(born)

        early, rounds, starts = grown("how")
        t.ok("its worker started again and went round each time", starts == STARTS and rounds >= STARTS * 5, (starts, rounds))
        t.ok("put back as it starts, the main process doesn't grow", early < 15, f"{early:.0f} MB")
        got = look("how")
        t.ok("the scripts are registered, once each", got.get("ids") == ["hook", "more", "proxy"], got)
        tid = sv.page("fresh")
        time.sleep(1)
        ran = sv.ev(tid, "[document.documentElement.dataset.proxy, window.__hook].join()")
        t.ok("and each runs once in a new tab", ran == "2,1", ran)
        late, _, _ = grown("late")
        print(f"       kept in place {early:+.0f} MB, sent to WebKit {late:+.0f} MB")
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
