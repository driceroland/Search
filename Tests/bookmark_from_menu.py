#!/usr/bin/env python3
"""Bookmark This Page in the page's right-click menu, with Settings ›
Bookmark from the right-click menu on: the page kept, as ⇧⌘B keeps it, and
Edit Bookmark… once it is. Off, the menu is as it was.

Build first (`./build.sh`), then `python3 Tests/bookmark_from_menu.py`. It
uses the split suite's harness: started hidden in a world of its own, no
window shown, everything removed afterwards. The tab's own menu (TabMenu)
calls the same Browser.bookmark, so it is not driven here.
"""
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("bookmark-from-menu")
t = sv.T()


def menu(tab, pick="none"):
    return sv.cmd({"do": "linkmenu", "id": tab, "x": 60, "y": 60, "pick": pick}).get("menu", [])


try:
    sv.setup(sidebar=True)
    sv.launch()
    a = sv.page("one"); time.sleep(1.5)
    items = menu(a)
    t.ok("off: no Bookmark This Page", "Bookmark This Page" not in items, items)
    sv.finish()

    sv.setup(sidebar=True, **{"bookmarks.fromMenu": True})
    sv.launch()
    a = sv.page("one"); time.sleep(1.0)
    b = sv.page("two"); time.sleep(1.0)
    sv.sp("select", id=a); time.sleep(0.6)
    items = menu(a)
    t.ok("on: Bookmark This Page, after Reload", "Bookmark This Page" in items and "Reload" in items
         and items.index("Bookmark This Page") > items.index("Reload"), items)
    menu(a, "Bookmark This Page"); time.sleep(0.8)
    p = sv.cmd({"do": "probe"})
    t.ok("chosen: the page is kept", p.get("bookmarkCount") == 1, p.get("bookmarkCount"))
    t.ok("…and its card is open to name it", p.get("bookmarksOpen") is True, p.get("bookmarksOpen"))
    items = menu(a)
    t.ok("kept: Edit Bookmark… in its place", "Edit Bookmark…" in items and "Bookmark This Page" not in items, items)
    # Over a link the menu is the link's.
    sv.ev(a, "document.body.innerHTML = '<a href=\"/x\" style=\"display:block;font-size:60px;"
             "line-height:120px;padding:0 20px\">a link</a>'; true"); time.sleep(0.3)
    items = menu(a)
    t.ok("over a link: no Bookmark This Page", "Bookmark This Page" not in items and "Edit Bookmark…" not in items, items)
    # The tab behind, its own page kept, not the one in front.
    menu(b, "Bookmark This Page"); time.sleep(0.8)
    p = sv.cmd({"do": "probe"})
    t.ok("the other tab's page: kept as well", p.get("bookmarkCount") == 2, p.get("bookmarkCount"))
finally:
    sv.finish()
    t.done()
    sys.exit(1 if t.failed else 0)
