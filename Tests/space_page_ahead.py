#!/usr/bin/env python3
"""A space's page comes with its rows, whatever is in front there (#1845).

Build first (`./build.sh`), then `python3 Tests/space_page_ahead.py`
(needs Pillow). A hidden probe in a world of its own (split_view.py's
harness): tabs down the side, two spaces, One with a web page in front and
Two with Search's own Settings page in front; then, in a world of its own,
Two with an empty tab in front, left there for One.
Bench "layershot" stages the window off every screen, where its glides run
at the display's pace and nobody sees it, and pictures the window's layers
as Core Animation holds them. Take the preview when the space is about to
change, so a busy Mac can't miss it between samples.

- going to Settings, the page is already the Settings page, as once landed;
- coming back from it, the page is already the web page, as once landed;
- going to an empty tab, the last space's page is gone.
"""
import json
import os
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

try:
    from PIL import Image, ImageChops
except ImportError:
    sys.exit("space_page_ahead needs Pillow (python3 -m pip install pillow)")

sv.use("space-page-ahead")
t = sv.T()
TWO = "5E4C0000-0000-4000-8000-0000000000E2"
OUT = Path(sv.SUPPORT) / "frames"


def world(front):
    """One: a web page in front. Two: `front`, a tab of its own."""
    os.makedirs(sv.SUPPORT, exist_ok=True)
    json.dump([{"id": sv.FIRST_SPACE.upper(), "name": "One", "colour": 1, "sharesSignIns": True},
               {"id": TWO, "name": "Two", "colour": 3, "sharesSignIns": True}],
              open(f"{sv.SUPPORT}/spaces.json", "w"))
    # Words across the whole page: "/one" alone sat at the page's left
    # edge, outside what differs() compares, so One's page and an empty
    # white one looked the same there and the empty-tab check could never
    # see the page go.
    one = "/" + "-".join(["one"] * 120)
    json.dump({"tabs": [{"url": f"{sv.BASE}{one}", "title": "one"}], "active": 0},
              open(f"{sv.SUPPORT}/session.json", "w"))
    json.dump({"tabs": [front], "active": 0}, open(f"{sv.SUPPORT}/session-{TWO}.json", "w"))


def page(image):
    """The page, short of the column (at most 300 points wide here) and of
    the window's edges."""
    w, h = image.size
    return image.crop((int(w * 0.4), int(h * 0.05), int(w * 0.95), int(h * 0.95))).convert("L")


def differs(a, b):
    return ImageChops.difference(page(a), page(b)).point(lambda v: 255 if v > 24 else 0).getbbox()


def check_switch(name, index, to, empty=False):
    r = sv.cmd({"do": "layershot", "path": f"{OUT}/{name}", "wide": True,
                "action": "space", "index": index, "atLanding": True})
    frames = r["frames"]
    spaces = [f["space"] if "file" in f else None for f in frames]
    start = "One" if index == 2 else "Two"
    captured = spaces == [start, start, to]
    t.ok(f"{name}: captured the preview and landing", captured, spaces)
    if not captured:
        return

    before, preview, after = [Image.open(f["file"]).convert("RGB") for f in frames]
    if empty:
        t.ok(f"{name}: the last space's page is gone before landing", differs(preview, before) is not None)
    else:
        t.ok(f"{name}: preview matches the landed page",
             differs(before, after) is not None and differs(preview, after) is None)


def stage():
    OUT.mkdir(exist_ok=True)
    sv.cmd({"do": "layershot", "stage": True, "path": f"{OUT}/staged", "frames": 1})
    time.sleep(1.5)


def settings():
    stage()
    check_switch("to Settings", 2, "Two")
    check_switch("from Settings", 1, "One")


def empty():
    # An empty tab is never written to a space's file: it is one only in a
    # row kept in memory, as when you leave a new tab for another space.
    stage()
    sv.cmd({"do": "space", "action": "go", "index": 2})
    time.sleep(1)
    sv.sp("newTab")
    time.sleep(0.5)
    sv.cmd({"do": "space", "action": "go", "index": 1})
    time.sleep(1.5)
    check_switch("to New Tab", 2, "Two", empty=True)


try:
    for front, check in [({"url": "search://settings", "title": "Settings"}, settings),
                         ({"url": f"{sv.BASE}/two", "title": "two"}, empty)]:
        sv.setup(sidebar=True, spaces=True)
        world(front)
        sv.launch()
        sv.cmd({"do": "resize", "width": 1100, "height": 760, "steps": 1})
        time.sleep(2)
        check()
        sv.quit()
        time.sleep(0.5)
finally:
    t.done()
    sv.finish()
sys.exit(1 if t.failed else 0)
