#!/usr/bin/env python3
"""⌘S on a page slow to draw at its new size, in a hidden probe (idea 737).

Build first (`./build.sh`), then `python3 Tests/fold_cover.py`. It uses the
split suite's harness: started hidden in a world of its own, no window shown,
moved or resized, everything removed afterwards.

With Reduce animations on, the sidebar waits for a slow page's new frame
before hiding, up to 0.12 s. The strip of the page that has yet to draw is
covered with its background colour until WebKit catches up.
Animated sidebar toggles resize the viewport as they move (fold_flash.py).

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


def check(label):
    tab = sv.page("cover")
    sv.cmd({"do": "eval", "id": tab, "js": BUSY})
    time.sleep(0.3)
    a = sv.cmd({"do": "foldtime"})
    passes = a["passes"]
    t.ok(f"{label}: folded", a["folded"], a)
    t.ok(f"{label}: the room the page grew into was covered", a.get("covers", 0) >= 1, a.get("covers"))
    t.ok(f"{label}: the cover goes once the page is drawn", a.get("coveredAfter") == 0, a.get("coveredAfter"))
    # Gone at once under Reduce animations, the column left its place a
    # flat band of the page's ground until the page was drawn (idea 1254).
    # It waits for the page for up to 0.12 s.
    gone = [p["at"] for p in passes if isinstance(p.get("column"), (int, float)) and p["column"] < 0]
    t.ok(f"{label}: the column waits for the page before it goes", bool(gone) and gone[0] >= 110, gone[:3])
    time.sleep(0.5)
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
    sv.page("peek")
    from_peek("card")
    sv.quit()
    sv.setup(**{"sidebar": True, "motion.instant": True}); sv.launch()
    check("Reduce animations")
finally:
    t.done(); sv.finish()
sys.exit(1 if t.failed else 0)
