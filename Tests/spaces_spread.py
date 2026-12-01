#!/usr/bin/env python3
"""Every space side by side (SpacesSpread.swift), from the button at the foot.

Build first (`./build.sh debug`), then `python3 Tests/spaces_spread.py`
(needs Pillow). A hidden probe in a world of its own (split_view.py's
harness): spaces on, the button on, three spaces with tabs of their own.
The button lays a panel per space out beside the column, each on its own
colour with the window's ground showing between them; pressed again, they go.
"""
import os
import shutil
import subprocess
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

try:
    from PIL import Image
except ImportError:
    sys.exit("spaces_spread needs Pillow (python3 -m pip install pillow)")

sv.use("spaces-spread")
OUT = Path(sv.SUPPORT) / "frames"


def whole(name):
    r = sv.cmd({"do": "film", "whole": True, "path": str(OUT / name), "frames": 1, "every": 0.05})
    return r["frames"][-1]["file"]


def spread(name):
    """The button pressed, and the window once the panels have settled."""
    r = sv.cmd({"do": "film", "action": "spread", "whole": True, "path": str(OUT / name),
                "frames": 12, "every": 0.06})
    return r["frames"][-1]["file"]


def main():
    t = sv.T()
    try:
        sv.setup(sidebar=True, spaces=True, **{"spaces.spread": True})
        subprocess.run(["defaults", "write", sv.SUITE, "look", "-string", "light"])
        sv.launch()
        sv.cmd({"do": "resize", "width": 1300, "height": 820, "steps": 1})
        time.sleep(1.5)
        for url in ["https://example.com/one", "https://example.org/two"]:
            sv.cmd({"do": "open", "url": url})
        sv.cmd({"do": "space", "action": "colour", "colour": 3})
        for name, colour, urls in [("Reading", 5, ["https://example.net/a"]),
                                   ("Studio", 7, ["https://example.com/b", "https://example.org/c"])]:
            sv.cmd({"do": "space", "action": "new", "name": name})
            time.sleep(0.8)
            sv.cmd({"do": "space", "action": "colour", "colour": colour})
            for url in urls:
                sv.cmd({"do": "open", "url": url})
            time.sleep(0.4)
        sv.cmd({"do": "space", "action": "go", "index": 1})
        time.sleep(1.2)
        # A page in front, for its frame to be measured.
        front = sv.cmd({"do": "open", "url": "https://example.com/front"})["id"]
        sv.cmd({"do": "select", "id": front})
        time.sleep(1.5)
        OUT.mkdir(exist_ok=True)

        def pane():
            """The page in the window: where it starts and ends, in points."""
            shown = [f for f in sv.sp("state")["paneFrames"] if f["width"] > 0]
            f = max(shown, key=lambda f: f["width"]) if shown else None
            return (round(f["x"]), round(f["x"] + f["width"])) if f else None

        page_before = pane()
        before = Image.open(whole("before")).convert("RGB")
        after = Image.open(spread("open")).convert("RGB")
        time.sleep(0.6)
        page_spread = pane()
        # The tray, 84, and three panels of 200 with their gaps: 714.
        t.ok("the page shrinks to fit beside the panels, its far edge where it was",
             page_before and page_spread and page_spread[0] >= 714 and abs(page_spread[1] - page_before[1]) <= 2,
             (page_before, page_spread))
        scale = after.size[0] / 1300
        # Right of the column (240 or so wide), where the panels lie: the
        # window changed there, and not past them, where the page shows.
        band = (int(300 * scale), int(200 * scale), int(900 * scale), int(600 * scale))
        changed = sum(1 for a, b in zip(before.crop(band).getdata(), after.crop(band).getdata())
                      if max(abs(x - y) for x, y in zip(a, b)) > 12)
        t.ok("the panels come out beside the column", changed > 2000, changed)

        # The last panel carried onto the first's place: the order on disk
        # is the new one, and marked as the user's, for sync to carry.
        import json
        names = lambda: [x["name"] for x in json.load(open(f"{sv.SUPPORT}/spaces.json"))]
        was = names()
        moved = sv.cmd({"do": "film", "action": "spreadMove", "from": 3, "to": 1, "whole": True,
                        "path": str(OUT / "moved"), "frames": 10, "every": 0.06})["frames"][-1]["file"]
        time.sleep(0.5)
        now = names()
        t.ok("a panel dragged to the front moves its space there, saved", now == [was[2], was[0], was[1]], (was, now))
        kept = subprocess.run(["defaults", "read", sv.SUITE, "spaces.orderKept"], capture_output=True, text=True).stdout.strip()
        t.ok("and the order is kept as the user's", kept == "1", kept)
        shown = Image.open(moved).convert("RGB")
        redrawn = sum(1 for a, b in zip(after.crop(band).getdata(), shown.crop(band).getdata())
                      if max(abs(x - y) for x, y in zip(a, b)) > 12)
        t.ok("and the panels are drawn in the new order", redrawn > 2000, redrawn)

        # A panel's name double-clicked and typed over: kept in spaces.json,
        # for every window and for sync, and drawn on its panel. Blank, it
        # is left as it was.
        before_name = Image.open(whole("named-before")).convert("RGB")
        sv.cmd({"do": "film", "action": "spreadRename", "index": 2, "name": "  Errands  ", "whole": True,
                "path": str(OUT / "renamed"), "frames": 6, "every": 0.06})
        time.sleep(0.5)
        t.ok("a panel's name typed over is kept, trimmed", names()[1] == "Errands", names())
        sv.cmd({"do": "film", "action": "spreadRename", "index": 2, "name": "   ", "whole": True,
                "path": str(OUT / "blank"), "frames": 2, "every": 0.05})
        time.sleep(0.3)
        t.ok("and a blank name leaves it as it was", names()[1] == "Errands", names())
        named = Image.open(whole("named")).convert("RGB")
        # The second panel's heading: past the tray (84) and the first panel.
        head = (int(300 * scale), int(12 * scale), int(480 * scale), int(42 * scale))
        diff = sum(1 for a, b in zip(before_name.crop(head).getdata(), named.crop(head).getdata())
                   if max(abs(x - y) for x, y in zip(a, b)) > 12)
        t.ok("and the panel shows its new name", diff > 100, diff)

        # A panel's icon double-clicked and Music picked from its list: kept
        # in spaces.json as the space menu's Icon keeps it, and drawn.
        icons = lambda: [x.get("icon") for x in json.load(open(f"{sv.SUPPORT}/spaces.json"))]
        sv.cmd({"do": "film", "action": "spreadIcon", "index": 3, "icon": "Music", "whole": True,
                "path": str(OUT / "iconed"), "frames": 6, "every": 0.06})
        time.sleep(0.5)
        t.ok("a panel's icon picked from its list is kept", icons()[2] == "music.note", icons())
        iconed = Image.open(whole("iconed-after")).convert("RGB")
        mark = (int(504 * scale), int(12 * scale), int(530 * scale), int(42 * scale))
        diff = sum(1 for a, b in zip(named.crop(mark).getdata(), iconed.crop(mark).getdata())
                   if max(abs(x - y) for x, y in zip(a, b)) > 12)
        t.ok("and the panel wears it", diff > 20, diff)

        closed = Image.open(spread("closed")).convert("RGB")
        back = sum(1 for a, b in zip(before.crop(band).getdata(), closed.crop(band).getdata())
                   if max(abs(x - y) for x, y in zip(a, b)) > 12)
        t.ok("and go again when it is pressed again", back < 500, back)
        time.sleep(0.6)
        t.ok("and the page has its room back", pane() == page_before, (page_before, pane()))
        # Kept past the world's wipe, to look at, where SPREAD_FRAMES says.
        if os.environ.get("SPREAD_FRAMES"):
            shutil.copytree(OUT, os.environ["SPREAD_FRAMES"], dirs_exist_ok=True)
    finally:
        t.done()
        sv.finish()
    sys.exit(1 if t.failed else 0)


if __name__ == "__main__":
    main()
