#!/usr/bin/env python3
"""History › Clear…, every line pressed (History, Cookies and sign-ins,
Cache), gives back the space sites took on disk, checked in a hidden probe.

Build first (`./build.sh`), then `python3 Tests/clear_everything_space.py`.
It runs in a world of its own with split_view.py's harness: started hidden,
driven through ./bench's socket, everything removed afterwards. Local pages
only, no sound.

A page fills what a site can fill: the HTTP cache (large cacheable files),
Cache Storage, IndexedDB, the origin's private file system and local
storage. The probe's website store is
weighed on disk before, after filling, after the three clears, and again
after the app quits, when WebKit has let go of what it held open (idea 1438:
"about 700 MB still used after clearing everything").
"""
import os
import subprocess
import sys
import time
from http.server import BaseHTTPRequestHandler
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("clear-space-tests")
MB = 1 << 20
CHUNK = os.urandom(MB // 2)
FILES = 200  # 100 MB of HTTP cache, in files the size of a page's pictures
KEPT = 10    # 40 MB each in Cache Storage, IndexedDB and the private file system

FILL = f"""<!doctype html><meta charset=utf-8><title>fill</title><body>fill
<script>
window.__done = false;
(async () => {{
  for (let i = 0; i < {FILES}; i++) await (await fetch('/big/' + i)).arrayBuffer();
  const c = await caches.open('kept');
  for (let i = 0; i < {KEPT}; i++) await c.put('/kept/' + i, new Response(new Uint8Array({4 * MB}).fill(i + 1)));
  await new Promise((ok, no) => {{
    const r = indexedDB.open('kept', 1);
    r.onupgradeneeded = () => r.result.createObjectStore('s');
    r.onerror = no;
    r.onsuccess = () => {{
      const tx = r.result.transaction('s', 'readwrite');
      for (let i = 0; i < {KEPT}; i++) tx.objectStore('s').put(new Blob([new Uint8Array({4 * MB}).fill(i + 7)]), i);
      tx.oncomplete = ok; tx.onerror = no;
    }};
  }});
  // The origin's private file system (OPFS), where web apps keep files.
  const root = await navigator.storage.getDirectory();
  for (let i = 0; i < {KEPT}; i++) {{
    const w = await (await root.getFileHandle('kept' + i, {{create: true}})).createWritable();
    await w.write(new Uint8Array({4 * MB}).fill(i + 3));
    await w.close();
  }}
  localStorage.setItem('kept', 'x'.repeat(100000));
  window.__done = true;
}})().catch(e => window.__done = 'error ' + e);
</script>""".encode()


class H(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path.startswith("/big/"):
            body, kind = CHUNK, "application/octet-stream"
            cache = "public, max-age=31536000"
        else:
            body, kind, cache = FILL, "text/html", "no-cache"
        self.send_response(200)
        self.send_header("Content-Type", kind)
        self.send_header("Cache-Control", cache)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *args):
        pass


sv.srv.RequestHandlerClass = H


# SEARCH_PROBE_APP: a copy of the app under a bundle id of its own (see
# Store.ownContainer), which uses WebKit's default store, as the browser
# people use does, in a container nobody else's: WebKit keeps that store's
# HTTP cache in ~/Library/Caches/<bundle id>, beside its other folders.
OWN = os.environ.get("SEARCH_PROBE_APP")
if OWN:
    sv.APP = OWN
    BUNDLE = subprocess.run(["defaults", "read", f"{OWN}/Contents/Info", "CFBundleIdentifier"],
                            capture_output=True, text=True).stdout.strip()
    assert BUNDLE.startswith("com.officecommun.search.") and BUNDLE != "com.officecommun.search.probe", BUNDLE
    HOME = os.path.expanduser("~")
    PLACES = [f"{HOME}/Library/WebKit/{BUNDLE}", f"{HOME}/Library/Caches/{BUNDLE}"]


def places():
    return PLACES if OWN else sv.stores()[:1]


def wipe_own():
    for path in PLACES if OWN else []:
        subprocess.run(["rm", "-rf", path])


def weigh(path):
    """Bytes on disk under `path`, 0 when it isn't there."""
    if not os.path.exists(path):
        return 0
    out = subprocess.run(["du", "-sk", path], capture_output=True, text=True).stdout.split()
    return int(out[0]) * 1024 if out else 0


def parts(path):
    """The store's biggest folders, for the report."""
    if not os.path.isdir(path):
        return {}
    found = {}
    for name in os.listdir(path):
        found[name] = weigh(os.path.join(path, name))
    return {k: f"{v / MB:.1f} MB" for k, v in sorted(found.items(), key=lambda kv: -kv[1]) if v > 64 * 1024}


def report(label):
    size = 0
    for path in places():
        size += weigh(path)
        print(f"  {label}: {path.split('/Library/')[-1]} {weigh(path) / MB:.1f} MB  {parts(path)}")
    return size


def main():
    t = sv.T()
    try:
        sv.setup()
        wipe_own()
        sv.launch()
        before = report("fresh")
        tab = sv.cmd({"do": "open", "url": f"{sv.BASE.replace('127.0.0.1', 'localhost')}/fill"})["id"]
        for _ in range(120):
            if sv.ev(tab, "window.__done") not in (False, None):
                break
            time.sleep(0.5)
        t.ok("the page filled its caches", sv.ev(tab, "window.__done") is True, sv.ev(tab, "window.__done"))
        time.sleep(3)
        full = report("filled")
        t.ok("the site took over 100 MB", full - before > 100 * MB, full)

        sv.cmd({"do": "ui", "clearhistory": True})
        sv.cmd({"do": "ui", "clearsites": True})
        sv.cmd({"do": "ui", "clearcache": True})
        time.sleep(3)
        cleared = report("cleared, running")
        t.ok("clearing everything gives back what the site took, running",
             cleared - before < 15 * MB, f"{(cleared - before) / MB:.1f} MB left")
        sv.quit()
        time.sleep(2)
        quit_ = report("cleared, quit")
        t.ok("and after quitting", quit_ - before < 15 * MB, f"{(quit_ - before) / MB:.1f} MB left")
    finally:
        sv.finish()
        wipe_own()
        t.done()
    sys.exit(1 if t.failed else 0)


if __name__ == "__main__":
    main()
