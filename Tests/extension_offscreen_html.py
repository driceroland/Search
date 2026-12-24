#!/usr/bin/env python3
"""An extension's offscreen document copies HTML with execCommand("copy") and
a copy listener, as Paper Snapshot does (idea 1130). In a hidden probe.

Build first (`./build.sh`), then run it under the guard that keeps the Mac's
clipboard as it was, since WebKit's own copy goes there:

    swiftc -O Tests/pbguard.swift -o "$TMPDIR/pbguard"
    "$TMPDIR/pbguard" python3 Tests/extension_offscreen_html.py

What Search writes goes to a pasteboard of its own (SEARCH_CLIPBOARD), which
is the one read here; the Mac's clipboard is never read. A copy of
build/Search.app under a bundle id of its own, in a world of its own with
split_view.py's harness; the copy, its WebKit folders and the world are
removed afterwards.

Paper Snapshot's offscreen.js puts text/html and nothing else. Where WebKit
refuses the copy, Search carried only text/plain over; where it takes it
(macOS 26.7), it cleans the HTML, dropping comments and handlers. Checked:
text/html alone and with text/plain reach Search's write as the extension
wrote them, and nothing does for an extension without clipboardWrite.
"""
import json
import shutil
import subprocess
import sys
import tempfile
import time
import uuid
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("extension-offscreen-html")
BUNDLE = "com.officecommun.search.offscreenhtml"
BOARD = f"search-probe-{uuid.uuid4().hex}"
MARKUP = "<x-paper-html data-v=\"1\"><section onclick=\"go()\" style='color:red'>caf\u00e9</section><!-- kept --></x-paper-html>"
work = Path(tempfile.mkdtemp(prefix="search-offscreen-html-"))

SW = """
let making = null;
chrome.runtime.onMessage.addListener((m, sender, reply) => {
  if (m.target === 'offscreen') return false;
  (async () => {
    if (!await chrome.offscreen.hasDocument()) {
      making = making || chrome.offscreen.createDocument({ url: 'offscreen.html', reasons: ['CLIPBOARD'], justification: 'copy' });
      await making;
    }
    reply(await chrome.runtime.sendMessage({ target: 'offscreen', data: m.data }));
  })().catch((e) => reply('threw ' + e));
  return true;
});
"""
OFFSCREEN = """
chrome.runtime.onMessage.addListener((m, sender, reply) => {
  if (m.target !== 'offscreen') return false;
  const put = (e) => { e.preventDefault(); for (const [type, value] of Object.entries(m.data)) type.startsWith('+') ? e.clipboardData.items.add(value, type.slice(1)) : e.clipboardData.setData(type, value); };
  document.addEventListener('copy', put);
  const said = document.execCommand('copy');
  document.removeEventListener('copy', put);
  reply(said);
  return false;
});
"""
PAGE = """
window.copy = (data) => { window.said = null; chrome.runtime.sendMessage({ data }).then((v) => { window.said = JSON.stringify(v ?? null); }); return 1; };
"""


def board(js):
    """`js` over the probe's own pasteboard, b."""
    script = (f"ObjC.import('AppKit'); const b = $.NSPasteboard.pasteboardWithName('{BOARD}'); "
              f"const read = (t) => {{ const s = b.stringForType(t); return s.isNil() ? null : ObjC.unwrap(s); }}; JSON.stringify({js})")
    out = subprocess.run(["osascript", "-l", "JavaScript", "-e", script], capture_output=True, text=True, check=True).stdout
    return json.loads(out) if out.strip() else None


def copied():
    return board("[read('public.html'), read('public.utf8-plain-text')]")


def probe_copy():
    app = work / "Search.app"
    shutil.copytree(sv.APP, app, symlinks=True)
    subprocess.run(["/usr/libexec/PlistBuddy", "-c", f"Set :CFBundleIdentifier {BUNDLE}", str(app / "Contents/Info.plist")], check=True)
    (app / "Contents/embedded.provisionprofile").unlink(missing_ok=True)
    subprocess.run(["codesign", "-f", "-s", "-", "--entitlements", str(Path(sv.ROOT, "Search.entitlements")), "--deep", str(app)],
                   check=True, capture_output=True)
    return str(app)


def install(name, permissions):
    folder = work / name
    folder.mkdir()
    files = {
        "manifest.json": json.dumps({"manifest_version": 3, "name": name, "version": "1.0",
                                     "background": {"service_worker": "sw.js"}, "permissions": permissions}),
        "sw.js": SW, "offscreen.js": OFFSCREEN, "page.js": PAGE,
        "offscreen.html": "<!doctype html><script src=offscreen.js></script>",
        "page.html": "<!doctype html><script src=page.js></script>",
    }
    for file, body in files.items(): (folder / file).write_text(body)
    sv.cmd({"do": "ext-folder", "path": str(folder), "yes": True})
    for _ in range(80):
        ext = next((x for x in sv.cmd({"do": "extensions"})["extensions"] if x["name"] == name and x["loaded"]), None)
        if ext: break
        time.sleep(0.25)
    tid = sv.cmd({"do": "ext-page", "id": ext["id"], "path": "page.html"})["id"]
    time.sleep(1.5)
    return tid


def copy(tid, data, within=15):
    """What execCommand said, and what the pasteboard then holds."""
    board("b.clearContents")
    sv.ev(tid, f"copy({json.dumps(data)})")
    end = time.time() + within
    said = None
    while said is None and time.time() < end:
        time.sleep(0.2)
        said = sv.ev(tid, "window.said")
    time.sleep(0.5)
    return (json.loads(said) if said else "timeout"), copied()


def main():
    t = sv.T()
    sv.APP = probe_copy()
    try:
        sv.setup()
        sv.launch(env={"SEARCH_CLIPBOARD": BOARD})
        tid = install("HtmlCopy", ["clipboardWrite", "offscreen"])
        html = "<meta charset='utf-8'>" + MARKUP
        for name, data, want in (("text/html alone", {"text/html": MARKUP}, [html, None]),
                                 ("text/html with text/plain", {"text/html": MARKUP, "text/plain": "words"}, [html, "words"])):
            said, got = copy(tid, data)
            t.ok(f"{name}: copied, as written", said is True and got == want, (said, got))
        # Put in with items.add ("+"), the same; with a type of its own beside
        # it, the copy stays WebKit's where WebKit took it, on the clipboard.
        said, got = copy(tid, {"+text/html": MARKUP, "+text/plain": "words"})
        t.ok("put in with items.add: copied, as written", said is True and got == [html, "words"], (said, got))
        said, got = copy(tid, {"text/html": MARKUP, "+web/custom": "1"})
        t.ok("with a type of its own: not written without it", said is True and got in ([None, None], [html, None]), (said, got))
        print("   " + ("WebKit took the copies itself" if got == [None, None] else "WebKit refused the copies"))
        bare = install("HtmlBare", ["offscreen"])
        said, got = copy(bare, {"text/html": MARKUP}, 8)
        t.ok("without clipboardWrite: nothing written", said is not True and got == [None, None], (said, got))
    finally:
        sv.finish()
        for kind in ("WebKit", "Caches", "HTTPStorages"):
            shutil.rmtree(Path.home() / "Library" / kind / BUNDLE, ignore_errors=True)
        shutil.rmtree(work, ignore_errors=True)
        board("b.releaseGlobally")
    return t


if __name__ == "__main__":
    t = main()
    t.done()
    sys.exit(1 if t.failed else 0)
