#!/usr/bin/env python3
"""Minimize Tab on a page's toolbar in Split View, in a hidden probe.

Build first (`./build.sh`), then `python3 Tests/split_minimize.py`. What the
button and the mark in the sidebar call is driven through the bench; the
favicon's flight itself, which a hidden window doesn't play, is checked by
hand. Checked here: the page comes back as it was, never loaded again and
scrolled where it was both ways, and stays minimized through a relaunch.
"""
import subprocess
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("split-minimize")


def split(st): return st["splits"][0]
def tab(st, id): return next(x for x in st["tabs"] if x["id"] == id)
def scroll(id): return sv.ev(id, "Math.round(scrollX) + ',' + Math.round(scrollY) + ',' + window.kept")


def main():
    t = sv.T()
    try:
        sv.setup(splitView=True, sidebar=True, **{"address.shown": True, "address.paneToolbars": True, "tabs.minimizeSplit": True})
        subprocess.run(["defaults", "write", sv.SUITE, "address.place", "page"])
        sv.launch()
        a = sv.page("a"); b = sv.page("long"); c = sv.page("c")
        sv.sp("pair", id=b, **{"with": a}, side="right"); time.sleep(0.6)
        sv.sp("pair", id=c, **{"with": b}, side="right"); time.sleep(0.8)
        sv.sp("sizes", split=split(sv.sp("state"))["id"], sizes=[0.4, 0.35, 0.25]); time.sleep(0.6)
        sv.ev(b, "document.body.firstElementChild.style.width = '5000px'; scrollTo(320, 7000); window.kept = 'yes'; 1")
        time.sleep(0.3)
        before = sv.sp("state")
        t.ok("each page under a toolbar of its own", all(f["y"] >= 40 for f in before["paneFrames"]), before["paneFrames"])
        held = lambda st: all(not sv.cmd({"do": "hit", "x": f["x"] + f["width"] - 21, "y": f["y"] - 40 + y})["movableHovered"]
                              for f in st["paneFrames"] for y in (10, 20, 30))
        t.ok("the window holds still under each minimize button", held(before))
        at = scroll(b)
        t.ok("scrolled both ways", at == "320,7000,yes", at)
        sv.sp("focus", id=b)
        sv.sp("minimize", id=b); time.sleep(0.9)
        st = sv.sp("state"); f = sv.frames(st)
        t.ok("off the stage, still in the split", split(st)["hidden"] == [b] and split(st)["tabs"] == [a, b, c] and b not in f, (split(st), f))
        t.ok("the others take its room", f[a]["width"] > sv.frames(before)[a]["width"] + 50 and f[c]["width"] > sv.frames(before)[c]["width"] + 50, f)
        t.ok("and still does, the buttons moved", held(st))
        t.ok("the keys went to one of them", st["activeID"] == c, st["activeID"])
        t.ok("kept awake", "minimized" in tab(st, b)["awakeReason"], tab(st, b)["awakeReason"])
        sv.sp("minimize", id=a); time.sleep(0.9)
        st = sv.sp("minimize", id=c); time.sleep(0.4); st = sv.sp("state")
        t.ok("a second goes too, the last stays", split(st)["hidden"] == [a, b] and list(sv.frames(st)) == [c], split(st))
        sv.sp("save"); saved = sv.session()["splits"][0]
        t.ok("the file says so", saved.get("hidden") == [0, 1] or len(saved.get("hidden", [])) == 2, saved)
        sv.sp("focus", id=b); time.sleep(0.9); sv.sp("focus", id=a); time.sleep(0.9)
        st = sv.sp("state"); f = sv.frames(st); was = sv.frames(before)
        t.ok("both back", split(st)["hidden"] == [] and set(f) == {a, b, c}, split(st))
        t.ok("each where it was, at its width", all(abs(f[x]["x"] - was[x]["x"]) < 1 and abs(f[x]["width"] - was[x]["width"]) < 1 for x in f), (f, was))
        t.ok("the same page, not loaded again", tab(st, b)["web"] == tab(before, b)["web"], tab(st, b)["web"])
        t.ok("scrolled where it was, across and down", scroll(b) == at, scroll(b))
        sv.sp("minimize", id=b); time.sleep(0.5); sv.sp("save")
        sv.quit(); sv.launch()
        st = sv.sp("state")
        gone = [x for x in split(st)["hidden"] if sv.url(st, x).endswith("/long")]
        t.ok("still minimized after a relaunch", len(split(st)["hidden"]) == 1 and len(gone) == 1, split(st))
    finally:
        sv.finish()
    t.done()
    sys.exit(1 if t.failed else 0)


if __name__ == "__main__":
    main()
