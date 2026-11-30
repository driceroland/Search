#!/usr/bin/env python3
"""⌘S without a flash of empty page, in a hidden probe.

Build first (`./build.sh`), then `python3 Tests/fold_flash.py`. A hidden probe
records the column and WebKit viewport on the same display frames. Opening
and closing the sidebar both change the viewport across the slide.
"""
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("fold-flash")
t = sv.T()


def check(label):
    for slides in (False, True):
        run = sv.cmd({"do": "foldframes", "times": 2, "track": True, "slides": slides})
        style = "slide" if slides else "spring"
        for press in run["presses"]:
            hiding = not press["was"]
            widths = press["pageWidths"]
            track = [f for f in press["track"] if "pageSize" in f and "column" in f]
            together = sum(a["pageSize"][0] != b["pageSize"][0] and a["column"] != b["column"]
                           for a, b in zip(track, track[1:]))
            name = f"{label} {style} {'hide' if hiding else 'show'}"
            t.ok(f"{name}: the page {'widens' if hiding else 'narrows'}",
                 len(widths) > 1 and (widths[-1] > widths[0]) == hiding, widths)
            t.ok(f"{name}: the page resizes as the column moves", together >= 4, together)
            t.ok(f"{name}: the page background stays solid", press["middle"]["clearPages"] == 0)


def twice(label):
    a = sv.cmd({"do": "foldtime", "twice": True})
    t.ok(f"{label} ⌘S twice at once: the column stays, the page at its size",
         not a["folded"] and not a["passes"][-1]["away"] and a["passes"][-1]["page"] == a["pageBefore"],
         [(p["at"], p["page"], p["folded"], p["away"]) for p in a["passes"]][-3:])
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
