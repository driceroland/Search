#!/usr/bin/env python3
"""⌘S on a page slow to draw at its new size, in a hidden probe.

Build first (`./build.sh`), then `python3 Tests/fold_cover.py`. It uses the
split suite's harness: started hidden in a world of its own, no window shown,
moved or resized, everything removed afterwards.

The page is laid out at its new room on every frame of the slide, so a page
busy on resize no longer holds the column up waiting to be drawn at its new
size, and no cover is laid over it: the column starts at once, the page's
view changes size with it and WebKit catches up on its own. Read through the
bench's `foldtime`: the page's width and the column's position at the end of
each pass of the main run loop. Card, edge to edge and Reduce animations.

And ⌘S with the column out over the page (the pointer at the edge brought
it): it stays where it is. It was put away for a frame, the page bare where
it had been with the window's buttons over it, and slid out again.
"""
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("fold-cover")
t = sv.T()

# 250 ms of work on every resize: drawn at the new size only after it.
BUSY = "window.addEventListener('resize',function(){var t=Date.now();while(Date.now()-t<250){}});1"


def check(label, instant=False):
    tab = sv.page("cover")
    sv.cmd({"do": "eval", "id": tab, "js": BUSY})
    time.sleep(0.3)
    a = sv.cmd({"do": "foldtime"})
    passes = a["passes"]
    widths = [p["page"] for p in passes]
    t.ok(f"{label}: folded", a["folded"], a)
    t.ok(f"{label}: no cover is laid over the page", a.get("covers", 0) == 0, a.get("covers"))
    between = {round(w, 1) for w in widths if a["pageBefore"] + 0.5 < w < widths[-1] - 0.5}
    if instant:
        t.ok(f"{label}: with no animation the page takes its room at once", widths and widths[0] == widths[-1] and len(between) == 0, widths[:3])
    else:
        t.ok(f"{label}: the page widens in several steps", len(between) >= 4, sorted(between))
    moved = [p["at"] for p in passes if isinstance(p.get("column"), (int, float)) and p["column"] < 0]
    t.ok(f"{label}: the column starts at once, not waiting for the page", bool(moved) and moved[0] <= 100, moved[:3])
    time.sleep(0.6)
    b = sv.cmd({"do": "foldtime"})
    t.ok(f"{label}: showing it lays none", not b["folded"] and b.get("covers") == 0, (b["folded"], b.get("covers")))
    time.sleep(0.6)


def from_peek(label):
    sv.cmd({"do": "foldtime"}); time.sleep(0.6)
    sv.cmd({"do": "columnscroll", "peek": True})
    a = sv.cmd({"do": "foldtime"})
    away = [(x["at"], x["folded"], x["peeking"]) for x in a["passes"] if x["folded"] and not x["peeking"]]
    t.ok(f"{label}: ⌘S on the column out over the page keeps it out", not a["folded"] and not away, away or a)
    xs = [x["column"] for x in a["passes"] if isinstance(x.get("column"), (int, float))]
    t.ok(f"{label}: …where it was, never put away on the way", bool(xs) and min(xs) > 0, xs[:8])
    time.sleep(0.6)


try:
    sv.setup(sidebar=True); sv.launch()
    check("card")
    from_peek("card")
    sv.quit()
    sv.setup(**{"sidebar": True, "layout.cards": False}); sv.launch()
    check("edge to edge")
    sv.quit()
    sv.setup(**{"sidebar": True, "motion.instant": True}); sv.launch()
    check("Reduce animations", instant=True)
finally:
    t.done(); sv.finish()
sys.exit(1 if t.failed else 0)
