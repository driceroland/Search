#!/usr/bin/env python3
"""The icons opened over the page by the pointer (idea 1604), in a hidden
probe.

Build first (`./build.sh`), then `python3 Tests/icons_open.py`. It uses the
split suite's harness: started hidden in a world of its own, no window made,
shown or brought forward, everything removed afterwards.

Checked through the bench (`icons` with "opened", which holds the titles out
as the pointer on the icons does): with ⌘S having made the column icons only,
the titles come in the room beside the tiles and nothing down the column
moves — every tile keeps its place and its size, and a pinned square's name
is beside its square, which keeps its cell. The hover that opens them, and
the grace before they go, are the fold's own and are checked in
`swift test --filter FoldIconsEdgeTests`; this is the drawn result, in the
built app.
"""
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("icons-open")

t = sv.T()


def icons(**f):
    return sv.cmd({"do": "icons", **f})


def frames(rows):
    return {x["id"]: x["frame"] for x in rows}


def close_enough(a, b, within=0.6):
    return abs(a - b) <= within


try:
    sv.setup(sidebar=True, **{"sidebar.foldIcons": True})
    sv.launch()
    pages = [sv.page(n) for n in ("a", "b", "c")]
    pinned = sv.page("pinned")
    sv.cmd({"do": "pin", "id": pinned})
    time.sleep(0.5)

    # ⌘S makes the column icons only, as fold_to_icons.py checks in full.
    sv.cmd({"do": "foldtime"})
    time.sleep(0.6)
    r = icons()
    t.ok("start: the column icons only", r["on"] is True and r["columnWidth"] == 52, r["columnWidth"])
    t.ok("start: no titles drawn", r["opened"] is False and not r["titles"], r["titles"])
    shut = frames(r["tiles"])
    t.ok("start: a tile for every tab", all(x in shut for x in pages), (pages, sorted(shut)))

    # Opened over the page: the titles come, the tiles stay exactly as they
    # were, and so does the square's name beside its square.
    r = icons(opened=True)
    t.ok("opened: the titles are out", r["opened"] is True, r["opened"])
    t.ok("opened: the column has its full width", r["on"] is False and r["columnWidth"] == r["sideWidth"] and r["columnWidth"] >= 176, r)
    wide = frames(r["tiles"])
    t.ok("opened: the same tiles", set(wide) == set(shut), sorted(wide))
    moved = [x for x in shut if wide.get(x) != shut[x]]
    t.ok("opened: every tile in the same place, the same size", not moved,
         [(x, shut[x], wide.get(x)) for x in moved])

    titles = frames(r["titles"])
    t.ok("opened: a title beside every tab", all(x in titles for x in pages), (pages, sorted(titles)))
    off = []
    for x in pages:
        tile, title = shut.get(x), titles.get(x)
        if tile is None or title is None:
            continue
        # The column's left margin, the tile, its air, then the name: to the
        # right of the tile, and level with its middle.
        if not (close_enough(title[0], tile[0] + tile[2] + 8) and close_enough(title[1] + title[3] / 2, tile[1] + tile[3] / 2, 1.5)):
            off.append((x, tile, title))
    t.ok("opened: each title right of its tile, level with its middle", not off, off)
    t.ok("opened: the titles are the room beside the icons, not the page",
         all(title[0] + title[2] <= r["columnWidth"] - 10 + 0.6 for title in titles.values()), titles)

    pins = frames(r["pinTitles"])
    t.ok("opened: the pinned square's name beside its square", pinned in pins, (pinned, sorted(pins)))
    if pinned in pins:
        # The square's cell: 10 in, 32 across, and the name 8 after it.
        t.ok("opened: the square keeps the icons' cell", close_enough(pins[pinned][0], 50), pins[pinned])

    # Closed: the tiles are where they were, and the titles are gone.
    r = icons(opened=False)
    time.sleep(0.4)
    r = icons()
    t.ok("closed: the icons are back", r["on"] is True and r["columnWidth"] == 52 and r["opened"] is False, r)
    back = frames(r["tiles"])
    moved = [x for x in shut if back.get(x) != shut[x]]
    t.ok("closed: every tile in the same place again", not moved,
         [(x, shut[x], back.get(x)) for x in moved])
    t.ok("closed: no titles left", not r["titles"] and not r["pinTitles"], (r["titles"], r["pinTitles"]))

    # One pill per tab (Settings › Appearance › Advanced › The column ›
    # ⌘S makes the column icons only › Opened icons as one pill per tab),
    # off unless turned on: turned on, the opened icons are one pill a
    # tab, tile and title together with the tab's controls at its end —
    # and still every tile, title and pinned square stands where it stood
    # with the switch off, the pill drawn over them.
    r = sv.cmd({"do": "settings", "set": "sidebar.icons.pills", "value": True})
    t.ok("pills: the switch is there to turn on", r["values"].get("sidebar.icons.pills") is True, r.get("values"))
    r = icons(opened=True)
    t.ok("pills: the tiles are where they were", frames(r["tiles"]) == shut, frames(r["tiles"]))
    t.ok("pills: each title still right of its tile, level with its middle",
         frames(r["titles"]) == titles, frames(r["titles"]))
    t.ok("pills: the pinned square's name beside its square", frames(r["pinTitles"]) == pins, frames(r["pinTitles"]))
    sv.cmd({"do": "settings", "set": "sidebar.icons.pills", "value": False})
    time.sleep(0.4)
    r = icons(opened=True)
    t.ok("pills off again: the titles beside the tiles as before", frames(r["titles"]) == titles, frames(r["titles"]))
finally:
    sv.finish()
t.done()
sys.exit(1 if t.failed else 0)
