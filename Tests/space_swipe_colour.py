#!/usr/bin/env python3
"""The space's colour going with a swipe between spaces (WashMix.swift).

Build first (`./build.sh`), then `python3 Tests/space_swipe_colour.py` from a
worktree. A hidden probe in a world of its own: three spaces, Violet, Green
and Red, strokes fed as the trackpad sends them (Bench "spacestroke"), and
at every 1/120 s the rows' place and the colour drawn.

Checked:
- at rest nothing is mixed, and the wash is the space's own;
- a stroke toward the next space mixes the two by how far the rows have
  gone, and lands on the next space's colour with nothing left mixed;
- the same back toward the space before;
- rows pulled on past the first space keep its colour whole: the wash went
  back to the space being left for as long as the fingers held them there;
- one space a stroke: pulled on past the next space the rows give only a
  little, the space after never comes into sight or into the colour, and
  letting go lands on the next.
"""
import json
import os
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("space-swipe-colour")
IDS = [sv.FIRST_SPACE.upper()] + [f"5E4C0000-0000-4000-8000-0000000000E{i}" for i in range(1, 3)]
COLOURS = [5, 2, 4]  # Violet, Green, Red (Spaces.colours)


def world():
    os.makedirs(sv.SUPPORT, exist_ok=True)
    json.dump([{"id": x, "name": f"S{k}", "colour": c, "sharesSignIns": True} for k, (x, c) in enumerate(zip(IDS, COLOURS))],
              open(f"{sv.SUPPORT}/spaces.json", "w"))
    for k in range(len(IDS)):
        f = "session.json" if k == 0 else f"session-{IDS[k]}.json"
        json.dump({"tabs": [{"url": f"{sv.BASE}/s{k}-{i}", "title": f"s{k} {i}"} for i in range(3)], "active": 0},
                  open(f"{sv.SUPPORT}/{f}", "w"))


def stroke(**f):
    """Each sample: time, the rows' place, the space, the one coming, the
    wash's space, the mix's two spaces and how far (-1: no mix)."""
    r = sv.cmd({"do": "spacestroke", **f})
    time.sleep(1)
    return r, r["samples"], r["width"]


def shown(s):
    """Which space's colour is drawn, as far as it goes: the mix's nearer
    end while one is under way, or the wash."""
    if s[7] < 0:
        return s[4]
    return s[6] if s[7] >= 0.5 else s[5]


def main():
    t = sv.T()
    try:
        sv.setup(sidebar=True, spaces=True)
        world()
        sv.launch()
        time.sleep(1.5)

        print("— toward the next space")
        r, ss, width = stroke(dx=-15, steps=10, ms=150, glide=0)
        t.ok("at rest first: the space's own colour, nothing mixed", ss[0][4] == 0 and ss[0][7] == -1, ss[0])
        moving = [s for s in ss if 0 < -s[1] < width and s[7] >= 0]
        t.ok("while the rows go, Violet toward Green", moving and all(s[5] == 0 and s[6] == 1 for s in moving), moving[:3])
        t.ok("by as far as they have gone", all(abs(s[7] - (-s[1] / width)) < 0.02 for s in moving),
             [(round(s[1]), round(s[7], 3)) for s in moving][:6])
        t.ok("never back to the space left once on the way", all(shown(s) in (0, 1) for s in ss), [shown(s) for s in ss][:20])
        t.ok("landed on Green, nothing left mixed", r["space"] == 1 and ss[-1][4] == 1 and ss[-1][7] == -1, ss[-1])

        print("— back toward the space before")
        r, ss, width = stroke(dx=15, steps=10, ms=150, glide=0)
        moving = [s for s in ss if 0 < s[1] < width and s[7] >= 0]
        t.ok("Green going back to Violet, by as far as the rows have gone",
             moving and all(s[5] == 0 and s[6] == 1 and abs(s[7] - (1 - s[1] / width)) < 0.02 for s in moving),
             [(round(s[1]), s[5], s[6], round(s[7], 3)) for s in moving][:6])
        t.ok("landed on Violet, nothing left mixed", r["space"] == 0 and ss[-1][4] == 0 and ss[-1][7] == -1, ss[-1])

        print("— pulled on past the first space")
        stroke(dx=-15, steps=10, ms=150, glide=0)  # to Green again
        r, ss, width = stroke(dx=60, steps=40, ms=800, glide=0)  # 40 moves, some 320 points: past Violet's place
        past = [s for s in ss if s[1] > width + 1]
        t.ok("the rows went on past Violet's place", bool(past), max((s[1] for s in ss), default=0))
        t.ok("and the colour stayed Violet, whole, not Green", past and all(shown(s) == 0 and s[7] <= 0.001 for s in past),
             [(round(s[1]), s[4], s[5], s[6], round(s[7], 3)) for s in past][:6])
        t.ok("landed on Violet", r["space"] == 0 and ss[-1][4] == 0 and ss[-1][7] == -1, ss[-1])

        print("— one space a stroke")
        r, ss, width = stroke(dx=-60, steps=40, ms=800, glide=0)  # some 320 points, more than a page
        furthest = max(-s[1] for s in ss)
        give = min(12, width * 0.1)
        t.ok("the rows reach the next space", furthest >= width, furthest)
        t.ok("and go no further than a little past it: the space after never comes in", furthest <= width + give + 0.5,
             (furthest, width, give))
        t.ok("nothing of Red, the space after, in the colour",
             all(not (s[6] == 2 and s[7] > 0) and s[4] != 2 for s in ss),
             [(round(s[1]), s[4], s[5], s[6], round(s[7], 3)) for s in ss if s[6] == 2 or s[4] == 2][:6])
        t.ok("let go: the space beside, Green, as the rows showed", r["space"] == 1 and ss[-1][4] == 1 and ss[-1][7] == -1,
             (r["space"], ss[-1]))
    finally:
        sv.finish()
    t.done()
    sys.exit(1 if t.failed else 0)


if __name__ == "__main__":
    main()
