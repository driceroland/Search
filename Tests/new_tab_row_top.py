#!/usr/bin/env python3
"""The column's New tab row follows New tab position (#2080), in a hidden probe.

Build first (`./build.sh`), then `python3 Tests/new_tab_row_top.py`. It uses
the split suite's harness: started hidden in a world of its own, no window
shown or brought forward, everything removed afterwards.

With Top, the row sits above the loose tabs, under a tab group, and the tab
a new tab makes comes in right under it. With Bottom, the control, it stays
under the last tab, and a new tab comes in right above it. The row also
goes on top by itself with New tab row on top, while With After current
(and ⌘T opens after current too) a new tab still goes right after the tab
you are on. In the column of icons, the row with Top is higher than with
Bottom by the loose tabs. Hidden (Buttons under the column › New tab
unticked), it is in neither place. Read through the bench's `columnscroll`:
the row as drawn ("newTab") and the tab in front's ("live"), from the
window's top.
"""
import subprocess
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("new-tab-row-top")

t = sv.T()
GAP = 2  # SideBar.gap: from a row's foot to the next one's top


def col(): return sv.cmd({"do": "columnscroll"})


def start(place, hidden=False, row_top=False, after_current=False):
    sv.quit()
    sv.setup(**{"tabs.groups": True, "sidebar": True, "column.newTab.hidden": hidden,
                "column.newTab.top": row_top, "tabs.newAfterCurrent": after_current})
    subprocess.run(["defaults", "write", sv.SUITE, "tabs.newPlace", "-string", place])
    sv.launch()


def front():
    """The tab in front's row and the New tab row, once both are drawn."""
    time.sleep(0.8)
    c = col()
    return c.get("live"), c.get("newTab")


def case(place):
    start(place)
    place_ = place
    grouped = [sv.page(f"g{x}") for x in "ab"]
    loose = [sv.page(f"l{x}") for x in "abc"]
    sv.cmd({"do": "group", "id": grouped[0], "new": True, "name": "G"})
    sv.cmd({"do": "group", "id": grouped[1], "name": "G"})
    order = [x["id"] for x in sv.sp("state")["tabs"]]
    looseOrder = [x for x in order if x in loose]

    sv.sp("select", id=grouped[-1])
    last_grouped, row = front()
    sv.sp("select", id=looseOrder[0])
    first_loose, _ = front()
    sv.sp("select", id=looseOrder[-1])
    last_loose, _ = front()
    t.ok(f"{place}: the row is drawn", row is not None, col())
    if row is None: return

    if place_ == "top":
        t.ok(f"{place}: under the group's last tab", row[0] >= last_grouped[1], (row, last_grouped))
        t.ok(f"{place}: a gap above the first loose tab", abs(first_loose[0] - row[1] - GAP) <= 1, (row, first_loose))
    else:
        t.ok(f"{place}: a gap under the last loose tab", abs(row[0] - last_loose[1] - GAP) <= 1, (row, last_loose))
        t.ok(f"{place}: below the first loose tab", row[0] > first_loose[1], (row, first_loose))

    # A new tab (Browser.newTab, where ⌘T's goes once it is made, the
    # floating field aside) comes in next to the row, on the side it is on.
    # The window's first blank tab is reused for it (Browser.placeBlank).
    made = sv.sp("newTab")["resultID"]
    now = [x["id"] for x in sv.sp("state")["tabs"] if x["id"] not in grouped]
    live, row = front()
    t.ok(f"{place}: the new tab is a blank one, not a page", made not in grouped + loose, made)
    t.ok(f"{place}: first of the loose tabs" if place_ == "top" else f"{place}: last of the loose tabs",
         (now[0] if place_ == "top" else now[-1]) == made, (made, now))
    if live and row:
        if place_ == "top":
            t.ok(f"{place}: the new tab right under the row", abs(live[0] - row[1] - GAP) <= 1, (row, live))
        else:
            t.ok(f"{place}: the new tab right above the row", abs(row[0] - live[1] - GAP) <= 1, (row, live))


def row_on_top_alone():
    """New tab row on top moves only the row: with After current, a new
    tab still lands right after the tab in front, not at the top."""
    start("next", row_top=True, after_current=True)
    loose = [sv.page(f"r{x}") for x in "abc"]
    order = [x["id"] for x in sv.sp("state")["tabs"]]
    looseOrder = [x for x in order if x in loose]
    # The first one is the window's own blank tab (no group, no pin here).
    sv.sp("select", id=order[0])
    first_loose, _ = front()
    sv.sp("select", id=looseOrder[1])
    _, row = front()
    t.ok("row on top alone: the row is drawn", row is not None, col())
    if row is None: return
    t.ok("row on top alone: above the first loose tab", row[0] < first_loose[0], (row, first_loose))
    t.ok("row on top alone: a gap above the first loose tab", abs(first_loose[0] - row[1] - GAP) <= 1, (row, first_loose))

    made = sv.sp("newTab")["resultID"]
    order = [x["id"] for x in sv.sp("state")["tabs"]]
    at, here = order.index(made), order.index(looseOrder[1])
    t.ok("row on top alone: the new tab is right after the tab you're on", at == here + 1, (order, made, looseOrder[1]))
    t.ok("row on top alone: not first of the loose tabs", order.index(made) > order.index(looseOrder[0]), (order, made))


def icons():
    """The column of icons draws no row the bench reads for the tab in
    front, so the row is measured against itself: with Top it is higher than
    with Bottom by just the loose tabs, the window's blank one among them."""
    rows = {}
    for place in ["top", "end"]:
        start(place)
        sv.cmd({"do": "settings", "set": "tabs.layout", "value": "icons"}); time.sleep(0.8)
        grouped = [sv.page(f"g{x}") for x in "ab"]
        for x in "abc": sv.page(f"l{x}")
        sv.cmd({"do": "group", "id": grouped[0], "new": True, "name": "G"})
        sv.cmd({"do": "group", "id": grouped[1], "name": "G"})
        _, rows[place] = front()
        t.ok(f"{place} (icons): the row is drawn", rows[place] is not None, col())
    if rows["top"] and rows["end"]:
        step = (rows["top"][1] - rows["top"][0]) + GAP  # a row of icons is as tall as this one
        t.ok("icons: top is higher than bottom by the four loose rows",
             abs(rows["end"][0] - rows["top"][0] - 4 * step) <= 1, rows)


def hidden(place):
    start(place, hidden=True)
    for x in "ab": sv.page(f"h{x}")
    _, row = front()
    t.ok(f"{place}, hidden: no row", row is None, row)


try:
    case("top")
    case("end")
    row_on_top_alone()
    icons()
    hidden("top")
    hidden("end")
finally:
    sv.quit()
t.done(); sv.finish()
