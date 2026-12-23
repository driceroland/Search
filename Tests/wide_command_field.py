#!/usr/bin/env python3
"""The optional wide floating field, driven with window-local keyboard events.
Build first; uses the split suite's isolated test world and only loopback pages.
"""
import sys
import time
import subprocess
import os
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv

sv.use("wide-command-field")
t = sv.T()

def press(code, chars, mods=()):
    sv.cmd({"do": "press", "code": code, "chars": chars, "mods": list(mods), "letgo": True})
    time.sleep(0.65)

def state():
    return sv.cmd({"do": "probe"})

def field():
    now = state()
    return now.get("fieldFrame", [0, 0, 0, 0]), now.get("responderIsAddress", False)

def escape():
    press(53, "\x1b")

def text(value):
    press(0, "a", ("cmd",))
    return sv.cmd({"do": "field", "text": value, "type": True})

def screenshot(name):
    if os.getenv("SEARCH_WIDE_REVIEW_SHOTS"):
        destination = sv.ROOT / "build" / (name + ".png")
        sv.cmd({"do": "picture", "path": str(destination), "page": False})

def centred(frame, width):
    return abs(frame[0] + frame[2] / 2 - width / 2) <= 8

try:
    sv.setup(sidebar=True, **{"newtab.floating": True, "field.wide": True,
                             "address.shown": True, "address.floatingOnClick": True, "newtab.arc": True})
    subprocess.run(["defaults", "write", sv.SUITE, "address.place", "-string", "side"], check=True)
    subprocess.run(["defaults", "write", sv.SUITE, "sidebar.position", "-string", "left"], check=True)
    sv.launch()
    a = sv.page("wide-test-alpha")
    b = sv.page("wide-test-beta")
    sv.sp("select", id=b)
    time.sleep(1.0)
    width = sv.cmd({"do": "resize", "width": 1200, "height": 900, "steps": 1})["size"][0]
    time.sleep(0.6)
    press(17, "t", ("cmd",))
    before, owns = field()
    t.ok("⌘T has one active address editor, whole-window centred and wide", owns and centred(before, width) and before[2] > 600, before)
    result = text("wide-test-alpha")
    after, owns = field()
    t.ok("typing changes the results without moving the editor", owns and abs(after[1] - before[1]) <= 2, (before, after))
    s = sv.cmd({"do": "suggest"})
    t.ok("an open tab is offered and selected", s["offers"] and s["offers"][0][1] == "open" and s["picked"] == 0, s)
    screenshot("wide-review-v2-command-t")
    count = len(sv.cmd({"do": "tabs"})["tabs"])
    sv.cmd({"do": "suggest", "action": "go"})
    time.sleep(0.6)
    tabs = sv.cmd({"do": "tabs"})["tabs"]
    t.ok("Return goes to the existing tab without making another", len(tabs) == count and any(x.get("active") and x["id"] == a for x in tabs), tabs)
    press(37, "l", ("cmd",))
    anchor, owns = field()
    caret = sv.cmd({"do": "caret"})
    geometry = state()
    detail = (anchor, geometry.get("wideFieldCanAnchor"), geometry.get("wideFieldAnchor"))
    t.ok("keyboard ⌘L is centred and owns the keys", owns and centred(anchor, width) and anchor[1] > 180 and anchor[2] > 600 and not geometry.get("wideFieldUsesAddressAnchor"), detail)
    t.ok("⌘L selects the whole original address", caret["text"] == f"{sv.BASE}/wide-test-alpha" and caret["selected"] == [0, len(caret["text"])], caret)
    screenshot("wide-review-v2-command-l")
    escape()
    t.ok("Escape dismisses the floating field", not state()["field"])
    # The hidden bench calls the same address-line tap handler as the view,
    # so the rendered editor is exercised without sending a physical click
    # to the user's desktop.
    sv.cmd({"do": "suggest", "action": "addressClick"})
    time.sleep(0.7)
    anchor, owns = field()
    geometry = state()
    caret = sv.cmd({"do": "caret"})
    t.ok("a floating click grows from the left address line", owns and anchor[0] < 100 and anchor[1] < 180 and anchor[2] > 600 and geometry.get("wideFieldUsesAddressAnchor"), anchor)
    t.ok("click selects the whole original address", caret["text"] == f"{sv.BASE}/wide-test-alpha" and caret["selected"] == [0, len(caret["text"])], caret)
    screenshot("wide-review-v2-address-click")
    escape()
    press(37, "l", ("cmd",))
    field_after_click, owns = field()
    t.ok("the next shortcut is still centred after using the anchored click", owns and centred(field_after_click, width), field_after_click)
    escape()
    width = sv.cmd({"do": "resize", "width": 600, "height": 460, "steps": 1})["size"][0]
    press(17, "t", ("cmd",))
    small, owns = field()
    t.ok("the centred field shrinks to a narrow window", owns and centred(small, width) and small[2] <= width - 28, small)
    after = text("wide-test")
    t.ok("narrow field remains editable with matching results", field()[1] and bool(after["offers"]), after)
    escape()
    press(37, "l", ("cmd",))
    small, owns = field()
    t.ok("keyboard ⌘L fits a narrow window and stays centred", owns and centred(small, width), small)
    escape()

    sv.cmd({"do": "suggest", "action": "addressClick"})
    time.sleep(0.7)
    small_click, owns = field()
    t.ok("anchored click fits a narrow window", owns and small_click[0] >= 0 and small_click[0] + small_click[2] <= width, small_click)
    escape()

    # With the column folded away, and across the top: no stale left anchor.
    width = sv.cmd({"do": "resize", "width": 1200, "height": 900, "steps": 1})["size"][0]
    sv.cmd({"do": "ui", "folded": True}); time.sleep(0.7)
    press(37, "l", ("cmd",))
    folded, owns = field()
    t.ok("⌘L falls back to the centred card with the sidebar folded", owns and centred(folded, width), folded)
    escape()
    sv.cmd({"do": "ui", "folded": False, "sidebar": False}); time.sleep(0.7)
    press(37, "l", ("cmd",))
    top, owns = field()
    t.ok("keyboard ⌘L stays centred with tabs across the top", owns and centred(top, width) and top[2] > 600, top)
    escape()
    sv.cmd({"do": "suggest", "action": "addressClick"})
    time.sleep(0.7)
    top_click, owns = field()
    t.ok("a floating click in the top address falls back to the centred card", owns and centred(top_click, width) and top_click[2] > 600, top_click)
    escape()

    sv.cmd({"do": "ui", "sidebar": True, "fullscreen": True, "look": "dark"})
    time.sleep(0.7)
    press(17, "t", ("cmd",))
    full, owns = field()
    t.ok("fullscreen chrome and dark theme keep whole-window ⌘T", owns and centred(full, width), full)
    escape()
    sv.cmd({"do": "ui", "fullscreen": False}); time.sleep(0.7)

    # A private page's cancelled draft must not become regular.
    sv.sp("private", url=f"{sv.BASE}/wide-private-neutral")
    time.sleep(0.8)
    press(17, "t", ("cmd",))
    marker = "neutral-private-draft"
    text(marker)
    s = sv.cmd({"do": "suggest"})
    t.ok("the private floating field has its own typed words", marker in str(s), s)
    escape()
    sv.sp("select", id=b); time.sleep(0.7)
    press(17, "t", ("cmd",))
    s = sv.cmd({"do": "suggest"})
    t.ok("the private words are not resurrected over a regular page", marker not in str(s), s)
    escape()
finally:
    t.done()
    sv.finish()
sys.exit(1 if t.failed else 0)
