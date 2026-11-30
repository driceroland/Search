#!/usr/bin/env python3
"""An extension with clipboardWrite copies to the Mac's clipboard the ways
Chrome lets it (idea 1491). In a hidden probe.

Build first (`./build.sh`), then run it under a guard that keeps the Mac's
clipboard as it was:

    swiftc -O Tests/pbguard.swift -o "$TMPDIR/pbguard"
    "$TMPDIR/pbguard" python3 Tests/extension_clipboard_copy.py

1Password's popup said "Copied" and ⌘V pasted what was there before. A
password manager's popup asks its worker for the secret first, and copies
when the answer comes: by then the click is gone. WebKit lets an extension
page write the clipboard without a click when the extension was granted
clipboardWrite (all of it passes here, 30 Nov); without it, even one round
trip to the worker loses the click, where Chrome keeps it about 5 seconds,
and an offscreen document can't copy at all. Those are printed, not failed.

Checked, each with a marker of its own and the clipboard set to another
first, read back with pbpaste:
- an extension page and the real popup: navigator.clipboard.writeText,
  clipboard.write, execCommand with a selected textarea, execCommand with a
  copy listener — at once, after a round trip to the worker (no click
  left), and copied just before the popup closes itself;
- an offscreen document made for CLIPBOARD: the same four, asked by the
  worker, with the popup open and after it closed;
- an extension without clipboardWrite: what each way does (printed).
Only the markers this script wrote are compared; nothing else on the
clipboard is read out.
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

sv.use("ext-clipboard")
work = Path(tempfile.mkdtemp(prefix="search-extclipboard-"))
METHODS = ["writeText", "write", "exec", "copyEvent"]

COPY_JS = """
async function copyWith(method, text) {
  try {
    if (method === "writeText") { await navigator.clipboard.writeText(text); return "resolved"; }
    if (method === "write") {
      await navigator.clipboard.write([new ClipboardItem({ "text/plain": new Blob([text], { type: "text/plain" }) })]);
      return "resolved";
    }
    if (method === "exec") {
      const area = document.createElement("textarea");
      area.value = text;
      document.body.appendChild(area);
      area.select();
      const ok = document.execCommand("copy");
      area.remove();
      return ok;
    }
    if (method === "copyEvent") {
      const put = (e) => { e.clipboardData.setData("text/plain", text); e.preventDefault(); };
      document.addEventListener("copy", put);
      const ok = document.execCommand("copy");
      document.removeEventListener("copy", put);
      return ok;
    }
    return "no such method";
  } catch (e) { return "threw " + e.name; }
}
"""

SW_JS = """
let making = null;
async function offscreen() {
  if (await chrome.offscreen.hasDocument()) return;
  making = making || chrome.offscreen.createDocument({ url: "offscreen.html", reasons: ["CLIPBOARD"],
    justification: "Copy to the clipboard" });
  try { await making; } finally { making = null; }
}
chrome.runtime.onMessage.addListener((m, sender, reply) => {
  if (m.target === "offscreen") return false;
  (async () => {
    try {
      if (m.ping) { if (!m.quick) await new Promise((r) => setTimeout(r, 1500)); reply({ secret: m.ping }); return; }
      if (m.offscreen) {
        if (m.later) await new Promise((r) => setTimeout(r, m.later));
        await offscreen();
        reply(await chrome.runtime.sendMessage({ target: "offscreen", method: m.offscreen, text: m.text }));
        return;
      }
      reply("unknown");
    } catch (e) { reply("threw " + String(e)); }
  })();
  return true;
});
"""

OFFSCREEN_JS = """
chrome.runtime.onMessage.addListener((m, sender, reply) => {
  if (m.target !== "offscreen") return false;
  copyWith(m.method, m.text).then(reply);
  return true;
});
"""

POPUP_JS = """
window.copyNow = (method, text) => copyWith(method, text);
// As a password manager does: the secret comes from the worker, well after
// the click (1.5 s there, more than WebKit lets a click carry over).
window.copyLater = async (method, text) => {
  const { secret } = await chrome.runtime.sendMessage({ ping: text });
  return copyWith(method, secret);
};
// The worker answers at once: a round trip is all that comes between.
window.copyQuick = async (method, text) => {
  const { secret } = await chrome.runtime.sendMessage({ ping: text, quick: true });
  return copyWith(method, secret);
};
window.copyOffscreen = (method, text) => chrome.runtime.sendMessage({ offscreen: method, text });
// Copied, then the popup closed at once, as a manager's popup does after
// "Copied": the write must not go with the page.
window.copyClose = (method, text) => { copyWith(method, text); setTimeout(() => window.close(), 0); return "closing"; };
// The popup closed straight away; the worker copies through the offscreen
// document a moment later, with no popup left.
window.offscreenClose = (method, text) => {
  chrome.runtime.sendMessage({ offscreen: method, text, later: 800 });
  setTimeout(() => window.close(), 50);
  return "closing";
};
"""


def files(name, permissions):
    return {
        "manifest.json": json.dumps({
            "manifest_version": 3, "name": name, "version": "1.0",
            "background": {"service_worker": "sw.js"},
            "action": {"default_popup": "popup.html"},
            "permissions": permissions,
        }),
        "copy.js": COPY_JS,
        "sw.js": SW_JS,
        "offscreen.html": "<!doctype html><script src=copy.js></script><script src=offscreen.js></script>",
        "offscreen.js": OFFSCREEN_JS,
        "popup.html": "<!doctype html><body><p>popup</p><script src=copy.js></script><script src=popup.js></script>",
        "popup.js": POPUP_JS,
    }


def put(text):
    subprocess.run(["pbcopy"], input=text.encode(), check=True)


def holds(marker):
    """Whether the clipboard holds this marker; nothing else is kept or shown."""
    return subprocess.run(["pbpaste"], capture_output=True).stdout.decode("utf-8", "replace") == marker


def popup_ev(ext_id):
    return lambda js: sv.cmd({"do": "ext-popup", "id": ext_id, "js": js}).get("value")


def run(tid, js, within=12):
    """`js`, a promise, in the tab (or through `tid`, a function that runs
    JavaScript, as in the popup); its JSON, or "timeout"."""
    ev = tid if callable(tid) else (lambda code: sv.ev(tid, code))
    key = f"__r{uuid.uuid4().hex[:8]}"
    ev( f"window.{key}=null;Promise.resolve().then(()=>{js}).then(v=>window.{key}=JSON.stringify(v===undefined?null:v),"
               f"e=>window.{key}=JSON.stringify('threw '+String(e)));1")
    end = time.time() + within
    while time.time() < end:
        value = ev(f"window.{key}")
        if value:
            return json.loads(value)
        time.sleep(0.2)
    return "timeout"


def install(name, permissions):
    folder = work / name.replace(" ", "-")
    folder.mkdir()
    for file, body in files(name, permissions).items(): (folder / file).write_text(body)
    sv.cmd({"do": "ext-folder", "path": str(folder), "yes": True})
    for _ in range(80):
        ext = next((x for x in sv.cmd({"do": "extensions"})["extensions"] if x["name"] == name and x["loaded"]), None)
        if ext: return ext
        time.sleep(0.25)
    return None


def attempt(tid, how, method):
    """One copy: the clipboard set to something else, the copy, then whether
    the marker is there."""
    marker = f"search-probe-1491-{how}-{method}-{uuid.uuid4().hex[:6]}"
    put(f"search-probe-1491-before-{uuid.uuid4().hex[:6]}")
    said = run(tid, f"{how}({json.dumps(method)}, {json.dumps(marker)})")
    time.sleep(0.4)
    return holds(marker), said


def main():
    t = sv.T()
    try:
        sv.setup()
        sv.launch()
        ext = install("Clip Copy", ["clipboardWrite", "offscreen", "storage"])
        t.ok("the extension with clipboardWrite loads", ext is not None)
        if not ext: return t
        tid = sv.cmd({"do": "ext-page", "id": ext["id"], "path": "popup.html"})["id"]
        time.sleep(1.5)
        for how in ("copyNow", "copyLater", "copyOffscreen"):
            for method in METHODS:
                copied, said = attempt(tid, how, method)
                t.ok(f"{how} {method}: on the clipboard", copied, said)

        # The popup itself, as the button opens it.
        pressed = sv.cmd({"do": "ext-press", "id": ext["id"], "yes": True})
        time.sleep(2)
        ev = popup_ev(ext["id"])
        try:
            up = ev("document.title || location.href")
        except RuntimeError as error:
            up = None
            print("  popup:", pressed, error)
        t.ok("the popup opens", bool(up), pressed)
        if up:
            for how in ("copyNow", "copyLater", "copyOffscreen"):
                for method in METHODS:
                    copied, said = attempt(ev, how, method)
                    t.ok(f"popup {how} {method}: on the clipboard", copied, said)
            for how in ("copyClose", "offscreenClose"):
                for method in METHODS:
                    try:
                        ev("1")  # still up from before: pressing again would close it
                    except RuntimeError:
                        sv.cmd({"do": "ext-press", "id": ext["id"], "yes": True})
                        time.sleep(1.5)
                    marker = f"search-probe-1491-{how}-{method}-{uuid.uuid4().hex[:6]}"
                    put(f"search-probe-1491-before-{uuid.uuid4().hex[:6]}")
                    try:
                        said = ev(f"{how}({json.dumps(method)}, {json.dumps(marker)})")
                    except RuntimeError as error:
                        said = str(error)
                    time.sleep(2)
                    t.ok(f"popup {how} {method}: on the clipboard after the popup closed", holds(marker), said)

        bare = install("Clip Bare", ["offscreen", "storage"])
        t.ok("the extension without clipboardWrite loads", bare is not None)
        if bare:
            tid = sv.cmd({"do": "ext-page", "id": bare["id"], "path": "popup.html"})["id"]
            time.sleep(1.5)
            for how in ("copyNow", "copyQuick", "copyLater", "copyOffscreen"):
                for method in METHODS:
                    copied, said = attempt(tid, how, method)
                    print(f"  without clipboardWrite, {how} {method}: copied {copied}, said {said}")
    finally:
        sv.finish()
        shutil.rmtree(work, ignore_errors=True)
    return t


if __name__ == "__main__":
    t = main()
    t.done()
    sys.exit(1 if t.failed else 0)
