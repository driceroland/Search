#!/usr/bin/env python3
"""Bookmarks in the sidebar scroll with its tabs when the column overflows (#2702).

Build first (`./build.sh`), then `python3 Tests/sidebar_bookmarks_scroll.py`.
It uses the split suite's hidden probe and reads the column's scroll view
through `columnscroll`: a short bookmarks list stays in the plain layout;
with many bookmarks, they are part of the scroll content with the tabs.
"""
import json
import os
import sys
import time
import uuid
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("sidebar-bookmarks-scroll")
t = sv.T()
BOOKMARKS = 20


def col(**f): return sv.cmd({"do": "columnscroll", **f})


def world(count):
    os.makedirs(sv.SUPPORT, exist_ok=True)
    marks = [{"id": str(uuid.uuid4()).upper(), "title": f"Bookmark {i}",
              "url": f"{sv.BASE}/bookmark-{i}"} for i in range(count)]
    with open(f"{sv.SUPPORT}/bookmarks.json", "w") as file:
        json.dump(marks, file)


def settle(want, within=4):
    until = time.time() + within
    while True:
        state = col()
        if want(state) or time.time() > until: return state
        time.sleep(0.2)


try:
    # A short list and the tabs still fit: nothing scrolls.
    sv.setup(sidebar=True, **{"bookmarks.bar": True, "bookmarks.side": True})
    world(3)
    sv.launch()
    sv.cmd({"do": "resize", "width": 1000, "height": 560, "steps": 1})
    sv.page("one")
    sv.page("two")
    c = settle(lambda state: not state["scrolls"])
    t.ok("bookmarks and tabs fit: the column stays a plain list", not c["scrolls"], c)

    # The bookmark rows alone exceed the viewport, so they must be inside the
    # same scroll document as the tabs, not left above a tabs-only scroller.
    sv.quit()
    sv.setup(sidebar=True, **{"bookmarks.bar": True, "bookmarks.side": True})
    world(BOOKMARKS)
    sv.launch()
    sv.cmd({"do": "resize", "width": 1000, "height": 560, "steps": 1})
    sv.page("one")
    sv.page("two")
    c = settle(lambda state: state["scrolls"])
    t.ok("many bookmarks and tabs overflow: the column scrolls", c["scrolls"], c)
    t.ok("the scroll content includes the bookmark rows", c.get("content", 0) > BOOKMARKS * 20, c)
    measured = c.get("measured", {})
    t.ok("the combined bookmarks and tabs are measured against the scroll room",
         measured.get("needed", 0) > measured.get("room", 1e9), measured)
finally:
    t.done()
    sv.finish()
sys.exit(1 if t.failed else 0)
