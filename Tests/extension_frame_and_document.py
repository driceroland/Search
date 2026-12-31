#!/usr/bin/env python3
"""An extension's worker reaches one frame of a page by its number and its
document's id together, as Chrome lets it (#2664). In a hidden probe.

Build first (`./build.sh`), then `python3 Tests/extension_frame_and_document.py`.
A local page, a frame its script puts in it, and a local extension only.

WebKit refuses tabs.sendMessage and tabs.connect given both a frameId and a
documentId. pCloud Pass sends the login picked in its list with both, so it
never came. Here a script in each frame asks the worker to write to it:
- by both, a message is answered by that frame, and only that one hears it;
- by both, a port opens to that frame;
- by either alone, as before;
- by a document that isn't there any more, or one that isn't in the frame of
  that number, nothing hears it.
"""
import json
import shutil
import sys
import tempfile
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("ext-frame-document")
work = Path(tempfile.mkdtemp(prefix="search-frame-document-"))

FILES = {
    "manifest.json": json.dumps({
        "manifest_version": 3, "name": "FrameDocument", "version": "1.0", "permissions": ["tabs"],
        "background": {"service_worker": "sw.js"},
        "content_scripts": [{"matches": ["http://*/*"], "js": ["page.js"], "all_frames": True}],
    }),
    "page.js": """
const heard = [], frame = window === top ? 'top' : 'framed';
const show = () => { document.documentElement.dataset.heard = JSON.stringify(heard); };
chrome.runtime.onMessage.addListener((m, sender, reply) => { heard.push(m); show(); reply(frame + ' heard ' + m); });
chrome.runtime.onConnect.addListener((port) => port.postMessage(frame + ' on ' + port.name));
window.addEventListener('message', (e) => {
  if (e.data && e.data.result && frame === 'top') document.documentElement.dataset.framed = e.data.result;
});
if (frame === 'top') document.body.append(Object.assign(document.createElement('iframe'), { src: '/inner' }));
setTimeout(async () => {
  const result = JSON.stringify(await chrome.runtime.sendMessage('go'));
  if (frame === 'top') document.documentElement.dataset.top = result; else parent.postMessage({ result }, '*');
}, 800);
""",
    "sw.js": """
chrome.runtime.onMessage.addListener((m, { tab, frameId, documentId }, reply) => {
  if (m !== 'go') return;
  const tell = async (name, options) => {
    try { return await chrome.tabs.sendMessage(tab.id, name, options); } catch (e) { return 'threw ' + (e.message || e); }
  };
  (async () => reply({
    ids: typeof frameId + ' ' + typeof documentId,
    both: await tell('both' + frameId, { frameId, documentId }),
    frame: await tell('frame' + frameId, { frameId }),
    document: await tell('document' + frameId, { documentId }),
    gone: await tell('gone' + frameId, { frameId, documentId: '00000000-0000-4000-8000-000000000000' }),
    // A document that is there, with a number that isn't its frame's.
    apart: await tell('apart' + frameId, { frameId: frameId + 1, documentId }),
    apartPort: await new Promise((done) => {
      setTimeout(() => done('nothing'), 3000);
      const port = chrome.tabs.connect(tab.id, { name: 'apart', frameId: frameId + 1, documentId });
      port.onMessage.addListener(done);
      port.onDisconnect.addListener(() => done('closed'));
    }),
    port: await new Promise((done) => {
      setTimeout(() => done('nothing'), 3000);
      try { chrome.tabs.connect(tab.id, { name: 'p', frameId, documentId }).onMessage.addListener(done); }
      catch (e) { done('threw ' + (e.message || e)); }
    }),
  }))();
  return true;
});
""",
}


def main():
    t = sv.T()
    folder = work / "ext"
    folder.mkdir()
    for name, body in FILES.items():
        (folder / name).write_text(body)
    try:
        sv.setup()
        sv.launch()
        sv.cmd({"do": "ext-folder", "path": str(folder), "yes": True})
        time.sleep(4)
        page = sv.cmd({"do": "open", "url": sv.BASE + "/outer"})["id"]
        said = {}
        for _ in range(60):
            said = json.loads(sv.ev(page, "JSON.stringify(document.documentElement.dataset)") or "{}")
            if "top" in said and "framed" in said:
                break
            time.sleep(0.25)
        for frame in ("top", "framed"):
            got = json.loads(said.get(frame) or "{}")
            t.ok(f"{frame}: it is told by number and document", got.get("ids") == "number string", got)
            t.ok(f"{frame}: by both, it answers", str(got.get("both")).startswith(frame + " heard both"), got)
            t.ok(f"{frame}: by either alone too", str(got.get("frame")).startswith(frame + " heard frame")
                 and str(got.get("document")).startswith(frame + " heard document"), got)
            t.ok(f"{frame}: by both, a port opens to it", got.get("port") == frame + " on p", got)
            t.ok(f"{frame}: a document that has gone isn't answered for", "heard" not in str(got.get("gone")), got)
            t.ok(f"{frame}: a number and a document that don't go together reach nobody",
                 "Receiving end does not exist" in str(got.get("apart")) and str(got.get("apartPort")).startswith("closed"), got)
        heard = json.loads(said.get("heard") or "[]")
        t.ok("the page heard its own only", heard == ["both0", "frame0", "document0"], heard)
    finally:
        sv.finish()
        shutil.rmtree(work, ignore_errors=True)
    return t


if __name__ == "__main__":
    t = main()
    t.done()
    sys.exit(1 if t.failed else 0)
