#!/usr/bin/env python3
"""The colour going with a swipe to and from a space with none, across
profiles in one window (WashMix.swift, OneWindow.swift).

Build first (`./build.sh`), then `python3 Tests/space_swipe_plain.py` from a
worktree. A hidden probe in a world of its own: Personal's space Red,
Raycast's (another profile, in the same window) with no colour, strokes fed
as the trackpad sends them (Bench "spacestroke"), and at every 1/120 s the
colour each window draws.

Settings › Themes has the Home background behind the chrome: Raycast's
space, on its blank tab, shows that in place of a ground and a colour;
Personal's shows a page, on the plain ground in its Red.

Checked:
- on the way, Red giving way to no colour by as far as the rows have gone;
- once Raycast's window is in front, the one left draws no colour either:
  it stays on screen a moment longer, more for a window made anew, and it
  went back to its own Red for that moment;
- the Home background behind the chrome comes in with the rows, as the
  colour does, and stays on the window left;
- drawn, not only chosen: the column halfway to Raycast's space is half
  as red as at rest (a space with no colour was read as "no mix" there,
  and the colour stayed whole to the end of the stroke);
- back: no colour giving way to Red, and Personal's window wearing its own
  Red again, nothing of where it last went.
"""
import os
import subprocess
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("space-swipe-plain")
RED, NONE = 4, 0


def c(req, window=None):
    if window: req = {**req, "window": window}
    return sv.cmd(req)


def space(action, window=None, **f):
    return c({"do": "space", "action": action, **f}, window)


def redness(path):
    """How much redder than grey the column is, low in it, under the rows:
    red less the mean of green and blue, from the picture's raw pixels."""
    from PIL import Image
    im = Image.open(path).convert("RGB")
    r, g, b = im.getpixel((100, im.height - 160))
    return r - (g + b) / 2


def stroke(window, dx):
    """Samples: [t, rows' place, ..., this window draws, it's in front, the
    front one draws]."""
    r = c({"do": "spacestroke", "dx": dx, "steps": 30, "ms": 500, "glide": 0}, window)
    time.sleep(1)
    return r["samples"], r["width"]


def main():
    t = sv.T()
    try:
        sv.setup(sidebar=True, spaces=True, **{"profiles.oneWindow": True, "home.theme.behindSidebar": True})
        subprocess.run(["defaults", "write", sv.SUITE, "home.theme", "-string", "solid"])
        sv.launch()
        c({"do": "split", "action": "open", "url": f"{sv.BASE}/personal"}, 1)  # a page: no Home background
        time.sleep(1)
        c({"do": "profile", "action": "new", "name": "Raycast"})  # its space: no colour
        time.sleep(0.8)
        c({"do": "ui", "folded": False})
        space("colour", window=1, colour=RED)
        time.sleep(0.5)

        print("— on to Raycast's space, which has no colour")
        ss, width = stroke(1, -60)
        moving = [s for s in ss if 0 < -s[1] < width and s[7] >= 0]
        t.ok("Red giving way to none by as far as the rows went",
             moving and all(abs(s[7] - (-s[1] / width)) < 0.02 for s in moving),
             [(round(s[1]), round(s[7], 3)) for s in moving][:6])
        swapped = [s for s in ss if s[9] == 0]
        t.ok("Raycast's window came in front", bool(swapped), ss[-1])
        t.ok("and the window left draws no colour, not its own Red, while it is still about",
             swapped and all(s[8] == NONE for s in swapped), sorted({s[8] for s in swapped}))
        t.ok("Raycast's draws none", swapped and all(s[10] == NONE for s in swapped), sorted({s[10] for s in swapped}))
        t.ok("at rest on Personal's page, no Home background", ss[0][11] == 0, ss[0][11])
        t.ok("the Home background coming in by as far as the rows went",
             moving and all(abs(s[11] - (-s[1] / width)) < 0.02 for s in moving),
             [(round(s[1]), round(s[11], 3)) for s in moving][:6])
        t.ok("and staying on the window left, not back to its plain ground", swapped and all(s[11] == 1 for s in swapped),
             sorted({s[11] for s in swapped}))
        t.ok("Raycast's window wears it", swapped and all(s[12] == 1 for s in swapped), sorted({s[12] for s in swapped}))
        ws = c({"do": "windows"})["windows"]
        rc = next(n for n, w in enumerate(ws, 1) if w["profile"] == "Raycast")

        print("— back to Personal's Red")
        ss, width = stroke(rc, 60)
        moving = [s for s in ss if 0 < s[1] < width and s[7] >= 0]
        t.ok("none giving way to Red by as far as the rows went",
             moving and all(abs(s[7] - (1 - s[1] / width)) < 0.02 for s in moving),
             [(round(s[1]), round(s[7], 3)) for s in moving][:6])
        swapped = [s for s in ss if s[9] == 0]
        t.ok("Personal's window came back in front", bool(swapped), ss[-1])
        t.ok("wearing its own Red, nothing of where it last went", swapped and all(s[10] == RED for s in swapped),
             sorted({s[10] for s in swapped}))
        t.ok("and the one left draws Red too while it is still about", swapped and all(s[8] == RED for s in swapped),
             sorted({s[8] for s in swapped}))
        t.ok("the Home background going with the rows", moving and all(abs(s[11] - (1 - s[1] / width)) < 0.02 for s in moving),
             [(round(s[1]), round(s[11], 3)) for s in moving][:6])
        t.ok("none behind Personal's page once back", swapped and all(s[12] == 0 for s in swapped), sorted({s[12] for s in swapped}))

        print("— drawn halfway to the space with no colour")
        out = os.path.join(sv.SUPPORT, "film")
        os.makedirs(out, exist_ok=True)
        c({"do": "film", "path": f"{out}/rest", "frames": 1, "whole": True}, 1)
        time.sleep(0.8)
        space("hold", window=1, dx=-width / 2)
        held = space("list", window=1)["swipeAt"]
        c({"do": "film", "path": f"{out}/half", "frames": 1, "whole": True}, 1)
        time.sleep(0.8)
        space("release", window=1)
        rest, half = redness(f"{out}/rest-00.png"), redness(f"{out}/half-00.png")
        t.ok("the column's red halfway is about half of its red at rest",
             0.3 < held / -width < 0.7 and rest > 4 and 0.25 < half / rest < 0.75, (round(held), rest, half))
    finally:
        sv.finish()
    t.done()
    sys.exit(1 if t.failed else 0)


if __name__ == "__main__":
    main()
