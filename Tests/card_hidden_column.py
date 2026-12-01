#!/usr/bin/env python3
"""The page as a card keeps its card with the column hidden until the
pointer reaches the edge (idea 1522), in a hidden probe.

Build first (`./build.sh`), then `python3 Tests/card_hidden_column.py`. A
world of its own (split_view.py's harness), started hidden, nothing shown.
With Glass (Frosted) and the page as a card, turning on Hide the column
until the pointer reaches the edge took the page edge to edge, its card's
gap, edge and round corners gone, as ⌘S does. That is how such a column
rests, so the card stays: the page a gap in from every side. ⌘S with the
column kept still goes edge to edge.
"""
import subprocess
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("card-hidden-col")


def page():
    f = sv.sp("state")["paneFrames"][0]
    return f["x"], f["y"], f["width"], f["height"]


def main():
    t = sv.T()
    try:
        sv.setup(sidebar=True, **{"layout.cards": True, "window.glass": True, "privacy.httpsFirst": False})
        subprocess.run(["defaults", "write", sv.SUITE, "window.glass.style", "frosted"])
        sv.launch()
        sv.cmd({"do": "resize", "width": 1200, "height": 760, "steps": 1})
        sv.page("one")
        time.sleep(1)
        x, y, w, h = page()
        t.ok("column out: a card beside it", x > 200 and y == 8 and x + w == 1192 and y + h == 752, (x, y, w, h))
        sv.cmd({"do": "ui", "hides": True})
        time.sleep(1.5)
        p = sv.cmd({"do": "probe"})
        t.ok("the column is hidden", p.get("folded") and p.get("sideHides"), p.get("folded"))
        x, y, w, h = page()
        t.ok("hidden till the edge: still a card, a gap in from every side",
             x == 8 and y == 8 and x + w == 1192 and y + h == 752, (x, y, w, h))
        sv.cmd({"do": "ui", "hides": False})
        time.sleep(1.5)
        sv.cmd({"do": "ui", "folded": True})
        time.sleep(1.5)
        t.ok("⌘S with the column kept: edge to edge, as before", page() == (0, 0, 1200, 760), page())
    finally:
        sv.finish()
    t.done()
    sys.exit(1 if t.failed else 0)


if __name__ == "__main__":
    main()
