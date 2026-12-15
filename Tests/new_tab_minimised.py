#!/usr/bin/env python3
"""⌘T with the window minimised puts the window back (#2444).

Build first (`./build.sh debug`), then `python3 Tests/new_tab_minimised.py`.
It uses the split suite's harness in a world of its own: started hidden, no
window shown or brought forward, everything removed afterwards.

A hidden probe's window can't really be put in the Dock, so the bench's
`seam` tells it it is minimised; ⌘T is pressed through the app's key queue,
as a real press is. With the window in the Dock, the new tab was made in it
and sat there unseen, where ⌘N, ⇧⌘N and ⇧⌘T each bring a window.
"""
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("new-tab-minimised")
t = sv.T()


def seam(**f):
    return sv.cmd({"do": "seam", **f})


def command_t():
    sv.cmd({"do": "press", "code": 17, "chars": "t", "mods": ["cmd"]})
    time.sleep(0.4)


try:
    sv.setup(sidebar=True); sv.launch()
    sv.page("one"); time.sleep(0.8)

    command_t()
    a = seam()
    t.ok("in sight: ⌘T leaves the window as it is", a["minimized"] is False, a)

    seam(minimized=True)
    a = seam()
    t.ok("(the window is in the Dock)", a["minimized"] is True, a)
    command_t()
    a = seam()
    t.ok("minimised: ⌘T brings the window out of the Dock", a["minimized"] is False, a)
    seam(real=True)
finally:
    t.done(); sv.finish()
sys.exit(1 if t.failed else 0)
