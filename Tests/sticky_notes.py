#!/usr/bin/env python3
"""Sticky Notes on a page (StickyNotesUI.swift): the mark's click opens a
sticky across the top of the page and the page moves down under it, as tall
as what is written on it; closed, the page has its room back. A site's note
and a page's stack, the site's first. In a split, each page has its own.
Off in Settings, nothing shows.

Build first (`./build.sh`), then `python3 Tests/sticky_notes.py`. Uses the
split suite's harness: started hidden in a world of its own, no window
shown, everything removed afterwards. The page's own height (innerHeight)
says how much room the stickies took.
"""
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("sticky-notes")
t = sv.T()


def notes(tab, action="state", **f):
    return sv.cmd({"do": "notes", "id": tab, "action": action, **f})


def tall(tab):
    time.sleep(0.6)
    return sv.ev(tab, "innerHeight")


try:
    # Off: the mark's click changes nothing on the page.
    sv.setup(sidebar=True)
    sv.launch()
    a = sv.page("one"); time.sleep(1.0)
    t.ok("off: notes don't show", notes(a)["shows"] is False)
    whole = tall(a)
    notes(a, "toggle")
    t.ok("off: the page keeps its height", tall(a) == whole, (whole, tall(a)))
    sv.finish()

    sv.setup(sidebar=True, **{"notes.on": True})
    sv.launch()
    a = sv.page("one"); time.sleep(1.0)
    st = notes(a)
    t.ok("on: notes show on a web page", st["shows"] is True and st["open"] == [], st)
    whole = tall(a)

    st = notes(a, "toggle")
    t.ok("no note: the click opens a new page sticky", st["open"] == ["page"], st)
    fresh = tall(a)
    t.ok("…and the page moves down under it, about a line and its strip",
         40 <= whole - fresh <= 120, (whole, fresh))

    notes(a, "set", scope="page", text="one\ntwo\nthree\nfour\nfive")
    longer = tall(a)
    t.ok("five lines: the sticky grows, the page moves down further", longer < fresh - 40, (fresh, longer))
    t.ok("…never more than about half the page", whole - longer <= whole * 0.5 + 1, (whole, longer))

    notes(a, "toggle")
    t.ok("the click again: put away, the page has its room back", tall(a) == whole, (whole, tall(a)))
    t.ok("…and the note is kept", notes(a)["page"] == "one\ntwo\nthree\nfour\nfive")

    notes(a, "set", scope="site", text="the whole site")
    st = notes(a, "toggle")
    t.ok("with both: site's first, then page's", st["open"] == ["site", "page"], st)
    both = tall(a)
    t.ok("…two stickies take more room than one", both < longer, (longer, both))
    notes(a, "close", scope="site")
    t.ok("one ×: only that sticky goes", notes(a)["open"] == ["page"])
    notes(a, "close", scope="page")
    t.ok("both closed: the page whole again", tall(a) == whole, (whole, tall(a)))

    # A picture pasted in (as a drop is read): kept with the note, and the
    # sticky as tall as the picture with it.
    st = notes(a, "toggle")
    t.ok("open again for a picture", st["open"] == ["site", "page"], st)
    notes(a, "close", scope="site")
    words = tall(a)
    notes(a, "paste", picture=[1200, 600]); time.sleep(0.8)
    st = notes(a)
    t.ok("a pasted picture is kept with the note", st["pagePictures"] == 1, st)
    t.ok("…the words still there, the picture on a line of its own", st["page"] == "one\ntwo\nthree\nfour\nfive\n\n", st)
    t.ok("…and the sticky grows by about the picture", tall(a) < words - 80, (words, tall(a)))
    notes(a, "paste", text=" and more words"); time.sleep(0.8)
    t.ok("words pasted after it", notes(a)["page"].endswith("and more words"), notes(a))
    notes(a, "close", scope="page")

    # Another page of the same site: its site note, not the other's page note.
    b = sv.page("two"); time.sleep(1.0)
    st = notes(b)
    t.ok("another page: the site's note, no page note", st["site"] == "the whole site" and st["page"] is None, st)
    sv.finish()

    # A split: each page its own stickies.
    sv.setup(sidebar=True, splitView=True, **{"notes.on": True})
    sv.launch()
    a = sv.page("left"); b = sv.page("right")
    sv.sp("pair", id=b, **{"with": a}, side="right"); time.sleep(1.0)
    left, right = tall(a), tall(b)
    notes(a, "toggle")
    t.ok("split: the left page's sticky moves the left page down", tall(a) < left - 40, (left, tall(a)))
    t.ok("…and leaves the right page alone", tall(b) == right, (right, tall(b)))
    notes(b, "toggle")
    t.ok("the right page's own, too", tall(b) < right - 40, (right, tall(b)))
    notes(a, "toggle"); notes(b, "toggle")
    t.ok("both put away: both whole", tall(a) == left and tall(b) == right, (tall(a), tall(b)))
finally:
    sv.finish()
    t.done()
    sys.exit(1 if t.failed else 0)
