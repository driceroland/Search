#!/usr/bin/env python3
"""A tab's right-click menu in the Spaces overview (SpacesSpread.swift's
SpreadTabMenu), in a hidden probe.

Build first (`./build.sh debug`), then `python3 Tests/spread_menu.py`.
It uses the split suite's harness in a world of its own: started hidden,
no menu put on screen, everything removed afterwards. The bench's
`columnmenu` asks the window what a right-click at a point would bring up,
so the panels are swept for their rows' menus. Each must be the column's
tab menu less Split View, another window and the closing items, and what
its items do is checked on the space on screen and on one off screen.
"""
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("spread-menu")
t = sv.T()
# The column's items the overview leaves out (#: the screenshot struck them).
STRUCK = {"Open in Split View", "Add to Split View", "Move to New Window", "Move to Window",
          "Close Tab", "Close Other Tabs", "Close Tabs Above", "Close Tabs Below", "Put Away"}


def menu(x, y, **f): return sv.cmd({"do": "columnmenu", "x": x, "y": y, "climb": True, **f})


def spread_toggle():
    sv.cmd({"do": "film", "action": "spread", "whole": True, "path": f"{sv.SUPPORT}/frames-spread",
            "frames": 12, "every": 0.06})
    time.sleep(0.6)


def is_spread_row(m):
    return "Copy as Markdown Link" in m["items"] and not any(i.startswith("Close") for i in m["items"])


def rows():
    """Every point of the overview whose right-click is a tab row's, swept,
    then gathered by the space its menu's Always Open names (its panel)
    and by y (its row): [[(x, y), …] for each panel, left to right]."""
    found = {}
    for x in range(110, 1290, 30):
        for y in range(40, 330, 6):
            m = menu(x, y)
            if not is_spread_row(m): continue
            name = next((i.rsplit(" in ", 1)[1] for i in m["items"] if i.startswith(("Always Open", "Stop Opening"))), "?")
            found.setdefault(name, []).append((x, y))
    out = []
    for name, points in sorted(found.items(), key=lambda kv: min(x for x, _ in kv[1])):
        xs = sorted({x for x, _ in points}); mid = xs[len(xs) // 2]
        # Rows 28 points tall, 2 apart, the first centred at 60: each one's
        # centre, while it has a row's menu.
        top = min(y for _, y in points)
        first = 60 if top < 60 else top + 14
        out.append([(mid, y) for y in range(first, 330, 30) if is_spread_row(menu(mid, y))])
    return out


def panel(m, name): return next(p for p in m["spread"] if p["name"] == name)


try:
    sv.setup(sidebar=True, spaces=True, **{"spaces.spread": True, "spaces.links": True,
                                           "links.little": True, "bookmarks.fromMenu": True, "pins.list": True})
    sv.launch()
    sv.cmd({"do": "resize", "width": 1300, "height": 820, "steps": 1})
    time.sleep(1.5)
    for name in ["home-one", "home-two"]:
        sv.sp("open", url=f"{sv.BASE}/{name}", foreground=False, atEnd=True)
    sv.cmd({"do": "space", "action": "new", "name": "Away"})
    time.sleep(0.8)
    for name in ["away-one", "away-two", "away-three"]:
        sv.sp("open", url=f"{sv.BASE}/{name}", foreground=False, atEnd=True)
    time.sleep(0.4)
    sv.cmd({"do": "space", "action": "go", "index": 1})
    time.sleep(1.2)
    here_name = sv.cmd({"do": "columnmenu", "x": 5, "y": 5})["spaceName"]

    # The column's own menu for a tab row, to compare with.
    column = []
    for y in range(40, 400, 4):
        m = menu(60, y)
        if "Close Tab" in m["items"] and "Copy as Markdown Link" in m["items"]:
            column = m["items"]; break
    t.ok("the column's tab row has its menu", column, column)

    spread_toggle()
    found = rows()
    t.ok("two panels with rows that have a menu", len(found) == 2, found)
    here_rows, away_rows = found[0], found[1]
    first = menu(*here_rows[0])
    t.ok("the overview is out", first["spreadOut"], first)
    items = first["items"]
    print("     overview menu:", items)
    t.ok("none of the struck items", not STRUCK & set(items), STRUCK & set(items))
    t.ok("no Reopen Closed Tab", not any(i.startswith("Reopen") for i in items), items)
    left_out = [i for i in column if i not in items]
    t.ok("the column's menu less only the struck items", set(left_out) <= STRUCK | {i for i in column if i.startswith("Reopen")},
         left_out)
    want = ["Move to Group", "Pin", "Pin as Row", "Move to Space", "Open in Small Window", "Rename", "Duplicate",
            "Edit Bookmark…", "Bookmark This Tab", "Site Information…", "Copy Address", "Copy as Markdown Link",
            "Copy Clean Link", "Share…", "Open in Side Panel", "Mute Tab", "Put to Sleep"]
    missing = [w for w in want if w not in items and not (w in ("Edit Bookmark…", "Bookmark This Tab")
                                                           and ("Edit Bookmark…" in items or "Bookmark This Tab" in items))]
    t.ok("every item the screenshot keeps", not missing, missing)
    t.ok("in the column's order", [i for i in column if i in items] == [i for i in items if i in column], (column, items))
    t.ok("Always Open names the space on screen on its panel",
         any(i.startswith("Always Open") and i.endswith(f"in {here_name}") for i in items), items)
    away = menu(*away_rows[0])
    t.ok("…and Away on Away's panel", any(i.startswith("Always Open") and i.endswith("in Away") for i in away["items"]),
         away["items"])
    t.ok("Move to Space on Away's panel offers the space on screen, not Away",
         here_name in away["submenus"].get("Move to Space", []) and "Away" not in away["submenus"]["Move to Space"],
         away["submenus"])

    # Rename, off screen: the name kept, the overview still out, still here.
    m = menu(*away_rows[0], pick="Rename", name="Renamed away")
    names = [x["name"] for x in panel(m, "Away")["tabs"]]
    t.ok("Rename on a panel off screen names its tab", "Renamed away" in names, names)
    t.ok("…with the overview still out, in the same space", m["spreadOut"] and m["spaceName"] == here_name, m)
    saved = [e.get("name") for e in sv.session(next(s["id"] for s in __import__("json").load(
        open(f"{sv.SUPPORT}/spaces.json")) if s["name"] == "Away"))["tabs"]]
    t.ok("…and written to that space's file", "Renamed away" in saved, saved)
    m = menu(*here_rows[0], pick="Rename", name="Renamed here")
    t.ok("Rename on the panel on screen", "Renamed here" in [x["name"] for x in panel(m, here_name)["tabs"]], m["spread"])

    # Mute, off screen.
    m = menu(*away_rows[1], pick="Mute Tab")
    t.ok("Mute Tab on a panel off screen", panel(m, "Away")["tabs"][1]["muted"], panel(m, "Away")["tabs"])
    t.ok("…and the item then reads Unmute Tab", "Unmute Tab" in menu(*away_rows[1])["items"])
    menu(*away_rows[1], pick="Unmute Tab")

    # Move to Group, off screen: a new group, then out of it again.
    m = menu(*away_rows[2], pick="Move to Group › New Group")
    a = panel(m, "Away")
    grouped = [x for x in a["tabs"] if x["group"]]
    t.ok("Move to Group › New Group off screen: a group holding the tab",
         len(a["groups"]) == 1 and len(grouped) == 1 and grouped[0]["group"] == a["groups"][0]["id"], a)
    t.ok("…the overview still out, same space", m["spreadOut"] and m["spaceName"] == here_name)
    time.sleep(0.5)
    found = rows(); here_rows, away_rows = found[0], found[1]
    # The grouped tab is drawn under its heading: find its row by its menu.
    target = next((p for p in away_rows if "Remove from Group" in menu(*p)["submenus"].get("Move to Group", [])), None)
    t.ok("…and its row's Move to Group offers Remove from Group", target, away_rows)
    if target:
        m = menu(*target, pick="Move to Group › Remove from Group")
        a = panel(m, "Away")
        t.ok("Remove from Group: out, and the empty group gone",
             not any(x["group"] for x in a["tabs"]) and not a["groups"], a)
    time.sleep(0.5)
    found = rows(); here_rows, away_rows = found[0], found[1]

    # Drawn anew at once, not when the overview next comes out: each row,
    # renamed by where it is, is the tab in that place of the space's order.
    for i, p in enumerate(away_rows):
        m = menu(*p, pick="Rename", name=f"row{i}")
    t.ok("the panel off screen is drawn anew after the group goes",
         [x["name"] for x in panel(m, "Away")["tabs"]] == [f"row{i}" for i in range(len(away_rows))],
         [(x["url"][-10:], x["name"]) for x in panel(m, "Away")["tabs"]])
    # Move to Space from the panel off screen onto the one on screen.
    before_away = [x["url"] for x in panel(menu(*away_rows[0]), "Away")["tabs"]]
    m = menu(*away_rows[-1], pick=f"Move to Space › {here_name}")
    time.sleep(0.8)
    m = menu(*here_rows[0])
    moved = before_away[-1]
    t.ok("Move to Space from a panel off screen to the space on screen",
         moved in [x["url"] for x in panel(m, here_name)["tabs"]]
         and moved not in [x["url"] for x in panel(m, "Away")["tabs"]], m["spread"])
    t.ok("…the overview still out", m["spreadOut"])
    time.sleep(0.5)
    found = rows(); here_rows, away_rows = found[0], found[1]

    # Pin on the panel on screen: pinned there, the overview still out.
    m = menu(*here_rows[-1], pick="Pin")
    t.ok("Pin on the panel on screen pins it", any(x["pinned"] for x in panel(m, here_name)["tabs"]), panel(m, here_name))
    t.ok("…the overview still out", m["spreadOut"] and m["spaceName"] == here_name)
    time.sleep(0.5)
    found = rows(); here_rows, away_rows = found[0], found[1]
    pinned_row = next((p for p in here_rows if "Pin" not in menu(*p)["items"]), None)
    t.ok("…and a pinned row's menu has no Pin", pinned_row is not None)

    # Duplicate from the panel off screen: taken there, the overview put away.
    away_urls = [x["url"] for x in panel(menu(*away_rows[0]), "Away")["tabs"]]
    m = menu(*away_rows[0], pick="Duplicate")
    time.sleep(1.0)
    after = sv.cmd({"do": "columnmenu", "x": 5, "y": 5})
    t.ok("Duplicate from a panel off screen goes to its space", after["spaceName"] == "Away", after["spaceName"])
    t.ok("…puts the overview away", not after["spreadOut"])
    t.ok("…and duplicates the tab there", len([u for u in after["urls"] if u]) == len(away_urls) + 1,
         (away_urls, after["urls"]))
finally:
    t.done(); sv.finish()
sys.exit(1 if t.failed else 0)
