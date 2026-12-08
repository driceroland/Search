#!/usr/bin/env python3
"""An extension's worker stays up while its offscreen document is open
(#2169). In a hidden probe.

Build first (`./build.sh`), then `python3 Tests/extension_offscreen_awake.py`
(about five minutes: it waits out WebKit's idle unload, ~30 s, three times).

WebKit unloads an idle worker and starts a new one for the next event, in
the process of a page the extension already has open. An offscreen document
keeps that process alive, and each start left the last one's document and
global scope behind in it: Tampermonkey's process grew about 5 MB a restart,
to 2.9 GB in 3.5 hours (WebKit bug 334662). So while an extension has an
offscreen document, Search keeps its worker from going idle: no restarts,
nothing left behind.

A local extension whose worker counts its starts in storage.local:
- with its offscreen document open, the worker isn't restarted across 75 s
  idle, more than twice WebKit's idle time;
- the worker's message reaches the document and its answer comes back; the
  document's message reaches the worker and its answer comes back; the
  document reads and writes storage.local;
- once the document is closed, the worker unloads when idle, as before: the
  next message starts it again;
- the same once the extension is turned off with its document open and on
  again: the closed document asks nothing more.

The document asks 20 s after its last answer (ExtensionOffscreen.awakeEvery)
and gives up on an answer after 10 s, so at most one ping is in flight;
WebKit's idle time is about 30 s.
"""
import json
import shutil
import sys
import tempfile
import time
import uuid
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("ext-offscreen-awake")
work = Path(tempfile.mkdtemp(prefix="search-offscreen-awake-"))
NAME = "OffscreenAwake"
IDLE = 75

FILES = {
    "manifest.json": json.dumps({
        "manifest_version": 3, "name": NAME, "version": "1.0",
        "description": "A worker that counts its starts, and an offscreen document.",
        "background": {"service_worker": "sw.js"},
        "permissions": ["offscreen", "storage"],
    }),
    "sw.js": """
const started = chrome.storage.local.get({ starts: 0 }).then(({ starts }) => chrome.storage.local.set({ starts: starts + 1 }));
chrome.runtime.onMessage.addListener((m, sender, reply) => {
  if (m === 'make') {
    started.then(() => chrome.offscreen.createDocument({ url: 'offscreen.html', reasons: ['DOM_PARSER'], justification: 'test' }))
      .then(() => reply('made'), (e) => reply('threw ' + e));
    return true;
  }
  if (m === 'close') { chrome.offscreen.closeDocument().then(() => reply('closed'), (e) => reply('threw ' + e)); return true; }
  if (m === 'hello') { started.then(() => reply('awake')); return true; }
  // The worker asks the document, and passes its answer on.
  if (m === 'toDocument') {
    chrome.runtime.sendMessage({ to: 'offscreen', ask: 'echo' }).then(reply, (e) => reply('threw ' + e));
    return true;
  }
  // The document's own message to the worker.
  if (m && m.from === 'offscreen') { reply('worker heard ' + m.say); return; }
  // The page asks the document to message the worker, and to use storage.
  if (m === 'fromDocument') {
    chrome.runtime.sendMessage({ to: 'offscreen', ask: 'call' }).then(reply, (e) => reply('threw ' + e));
    return true;
  }
});
""",
    "offscreen.html": "<!doctype html><script src=offscreen.js></script>",
    "offscreen.js": """
chrome.runtime.onMessage.addListener((m, sender, reply) => {
  if (!m || m.to !== 'offscreen') return;
  if (m.ask === 'echo') { reply('document heard'); return; }
  if (m.ask === 'call') {
    (async () => {
      const back = await chrome.runtime.sendMessage({ from: 'offscreen', say: 'hi' });
      const mark = String(Math.random());
      await chrome.storage.local.set({ mark });
      const read = (await chrome.storage.local.get('mark')).mark;
      return { back, storage: read === mark };
    })().then(reply, (e) => reply('threw ' + e));
    return true;
  }
});
""",
    "page.html": "<!doctype html><title>page</title>",
}


def run(tid, js, within=15):
    """`js`, a promise, in the tab; its JSON, or "timeout"."""
    key = f"__r{uuid.uuid4().hex[:8]}"
    sv.ev(tid, f"window.{key}=null;Promise.resolve().then(()=>{js}).then(v=>window.{key}=JSON.stringify(v===undefined?null:v),"
               f"e=>window.{key}=JSON.stringify('threw '+String(e)));1")
    end = time.time() + within
    while time.time() < end:
        value = sv.ev(tid, f"window.{key}")
        if value:
            return json.loads(value)
        time.sleep(0.2)
    return "timeout"


def page(ext):
    """One of the extension's pages, for a moment: what it is asked, through
    it, then it's closed again so only the offscreen document stays open."""
    tid = sv.cmd({"do": "ext-page", "id": ext["id"], "path": "page.html"})["id"]
    time.sleep(1)
    return tid


def starts(ext):
    tid = page(ext)
    n = run(tid, "chrome.storage.local.get({starts: 0}).then(r => r.starts)")
    sv.cmd({"do": "close", "id": tid})
    return n


def ask(ext, message):
    tid = page(ext)
    said = run(tid, f"chrome.runtime.sendMessage({json.dumps(message)})", within=20)
    sv.cmd({"do": "close", "id": tid})
    return said


def idle(what):
    for i in range(IDLE // 15):
        time.sleep(15)
        print(f"  {what}: idle {(i + 1) * 15}/{IDLE} s", flush=True)


def main():
    t = sv.T()
    try:
        folder = work / NAME
        folder.mkdir()
        for file, body in FILES.items(): (folder / file).write_text(body)
        sv.setup(); sv.launch()
        sv.cmd({"do": "ext-folder", "path": str(folder), "yes": True})
        ext = None
        for _ in range(80):
            ext = next((x for x in sv.cmd({"do": "extensions"})["extensions"] if x["name"] == NAME and x["loaded"]), None)
            if ext: break
            time.sleep(0.25)
        if not ext:
            t.ok("the extension loads", False, sv.cmd({"do": "extensions"}))
            return 1

        t.ok("the worker makes its offscreen document", ask(ext, "make") == "made")
        first = starts(ext)
        idle("document open")
        t.ok("with the document open, the worker isn't restarted when idle",
             ask(ext, "hello") == "awake" and starts(ext) == first, (first, starts(ext)))
        t.ok("the worker's message reaches the document, and its answer comes back",
             ask(ext, "toDocument") == "document heard")
        said = ask(ext, "fromDocument")
        t.ok("the document's message reaches the worker, and its answer comes back",
             isinstance(said, dict) and said.get("back") == "worker heard hi", said)
        t.ok("the document reads and writes storage.local", isinstance(said, dict) and said.get("storage") is True, said)
        t.ok("and the worker still wasn't restarted", starts(ext) == first, (first, starts(ext)))

        t.ok("the worker closes its document", ask(ext, "close") == "closed")
        before = starts(ext)
        idle("document closed")
        t.ok("with no document, the idle worker unloads as before: the next message starts it",
             ask(ext, "hello") == "awake" and starts(ext) == before + 1, (before, starts(ext)))

        # Turned off with its document open, and on again: the old document
        # is closed with it and asks nothing more, so the new worker unloads
        # when idle.
        t.ok("a new document is made", ask(ext, "make") == "made")
        sv.cmd({"do": "ext-enable", "id": ext["id"], "on": False})
        time.sleep(2)
        sv.cmd({"do": "ext-enable", "id": ext["id"], "on": True})
        for _ in range(80):
            if any(x["id"] == ext["id"] and x["loaded"] for x in sv.cmd({"do": "extensions"})["extensions"]): break
            time.sleep(0.25)
        t.ok("turned off and on again, its worker answers", ask(ext, "hello") == "awake")
        before = starts(ext)
        idle("turned off and on")
        t.ok("the document closed with it asks nothing more: the idle worker unloads, the next message starts it",
             ask(ext, "hello") == "awake" and starts(ext) == before + 1, (before, starts(ext)))
    finally:
        t.done(); sv.finish()
        shutil.rmtree(work, ignore_errors=True)
    return 1 if t.failed else 0


if __name__ == "__main__":
    if sys.platform != "darwin":
        sys.exit("Tests/extension_offscreen_awake.py requires macOS and a built Search.app")
    sys.exit(main())
