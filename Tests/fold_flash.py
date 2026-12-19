#!/usr/bin/env python3
"""⌘S moves the page with the column, in a hidden probe.

Build first (`./build.sh`), then `python3 Tests/fold_flash.py`. It uses the
split suite's harness: started hidden in a world of its own, no window shown,
moved or resized, everything removed afterwards.

The page is laid out at the room the column leaves on every frame of the
slide: hiding the column widens it progressively, and showing the column
narrows it progressively, at the same time as the column moves. It does not
keep its old width through the slide and jump to its new one once the slide
is over. Read through the bench's `foldtime`: the page's width and the
column's folded state at the end of each pass of the main run loop.
"""
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("fold-flash")
t = sv.T()


def fold():
    return sv.cmd({"do": "foldtime"})


def moved(passes, before, after):
    """The widths strictly between the old and the new, and the timings of
    the first and the biggest change."""
    total = abs(after - before)
    between = [p["page"] for p in passes if min(before, after) + 0.5 < p["page"] < max(before, after) - 0.5]
    steps = [(p["at"], abs(p["page"] - before)) for p in passes if abs(p["page"] - before) > 0.5]
    first = steps[0][0] if steps else 9999
    changes = [abs(b - a) for a, b in zip([before] + [p["page"] for p in passes], [p["page"] for p in passes])]
    return len(set(round(w, 1) for w in between)), first, max(changes) / total if total else 1


def check(label):
    a = fold()
    passes = a["passes"]
    before = a["pageBefore"]
    after = passes[-1]["page"] if passes else 0
    t.ok(f"{label} hide: folded", a["folded"], a)
    t.ok(f"{label} hide: the page is wider", after > before, (before, after))
    count, first, biggest = moved(passes, before, after)
    t.ok(f"{label} hide: the page widens in several steps during the slide ({first} ms, {count} widths)", count >= 4, (count, first))
    t.ok(f"{label} hide: it starts as the column goes", first <= 120, first)
    t.ok(f"{label} hide: no single jump is half the change", biggest <= 0.5, biggest)
    time.sleep(0.6)
    b = fold()
    passes = b["passes"]
    before = b["pageBefore"]
    after = passes[-1]["page"] if passes else 0
    t.ok(f"{label} show: out", not b["folded"], b)
    t.ok(f"{label} show: the page is narrower", after < before, (before, after))
    count, first, biggest = moved(passes, before, after)
    t.ok(f"{label} show: the page narrows in several steps during the slide ({first} ms, {count} widths)", count >= 4, (count, first))
    t.ok(f"{label} show: it starts as the column goes", first <= 120, first)
    t.ok(f"{label} show: no single jump is half the change", biggest <= 0.5, biggest)
    time.sleep(0.6)


def twice(label):
    a = sv.cmd({"do": "foldtime", "twice": True})
    t.ok(f"{label} ⌘S twice at once: the column stays, the page at its size",
         not a["folded"] and a["passes"][-1]["page"] == a["pageBefore"],
         [(p["at"], p["page"], p["folded"]) for p in a["passes"]][-3:])
    time.sleep(0.4)


try:
    sv.setup(sidebar=True); sv.launch()
    sv.page("flash")
    check("card")
    twice("card")
    sv.quit()
    sv.setup(**{"sidebar": True, "layout.cards": False}); sv.launch()
    sv.page("flash")
    check("edge to edge")
    twice("edge to edge")
finally:
    t.done(); sv.finish()
sys.exit(1 if t.failed else 0)
