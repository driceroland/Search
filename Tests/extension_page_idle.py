#!/usr/bin/env python3
"""An extension's script in the page's own world has requestIdleCallback (#2442).

Build first (`./build.sh`), then `python3 Tests/extension_page_idle.py`.
Hidden, in a world of its own with split_view.py's harness; the world and
the extension are removed afterwards.

WebKit has no requestIdleCallback, Chrome gives every page one, and
Search's fallback reached only the isolated worlds. Video Speed
Controller's page script hands each DOM change to it: it threw on every
one, so a video added after the page loaded (a YouTube Short reached from
the home page) never got its controller.
"""
import json
import shutil
import sys
import tempfile
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("bug-page-idle")
work = Path(tempfile.mkdtemp(prefix="search-pageidle-"))
FILES = {
    "manifest.json": json.dumps({
        "manifest_version": 3, "name": "Idle", "version": "1.0",
        "content_scripts": [{"matches": ["http://127.0.0.1/*"], "js": ["page.js"], "world": "MAIN", "run_at": "document_idle"}],
    }),
    "page.js": """
      var root = document.documentElement;
      root.dataset.idleType = typeof requestIdleCallback;
      cancelIdleCallback(requestIdleCallback(function () { root.dataset.idleCancelled = 'ran anyway'; }));
      requestIdleCallback(function (deadline) {
        root.dataset.idleRan = typeof deadline.timeRemaining === 'function' ? 'yes' : 'no deadline';
      });
    """,
}
READ = "JSON.stringify(document.documentElement.dataset)"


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
        ext = None
        for _ in range(60):
            ext = next((x for x in sv.cmd({"do": "extensions"})["extensions"] if x["name"] == "Idle" and x["loaded"]), None)
            if ext:
                break
            time.sleep(0.25)
        t.ok("the extension loads", ext is not None)
        if not ext:
            return t
        tid = sv.cmd({"do": "open", "url": f"{sv.BASE}/idle"})["id"]
        seen = {}
        for _ in range(40):
            seen = json.loads(sv.ev(tid, READ) or "{}")
            if seen.get("idleRan"):
                break
            time.sleep(0.25)
        t.ok("the page-world script finds requestIdleCallback", seen.get("idleType") == "function", seen)
        t.ok("…its callback runs, with a deadline", seen.get("idleRan") == "yes", seen)
        t.ok("…and cancelIdleCallback stops one", "idleCancelled" not in seen, seen)
    finally:
        sv.finish()
        shutil.rmtree(work, ignore_errors=True)
    return t


if __name__ == "__main__":
    t = main()
    t.done()
    sys.exit(1 if t.failed else 0)
