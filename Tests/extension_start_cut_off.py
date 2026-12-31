#!/usr/bin/env python3
"""An extension's worker cut off as it starts doesn't keep the next one from
starting, and one that is only slow is left to finish (#2592), in a hidden
probe.

Build first (`./build.sh debug`), then
`python3 Tests/extension_start_cut_off.py`. It runs a copy of
build/Search.app under a bundle id of its own, hidden, in a world of its own
with split_view.py's harness; the copy, its WebKit folders and the world are
removed afterwards.

1Password's worker is a module. Unloaded while its imports still loaded, it
left its web process unable to finish any later start: the popup stayed
blank until that process crashed (WorkerThreadableLoader::cancel, as the
worker's scope was let go). Two extensions, each asked by its content script
on a web page:

- one with a long chain of imports, reloaded before they are all in, with a
  page of its own open, as a popup is, which keeps the web process there for
  the next start: that one starts and answers. Its count of starts says the
  first one really was cut off. A website's page and another extension's,
  open all along, keep their web processes;
- one whose worker takes SLOW seconds to start, past the 30 after which
  WebKit unloads an idle background: it is left to, and answers.

Without the fix the first is never answered, and neither is the second.
"""
import json
import os
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("extension-start-cut-off")
BUNDLE = "com.officecommun.search.startcutoff"
IMPORTS = int(os.environ.get("IMPORTS", "20000"))
# How long the first start is let run: less than its imports take.
CUT = float(os.environ.get("CUT", "0.2"))
SLOW = int(os.environ.get("SLOW", "40"))
work = Path(tempfile.mkdtemp(prefix="search-startcutoff-"))

# Counts the times it ran to its end, and says so to whoever asks.
WORKER = """
const counted = chrome.storage.local.get("starts").then(async v => {
  const starts = (v.starts || 0) + 1;
  await chrome.storage.local.set({ starts });
  return starts;
});
chrome.runtime.onMessage.addListener((m, sender, reply) => { counted.then(starts => reply({ starts })); return true; });
"""


def extension(name, worker):
    folder = work / name
    folder.mkdir()
    (folder / "manifest.json").write_text(json.dumps({
        "manifest_version": 3, "name": name, "version": "1.0", "permissions": ["storage"],
        "background": {"service_worker": "sw.js", "type": "module"},
        "content_scripts": [{"matches": ["http://127.0.0.1/*"], "js": ["ask.js"]}],
    }))
    (folder / "sw.js").write_text(worker)
    (folder / "page.html").write_text("<!doctype html><p>page</p>")
    # Asked again while nothing says anything: the extension's own open page
    # answers for a worker that isn't up yet, with nothing.
    (folder / "ask.js").write_text(
        f"const ask = () => chrome.runtime.sendMessage('ask').then(v => {{ if (v) document.documentElement.dataset.{name} = JSON.stringify(v); else setTimeout(ask, 500); }}, () => setTimeout(ask, 500));\nask();\n")
    return folder


def probe_copy():
    """build/Search.app under a bundle id of its own, signed ad hoc."""
    app = work / "Search.app"
    shutil.copytree(Path(sv.ROOT, "build", "Search.app"), app, symlinks=True)
    subprocess.run(["/usr/libexec/PlistBuddy", "-c", f"Set :CFBundleIdentifier {BUNDLE}", str(app / "Contents/Info.plist")], check=True)
    (app / "Contents/embedded.provisionprofile").unlink(missing_ok=True)
    subprocess.run(["codesign", "-f", "-s", "-", "--entitlements", str(Path(sv.ROOT, "Search.entitlements")), "--deep", str(app)],
                   check=True, capture_output=True)
    return str(app)


def install(folder):
    sv.cmd({"do": "ext-folder", "path": str(folder), "yes": True})
    for _ in range(120):
        found = next((x for x in sv.cmd({"do": "extensions"})["extensions"] if x["name"] == folder.name and x["loaded"]), None)
        if found:
            return found["id"]
        time.sleep(0.1)
    return None


def answer(tid, name, within):
    end = time.time() + within
    while time.time() < end:
        value = sv.ev(tid, f"document.documentElement.dataset.{name} || null")
        if value:
            print(f"       {name}: {value} {within - (end - time.time()):.1f}s after the page")
            return json.loads(value)
        time.sleep(0.5)
    return None


def main():
    t = sv.T()
    long = extension("chain", 'import "./m0.js";\n' + WORKER)
    for i in range(IMPORTS):
        (long / f"m{i}.js").write_text(f'import "./m{i + 1}.js";\n' if i < IMPORTS - 1 else "export {};\n")
    slow = extension("slow", f"const t = Date.now(); while (Date.now() - t < {SLOW * 1000});\n" + WORKER)
    sv.APP = probe_copy()
    try:
        sv.setup()
        sv.launch()
        # A website's page and another extension's, each marked: a page whose
        # process ended is loaded again, without its mark.
        other = install(extension("other", WORKER))
        bystanders = {"a website's page": sv.page("zero"), "another extension's page": sv.cmd({"do": "ext-page", "id": other, "path": "page.html"})["id"]}
        time.sleep(2)
        for tid in bystanders.values():
            sv.ev(tid, "window.__mark = 1")
        id = install(long)
        t.ok("the extension with the long chain of imports loads", id is not None)
        if not id:
            return t
        sv.cmd({"do": "ext-page", "id": id, "path": "page.html"})
        time.sleep(CUT)
        sv.cmd({"do": "ext-reload", "id": id})
        time.sleep(5)
        r = answer(sv.page("one"), "chain", 25)
        t.ok("reloaded as its worker started, the next one starts and answers", r is not None, r)
        t.ok("the first had been cut off", r is not None and r["starts"] == 1, r)
        for name, tid in bystanders.items():
            t.ok(f"{name} was left alone", sv.ev(tid, "window.__mark || 0") == 1)
        t.ok("the slow extension loads", install(slow) is not None)
        r = answer(sv.page("two"), "slow", SLOW + 25)
        t.ok(f"a worker that takes {SLOW}s to start is left to, and answers", r is not None and r["starts"] == 1, r)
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
