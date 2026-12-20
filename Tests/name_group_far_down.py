#!/usr/bin/env python3
"""Tabs far down a long column picked and made a New Group: groups head the
column, so the new one lands far above, out of sight, and its rows are made
only in sight (perf-many-tabs). Its heading, with the name ready to be
typed, is scrolled into the column's room, rather than left unmade with no
field to type into.

Build first (`./build.sh`), then `python3 Tests/name_group_far_down.py [N]`.
The world is perf_many_tabs.py's (N tabs over three spaces, a third in
groups of 6), started hidden in a world of its own; nothing is shown or
brought forward. Read through the bench's `columnscroll`: its "naming"
(where the heading being named is drawn, test runs only) against its
"room" (the scroll's, both from the window's top).
"""
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import perf_many_tabs as pm  # noqa: E402

sv = pm.sv
sv.use("name-group-far-down")
t = sv.T()


def col():
    return sv.cmd({"do": "columnscroll"})


def in_room(c, key):
    if not c.get("scrolls") or key not in c or "room" not in c:
        return False
    top, bottom = c["room"]
    a, b = c[key]
    return a >= top - 1 and b <= bottom + 1


def settle(want, within=4):
    until = time.time() + within
    while True:
        c = col()
        if want(c) or time.time() > until:
            return c
        time.sleep(0.2)


def main():
    n = int(sys.argv[1]) if len(sys.argv) > 1 else 400
    try:
        sv.setup(sidebar=True, spaces=True, **{"tabs.groups": True})
        pm.world(n)
        pm.launch()
        sv.cmd({"do": "resize", "width": 1280, "height": 820, "steps": 1})
        time.sleep(3)
        tabs = sv.sp("state")["tabs"]
        first = pm.counts(n)[0]
        mine = {int(x["url"].rsplit("/", 1)[-1]): x for x in tabs if "/p/s0/" in x["url"]}
        loose = [mine[i] for i in sorted(mine) if i >= first // 3]
        t.ok("the world has loose tabs far down", len(loose) > 20, len(loose))

        # At the foot of the column, the last loose tabs picked.
        sv.sp("select", id=loose[-1]["id"])
        c = settle(lambda c: in_room(c, "live"))
        t.ok("the last loose tab is in sight", in_room(c, "live"), {k: c.get(k) for k in ("live", "room", "offset")})
        foot = c.get("offset", 0)
        picked = [x["id"] for x in loose[-3:]]
        st = sv.sp("pick", ids=picked)
        # Only the ones the column shows are picked: two at least.
        t.ok("picked far down", len(st["selected"]) >= 2 and set(st["selected"]) <= set(picked), st["selected"])

        sv.cmd({"do": "picked", "action": "group", "new": True, "naming": True})
        c = settle(lambda c: in_room(c, "naming"))
        t.ok("New Group: its heading, being named, is drawn in the column's room", in_room(c, "naming"),
             {k: c.get(k) for k in ("naming", "room", "offset", "window")})
        t.ok("…the column scrolled up to it", c.get("offset", foot) < foot, (foot, c.get("offset")))
    finally:
        t.done()
        sv.finish()
    sys.exit(1 if t.failed else 0)


if __name__ == "__main__":
    main()
