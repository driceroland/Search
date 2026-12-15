#!/usr/bin/env python3
"""The row of tabs across the top never moves up or down under two fingers,
in a hidden probe.

Build first (`./build.sh`), then `python3 Tests/top_row_vertical.py`. It uses
the split suite's harness: started hidden in a world of its own, no window
shown or brought forward, everything removed afterwards.

A trackpad's stroke up or down over the tabs (bench "topstroke", handed in
as AppKit hands one: to the space swipe's monitor, then to the view under
the fingers), spaces off: the row stays where it is, a few tabs or more
than it shows (the run's sideways scroll view has no give up or down), and
sideways it still scrolls.

With spaces on, up or down over the bar is the swipe between spaces (they
lie one above the other there). Toward a side with no space (before the
first, no wrapping) the row followed the fingers a quarter of the way,
enough to take it out of the bar: it stays put now (SpaceSwipe.blockedGive).
"""
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("top-row-vertical")


def stroke(**f):
    r = sv.cmd({"do": "topstroke", **f})
    time.sleep(0.3)
    return r


def most(r, key):
    return max([s[key] for s in r["scrolls"]] or [0])


def main():
    t = sv.T()
    try:
        sv.setup(sidebar=False, spaces=False)
        sv.launch()
        sv.cmd({"do": "resize", "width": 1100, "height": 760, "steps": 1})
        for i in range(3):
            sv.sp("open", url=f"{sv.BASE}/few{i}")
        time.sleep(0.8)

        for dy in (120, -120):
            r = stroke(dy=dy)
            t.ok(f"a few tabs, two fingers {'down' if dy > 0 else 'up'}: the row stays put",
                 not r["overflowing"] and most(r, "mostY") < 0.5 and r["run"] == r["runAfter"], r)

        for i in range(40):
            sv.sp("open", url=f"{sv.BASE}/many{i}")
        time.sleep(1.0)
        for dy in (120, -120):
            r = stroke(dy=dy)
            t.ok(f"the row full, two fingers {'down' if dy > 0 else 'up'}: no bounce up or down",
                 r["overflowing"] and r["scrolls"] and most(r, "mostY") < 0.5
                 and abs(most(r, "restY")) < 0.5 and r["run"] == r["runAfter"], r)
        r = stroke(dx=300)
        r2 = stroke(dx=-300)
        t.ok("the row full, two fingers sideways: it still scrolls along",
             most(r, "mostX") > 20 or most(r2, "mostX") > 20, (r, r2))

        # Spaces on, only the one: fingers down over the bar (toward before
        # the first space, where there is none) leave the row where it is.
        sv.setup(sidebar=False, spaces=True)
        sv.launch()
        sv.cmd({"do": "resize", "width": 1100, "height": 760, "steps": 1})
        for i in range(3):
            sv.sp("open", url=f"{sv.BASE}/few{i}")
        time.sleep(0.8)
        r = sv.cmd({"do": "spacestroke", "dx": 0, "dy": 12, "glide": 0})
        time.sleep(0.5)
        far = max(abs(s[1]) for s in r["samples"])
        t.ok("spaces on, one space, fingers toward no space: the row doesn't move",
             far < 0.5 and not r["making"], (far, r["events"][:6]))
    finally:
        sv.finish()
    t.done()
    sys.exit(1 if t.failed else 0)


if __name__ == "__main__":
    main()
