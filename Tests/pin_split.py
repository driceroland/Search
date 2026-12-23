#!/usr/bin/env python3
"""A split pinned as a split, from the right-click menu of one of its rows,
in a hidden probe: both pages become pins, in their order, and stay one
split; ⌘W puts it down whole and it is still one split after a relaunch.
Remove from Split View on the middle page of a pinned split of three (what
the tab's menu and the capsule over a page call) puts that pin after the
other two, which stay one split, after a relaunch too.
With Spaces on (#2663), the pinned split's menu offers Keep in Every Space:
picked, another space shows its pages as one split, sizes and all, still
so after a relaunch; Only in This Space takes it back whole.

Build first (`./build.sh` or `./build.sh debug`), then
`python3 Tests/pin_split.py`. It uses the split suite's harness in a world
of its own: the bench's `columnmenu` reads the menu a right-click at a point
would bring up and picks from it, so no menu is put on screen. The drop on
the pins is in Tests/pin_drag.py. How the split looks in each space is
checked by hand.
"""
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("pin-split")
t = sv.T()


def state(): return sv.sp("state")
def name_of(st): return {x["id"]: x["url"].rsplit("/", 1)[-1] for x in st["tabs"]}
def pins(st): m = name_of(st); return [m[i] for i in st["pins"]]
def rows(st): m = name_of(st); return [m[i] for i in st["listed"]]
def pairs(st): m = name_of(st); return [[m.get(i, "?") for i in p["tabs"]] for p in st["splits"]]
def menu(x, y, **f): return sv.cmd({"do": "columnmenu", "x": x, "y": y, **f})
def shared(st): m = name_of(st); return [m[i] for i in st["everywhere"]]
def sizes(st): return [p["sizes"] for p in st["splits"]]
def here(): return sv.cmd({"do": "space"})["current"]


def until(check, within=5):
    end = time.time() + within
    while time.time() < end:
        if check():
            return True
        time.sleep(0.1)
    return False


def go(n):
    name = sv.cmd({"do": "space", "action": "go", "index": n})["every"][n - 1]
    until(lambda: here() == name)


def row_offering(title):
    for y in range(30, 600, 3):
        if title in menu(60, y)["items"]:
            return y
    return None


try:
    sv.setup(sidebar=True, splitView=True, **{"pins.list": True}); sv.launch()
    a = sv.page("a"); b = sv.page("b"); c = sv.page("c")
    sv.sp("pair", id=b, **{"with": a}, side="right")
    sv.sp("select", id=c); time.sleep(0.8)

    y = row_offering("Pin Split View")
    t.ok("a page in Split View offers Pin Split View", y is not None)
    if y is not None:
        menu(60, y, pick="Pin Split View"); time.sleep(0.8)
    st = state()
    t.ok("both pages pinned, in their order, as one square", pins(st) == ["a", "b"] and rows(st) == [], (pins(st), rows(st)))
    pinned = row_offering("Unpin")
    items = menu(60, pinned)["items"] if pinned is not None else []
    t.ok("the pinned split offers no Show as Square", pinned is not None and "Show as Square" not in items, items)
    t.ok("and still one split", pairs(st) == [["a", "b"]], pairs(st))

    sv.sp("select", id=a); time.sleep(0.5)
    sv.cmd({"do": "press", "code": 13, "chars": "w", "mods": ["cmd"], "letgo": True}); time.sleep(0.8)
    st = state()
    t.ok("⌘W puts it down whole, still a split", pins(st) == ["a", "b"] and pairs(st) == [["a", "b"]], (pins(st), pairs(st)))

    sv.quit(); sv.launch(); time.sleep(0.5)
    st = state()
    t.ok("after a relaunch: the same pins, one split", pins(st) == ["a", "b"] and pairs(st) == [["a", "b"]], (pins(st), pairs(st)))

    # Unpin acts on the pair as one group: both pages come out and stay as
    # a Split View among the tabs.
    tabs = {x["url"].rsplit("/", 1)[-1]: x["id"] for x in st["tabs"]}
    sv.cmd({"do": "pin", "id": tabs["a"], "off": True})
    st = state()
    t.ok("Unpin the pair: both come out, no pins left",
         pins(st) == [] and pairs(st) == [["a", "b"]], (pins(st), pairs(st)))

    # Two separate pins: Open 2 Tabs in Split View merges into a pinned pair.
    # The pair from Unpin is still a split among the tabs: take it apart
    # first, so Pin on each pins just that page, not the whole split.
    sv.sp("detach", id=tabs["a"])
    sv.cmd({"do": "pin", "id": tabs["a"]})
    sv.cmd({"do": "pin", "id": tabs["b"]})
    st = state()
    t.ok("start: two separate pins, no pair", pins(st) == ["a", "b"] and pairs(st) == [], (pins(st), pairs(st)))
    sv.sp("pick", ids=[tabs["a"], tabs["b"]])
    sv.sp("pairPicked")
    time.sleep(0.5)
    st = state()
    t.ok("merged into a pinned pair, in their order, one square",
         pins(st) == ["a", "b"] and rows(st) == [] and pairs(st) == [["a", "b"]],
         (pins(st), rows(st), pairs(st)))

    # The middle page of a pinned split of three out: after the other two
    # among the pins, so they stand side by side as pins.json has them.
    # Left between them, the three came back after a relaunch as pins apart.
    sv.quit()
    sv.setup(sidebar=True, splitView=True, **{"pins.list": True}); sv.launch()
    g = sv.page("g"); h = sv.page("h"); i = sv.page("i")
    sv.sp("pair", id=h, **{"with": g}, side="right")
    sv.sp("pair", id=i, **{"with": h}, side="right"); until(lambda: pairs(state()) == [["g", "h", "i"]])
    sv.cmd({"do": "pin", "id": g}); until(lambda: pins(state()) == ["g", "h", "i"])
    st = state()
    t.ok("three pinned as one split", pins(st) == ["g", "h", "i"] and pairs(st) == [["g", "h", "i"]], (pins(st), pairs(st)))
    sv.sp("leave", id=h); until(lambda: pins(state()) == ["g", "i", "h"])
    st = state()
    t.ok("Remove from Split View on the middle pin: still a pin, after the other two",
         pins(st) == ["g", "i", "h"], pins(st))
    t.ok("…the other two one split", pairs(st) == [["g", "i"]], pairs(st))
    sv.sp("save"); sv.quit(); sv.launch(); until(lambda: pairs(state()) == [["g", "i"]])
    st = state()
    t.ok("after a relaunch: the same pins, the other two still one split",
         pins(st) == ["g", "i", "h"] and pairs(st) == [["g", "i"]], (pins(st), pairs(st)))

    # Kept in every space (#2663): the whole split, with its sizes, from
    # the pinned split's own menu.
    sv.quit()
    sv.setup(sidebar=True, splitView=True, spaces=True, **{"pins.list": True}); sv.launch()
    d = sv.page("d"); e = sv.page("e"); f = sv.page("f")
    sv.sp("pair", id=e, **{"with": d}, side="right")
    sv.cmd({"do": "pin", "id": d}); until(lambda: pins(state()) == ["d", "e"])
    split = state()["splits"][0]["id"]
    sv.sp("sizes", split=split, sizes=[0.75, 0.25]); until(lambda: sizes(state()) == [[0.75, 0.25]])
    sv.cmd({"do": "space", "action": "new", "name": "Two"}); until(lambda: here() == "Two")
    go(1); sv.sp("select", id=f); until(lambda: state()["activeID"] == f)
    y = row_offering("Keep in Every Space")
    t.ok("spaces: the pinned split offers Keep in Every Space", y is not None)
    if y is not None:
        menu(60, y, pick="Keep in Every Space"); until(lambda: shared(state()) == ["d", "e"])
    st = state()
    t.ok("spaces: both pages kept in every space, still one split here",
         shared(st) == ["d", "e"] and pairs(st) == [["d", "e"]], (shared(st), pairs(st)))
    go(2); st = state()
    t.ok("spaces: the other space shows its pages as one split",
         pins(st) == ["d", "e"] and pairs(st) == [["d", "e"]], (pins(st), pairs(st)))
    t.ok("spaces: with its sizes", sizes(st) == [[0.75, 0.25]], sizes(st))

    sv.sp("save"); sv.quit(); sv.launch(); time.sleep(0.5)
    go(2); st = state()
    t.ok("spaces: after a relaunch, still one split there",
         shared(st) == ["d", "e"] and pairs(st) == [["d", "e"]] and sizes(st) == [[0.75, 0.25]],
         (shared(st), pairs(st), sizes(st)))
    go(1); st = state()
    t.ok("spaces: and here", shared(st) == ["d", "e"] and pairs(st) == [["d", "e"]], (shared(st), pairs(st)))

    y = row_offering("Only in This Space")
    t.ok("spaces: kept in every space, it offers Only in This Space", y is not None)
    if y is not None:
        menu(60, y, pick="Only in This Space"); until(lambda: shared(state()) == [])
    st = state()
    t.ok("spaces: only here, the whole split, still one split",
         pins(st) == ["d", "e"] and shared(st) == [] and pairs(st) == [["d", "e"]], (pins(st), shared(st), pairs(st)))
    go(2); st = state()
    t.ok("spaces: gone from the other space", pins(st) == [] and pairs(st) == [], (pins(st), pairs(st)))
finally:
    t.done()
    sv.finish()
sys.exit(1 if t.failed else 0)
