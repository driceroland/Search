#!/usr/bin/env python3
"""A space's page comes with its rows, whatever is in front there (#1845).

Build first (`./build.sh`), then `python3 Tests/space_page_ahead.py`
(needs Pillow). A hidden probe in a world of its own (split_view.py's
harness): tabs down the side, two spaces, One with a web page in front and
Two with Search's own Settings page in front; then, in a world of its own,
Two with an empty tab in front, left there for One.
Bench "layershot" stages the window off every screen, where its glides run
at the display's pace and nobody sees it, and pictures the window's layers
as Core Animation holds them, frame after frame.

Switched with ⌃N, the space's rows slide in and the space itself is taken
only once they have stood still a moment (SpaceSwipe.landSoon: 0.8 s, the
pointer moving, or a click). Its page is put in front ahead of that
(Browser.showAhead): a web page halfway through the slide, which the stage
takes at once. Search's own pages and an empty tab are drawn by SwiftUI,
which was never told: the last space's page stayed until the space was
taken, a second after the key. SwiftUI is told now, once the rows stand
still. Checked, on the frames while the rows stand still and the space is
not yet taken:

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


def film(name, index, to):
    """⌃`index` to space `to`: the first frame, the frames on its way
    before it is taken, and the ones once it is."""
    r = sv.cmd({"do": "layershot", "path": f"{OUT}/{name}", "frames": 50, "every": 1 / 30, "wide": True,
                "action": "space", "index": index})
    frames = [(f["space"], Image.open(f["file"]).convert("RGB")) for f in r["frames"] if "file" in f]
    landed = [image for space, image in frames if space == to]
    coming = [image for space, image in frames[1:] if space != to]
    t.ok(f"{name}: the space was taken while filmed, after a moment on its way", len(landed) > 1 and len(coming) > 3,
         [space for space, _ in frames])
    return frames[0][1], coming, landed


def stage():
    OUT.mkdir(exist_ok=True)
    sv.cmd({"do": "layershot", "stage": True, "path": f"{OUT}/staged", "frames": 1})
    time.sleep(1.5)


def settings():
    stage()
    _, coming, landed = film("to settings", 2, "Two")
    if coming and landed:
        # The rows have stood still a while before the space is taken.
        boxes = [differs(image, landed[-1]) for image in coming[-3:]]
        t.ok("⌃2 to Settings: before the space is taken, its page is already the Settings page",
             all(box is None for box in boxes), boxes)
    time.sleep(1.2)
    _, coming, landed = film("back", 1, "One")
    if coming and landed:
        boxes = [differs(image, landed[-1]) for image in coming[-3:]]
        t.ok("⌃1 back from Settings: before the space is taken, its page is already the web page",
             all(box is None for box in boxes), boxes)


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
    before, coming, landed = film("to empty", 2, "Two")
    if coming and landed:
        boxes = [differs(image, before) for image in coming[-3:]]
        t.ok("⌃2 to an empty tab: before the space is taken, the last space's page is gone",
             all(box is not None for box in boxes), boxes)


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
