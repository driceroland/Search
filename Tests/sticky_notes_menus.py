#!/usr/bin/env python3
"""Sticky Notes' menu items (StickyNotesMenus.swift): wherever a page can be
bookmarked, Add Note, or Edit Note once one is kept, with the page's and the
site's under it. Picking one opens that sticky, the tab brought to the front
first; from a list (bookmarks, history, archive), on the page's tab if it is
open, in a new tab if not. ⌥⌘K (Bookmarks › Show Note) as the address
field's mark. None of it with notes off.

Build first (`./build.sh`), then `python3 Tests/sticky_notes_menus.py`.
Same harness as sticky_notes.py: hidden, in a world of its own.
"""
import json
import shutil
import sys
import tempfile
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("sticky-notes-menus")
t = sv.T()


def notes(tab, action="state", **f):
    return sv.cmd({"do": "notes", "id": tab, "action": action, **f})


try:
    sv.setup(sidebar=True)
    sv.launch()
    a = sv.page("one"); time.sleep(1.0)
    t.ok("off: no Add Note anywhere", notes(a)["choices"] is None, notes(a))
    sv.finish()

    sv.setup(sidebar=True, **{"notes.on": True})
    sv.launch()
    a = sv.page("one"); time.sleep(0.8)
    b = sv.page("two"); time.sleep(0.8)
    st = notes(a)
    t.ok("on: Add Note, with the page's item", (st["choices"] or {}).get("title") == "Add Note"
         and st["choices"]["page"] == "Note on This Page…", st)
    t.ok("…the site's item names the site", (st["choices"] or {}).get("site", "").startswith("Note on "), st)

    # Picked on a tab behind: it comes to the front, its sticky open.
    t.ok("b is in front to start", notes(b)["front"].lower().startswith(b.lower()), notes(b))
    st = notes(a, "pick", scope="site")
    t.ok("picked on a tab behind: that tab in front", st["front"].lower().startswith(a.lower()), st)
    t.ok("…its site sticky open", st["open"] == ["site"], st)
    notes(a, "set", scope="site", text="kept for the site")
    t.ok("one kept: Edit Note", notes(a)["choices"]["title"] == "Edit Note")
    t.ok("…on the site's other pages too", notes(b)["choices"]["title"] == "Edit Note")
    notes(a, "close", scope="site")

    # ⌥⌘K: the tab in front's, open and put away.
    st = notes(a, "command")
    t.ok("⌥⌘K opens what the page has", st["open"] == ["site"], st)
    st = notes(a, "command")
    t.ok("⌥⌘K again puts it away", st["open"] == [], st)

    # From a list: the page open already, so its tab, not a new one.
    url_b = sv.ev(b, "location.href")
    before = notes(a)["tabs"]
    st = notes(a, "pick", scope="page", url=url_b)
    t.ok("from a list, page open: no new tab", st["tabs"] == before, (before, st["tabs"]))
    st = notes(b)
    t.ok("…its tab in front, the page sticky open", st["front"].lower().startswith(b.lower()) and st["open"] == ["page"], st)
    notes(b, "close", scope="page")

    # From a list, the page not open: a new tab, the sticky on it.
    url_c = url_b.rsplit("/", 1)[0] + "/three"
    st = notes(a, "pick", scope="page", url=url_c); time.sleep(1.2)
    t.ok("from a list, page not open: a new tab", st["tabs"] == before + 1, (before, st["tabs"]))
    st = notes(st["front"])
    t.ok("…in front, its page sticky open", st["open"] == ["page"], st)

    # Notes: every note, newest edit first; a row opens its page, sticky open.
    notes(a, "set", scope="page", text="first page note")
    time.sleep(0.3)
    notes(a, "set", scope="site", text="the site's, edited last")
    st = notes(a)
    t.ok("the list: newest edit first", [x["text"] for x in st["listed"]][:2] == ["the site's, edited last", "first page note"], st["listed"])
    st = notes(a, "list")
    t.ok("Show All Notes…: a Notes tab", st["listing"] is True and st["frontPage"] == "search://notes", st)
    st = notes(a, "list", row=1)
    t.ok("a row clicked: its page in front", st["front"].lower().startswith(a.lower()), st)
    t.ok("…with its sticky open", notes(a)["open"] == ["page"], notes(a))
    notes(a, "close", scope="page")
    st = notes(a, "list", spread=True)
    t.ok("with the spaces out: beside the tray", st["spreadNotes"] is True, st)
    st = notes(a, "list", row=0); time.sleep(1.5)
    t.ok("a row clicked there: the spaces go away", notes(a)["spreadNotes"] is False, notes(a))
    t.ok("…the site's sticky open", notes(st["front"])["open"] == ["site"], notes(st["front"]))

    # File › Export Notes…: Markdown, or JSON by its name.
    out = Path(tempfile.mkdtemp(prefix="notes-export-"))
    said = notes(a, "export", path=str(out / "Search Notes.md"))
    t.ok("export: the command is there", said["command"] is True, said)
    md = (out / "Search Notes.md").read_text()
    t.ok("export: Markdown with each note", said["said"].endswith("notes exported") and md.startswith("# Search Notes"), (said, md[:200]))
    notes(a, "export", path=str(out / "notes.json"))
    kept = json.load(open(out / "notes.json"))
    t.ok("export: JSON when the name ends in .json", kept["format"] == "search-notes" and len(kept["notes"]) >= 1, kept)
    shutil.rmtree(out, ignore_errors=True)

    # Hide Sticky Notes (⇧⌘K): every sticky and mark out of sight, which
    # were open kept; shown again by the same key, ⌥⌘K or opening a note.
    c = sv.page("three"); time.sleep(0.8)
    notes(c, "set", text="hide me")
    notes(c, "show", scope="page"); time.sleep(0.8)
    open_band = notes(c)["band"] or 0
    t.ok("hide: a sticky open first", open_band > 0 and notes(c)["hidden"] is False, notes(c))
    notes(c, "keyhide"); time.sleep(0.8)
    st = notes(c)
    t.ok("⇧⌘K: hidden, the page has its full height", st["hidden"] is True and (st["band"] or 0) == 0, st)
    t.ok("…which were open is kept", st["open"] == ["page"], st)
    t.ok("…the note itself kept", st["page"] == "hide me", st)
    t.ok("…Add Note is still offered", st["choices"] is not None, st)
    sv.quit(); sv.launch()
    c2 = notes(None)["front"]
    t.ok("still hidden after a relaunch", notes(c2)["hidden"] is True, notes(c2))
    c = sv.page("three"); time.sleep(0.8)
    notes(c, "keyhide"); time.sleep(0.8)
    t.ok("⇧⌘K again: shown", notes(c)["hidden"] is False, notes(c))
    notes(c, "hideall"); time.sleep(0.5)
    notes(c, "command"); time.sleep(0.8)
    st = notes(c)
    t.ok("⌥⌘K while hidden: shown, this page's sticky open", st["hidden"] is False and "page" in st["open"] and (st["band"] or 0) > 0, st)
    notes(c, "hideall"); time.sleep(0.5)
    notes(c, "pick", scope="site"); time.sleep(0.8)
    t.ok("Add Note while hidden: shown again", notes(c)["hidden"] is False, notes(c))
finally:
    sv.finish()
    t.done()
    sys.exit(1 if t.failed else 0)
