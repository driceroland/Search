#!/usr/bin/env python3
"""Split View laid out as Arc lays it out, in a hidden probe: a page let go
under another stacks it there, one beside a stacked page takes a column of
its own, four make a square; the divider between two stacked pages lies
down and moves them up and down; the layout comes back after a relaunch;
a tab let go on a page of a split goes on the whole split's edge; and the
split pinned whole is one square among the pins, keeping its layout.

Build first (`./build.sh`), then `python3 Tests/split_layout.py`. It uses
the split suite's harness: hidden, nothing shown, everything removed
afterwards. The drag onto a page's top or bottom, and onto the pins, is
driven in SplitLayoutTests and PinDragTests (`swift test --filter
'SplitLayoutTests|PinDragTests'`); `split pair … side` and `pin … at` call
what those drops call.
"""
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("split-layout")
t = sv.T()


def state(): return sv.sp("state")
def name_of(st): return {x["id"]: x["url"].rsplit("/", 1)[-1] for x in st["tabs"]}
def the_split(st):
    m = name_of(st)
    s = st["splits"][0] if st.get("splits") else {}
    return [m.get(i, "?") for i in s.get("tabs", [])], s
def stage(): return sv.sp("motion")
def near(a, b, by=2): return abs(a - b) <= by


try:
    sv.setup(sidebar=True, splitView=True, **{"pins.list": False})
    sv.launch()
    a = sv.page("a"); b = sv.page("b"); c = sv.page("c"); d = sv.page("d")

    sv.sp("pair", id=b, **{"with": a}, side="right")
    sv.sp("pair", id=c, **{"with": b}, side="bottom")
    time.sleep(0.8)
    st = state(); names, s = the_split(st)
    t.ok("c under b: one split, read column by column", names == ["a", "b", "c"], names)
    t.ok("…columns, the right one holding two", s.get("axis") == "horizontal" and s.get("lanes") == [1, 2], s)
    t.ok("…the two in it even", s.get("across") == [1, 0.5, 0.5], s.get("across"))
    t.ok("all three on screen", sorted(name_of(st)[i] for i in st["visibleIDs"]) == ["a", "b", "c"], st["visibleIDs"])

    on = stage()
    pages, lines = on["pages"], on["dividers"]
    width, height = on["stage"]
    t.ok("three pages on the stage", len(pages) == 3, pages)
    if len(pages) == 3:
        pa, pb, pc = pages
        t.ok("a: the left, the whole height", near(pa[0], 0) and near(pa[3], height), pa)
        t.ok("b over c on the right, as wide as each other", near(pb[0], pc[0]) and near(pb[2], pc[2]) and pb[1] < pc[1], (pb, pc))
        t.ok("b and c share the height", near(pb[3] + pc[3] + 7, height), (pb, pc, height))
    upright = [l for l in lines if l[3] > l[2]]
    lying = [l for l in lines if l[2] > l[3]]
    t.ok("one divider upright the whole height, one lying between b and c", len(upright) == 1 and len(lying) == 1, lines)

    # The lying divider carried up: b shorter, c taller; the columns as they were.
    if lying:
        index = lines.index(lying[0])
        x = lying[0][0] + lying[0][2] / 2
        on = sv.sp("motion", drag=index, to=[x, height * 0.3])
        time.sleep(1.4)
        st = state(); names, s = the_split(st)
        across = s.get("across", [])
        t.ok("the lying divider moves b and c up and down", len(across) == 3 and across[1] < 0.4 and near(across[1] + across[2], 1, 0.01), across)
        t.ok("…and leaves the columns as they were", s.get("sizes") == [0.5, 0.5], s.get("sizes"))

    # Above a: a square of four.
    sv.sp("pair", id=d, **{"with": a}, side="top")
    time.sleep(0.8)
    st = state(); names, s = the_split(st)
    t.ok("d above a: four in a square", names == ["d", "a", "b", "c"] and s.get("lanes") == [2, 2], (names, s.get("lanes")))
    t.ok("no room for a fifth", st.get("canAddPane") is False, st.get("canAddPane"))
    on = stage()
    t.ok("four pages, three dividers on the stage", len(on["pages"]) == 4 and len(on["dividers"]) == 3, on)

    sv.sp("save"); sv.quit(); sv.launch(); time.sleep(1)
    st = state(); names, s = the_split(st)
    t.ok("relaunch: the square comes back as it was", names == ["d", "a", "b", "c"] and s.get("lanes") == [2, 2], (names, s))

    # Pinned whole: one square, at its first page.
    ids = {v: k for k, v in name_of(st).items()}
    r = sv.cmd({"do": "pin", "id": ids["a"], "at": 0, "listed": False})
    time.sleep(0.8)
    st = state(); names, s = the_split(st)
    m = name_of(st)
    t.ok("let go on the pins: taken", r.get("taken") is True, r)
    t.ok("pinned whole, still the square", sorted(m[i] for i in st["pins"]) == ["a", "b", "c", "d"] and s.get("lanes") == [2, 2], (st["pins"], s))
    t.ok("one square for the split", [m[i] for i in st.get("squares", [])] == ["d"], st.get("squares"))
    t.ok("no row", st.get("pinRows") == [], st.get("pinRows"))

    sv.sp("save"); sv.quit(); sv.launch(); time.sleep(1)
    st = state(); names, s = the_split(st)
    m = name_of(st)
    t.ok("relaunch: still pinned, one square, still the square layout",
         [m[i] for i in st.get("squares", [])] == ["d"] and s.get("lanes") == [2, 2], (st.get("squares"), s))
    pins_file = sv.SUPPORT + "/pins.json"
    shapes = open(pins_file).read().count('"shape"')
    t.ok("pins.json keeps its layout, on its first pin", shapes == 1, shapes)

    # Onto a page of another split: the whole split's edge, not the page's.
    e = sv.page("e"); f = sv.page("f"); g = sv.page("g")
    sv.sp("pair", id=f, **{"with": e}, side="right")
    sv.sp("pair", id=g, **{"with": f}, side="bottom", whole=True)
    time.sleep(0.8)
    st = state(); m = name_of(st)
    s = next((x for x in st.get("splits", []) if m.get(x["tabs"][0]) == "e"), {})
    t.ok("g under f: across the bottom of e and f both",
         [m.get(i) for i in s.get("tabs", [])] == ["e", "f", "g"] and s.get("axis") == "vertical" and s.get("lanes") == [2, 1], s)
finally:
    t.done()
    sv.finish()
sys.exit(1 if t.failed else 0)
