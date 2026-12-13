#!/usr/bin/env python3
"""With the tabs across the top, the bookmarks bar sits under them (#2325),
in a hidden probe.

Build first (`./build.sh`), then `python3 Tests/bookmarks_bar_under_tabs.py`.
It uses the split suite's harness: started hidden in a world of its own,
everything removed afterwards, no window ever on screen.

Since 1.0.27 the bar was drawn at the window's top, over the strip of tabs,
which showed only their lower edge under it. The settings are the
reporter's: the tabs across the top, the bar on with icons only, no address
row. Beside the column, which has no strip, the bar stays at the top.
"""
import json
import os
import sys
import uuid
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("bookmarks-bar-under-tabs")
STRIP, BAR = 52, 30


def mark(title, url): return {"id": str(uuid.uuid4()).upper(), "title": title, "url": url}


def folder(title, children): return {"id": str(uuid.uuid4()).upper(), "title": title, "children": children}


def run(t, sidebar):
    sv.setup(sidebar=sidebar, **{"bookmarks.bar": True, "bookmarks.iconsOnly": True, "address.shown": False,
                                 "tabs.address": False, "tabs.liquid": True})
    os.makedirs(sv.SUPPORT, exist_ok=True)
    json.dump([folder("Work", [mark("In", f"{sv.BASE}/in")]), mark("Alpha", f"{sv.BASE}/a"), mark("Beta", f"{sv.BASE}/b")],
              open(f"{sv.SUPPORT}/bookmarks.json", "w"))
    sv.launch()
    sv.page("a")
    r = sv.cmd({"do": "bar", "width": 1100})
    tops = [f[1] for f in r["frames"]]
    where = "across the top" if not sidebar else "in the column"
    if sidebar:
        t.ok(f"tabs {where}: the bar is at the window's top beside the column", all(0 <= y < BAR for y in tops), tops)
        t.ok(f"tabs {where}: the page starts under the bar", r.get("pageTop") is not None and r["pageTop"] >= BAR, r.get("pageTop"))
    else:
        t.ok(f"tabs {where}: every bookmark is under the strip of tabs, not over it", all(STRIP <= y < STRIP + BAR for y in tops), tops)
        t.ok(f"tabs {where}: the page starts under the strip and the bar", r.get("pageTop") is not None and r["pageTop"] >= STRIP + BAR, r.get("pageTop"))
    sv.quit()


def main():
    t = sv.T()
    try:
        run(t, sidebar=False)
        run(t, sidebar=True)
    finally:
        t.done(); sv.finish()
    sys.exit(1 if t.failed else 0)


if __name__ == "__main__":
    main()
