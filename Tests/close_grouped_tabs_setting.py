#!/usr/bin/env python3
"""Grouped tabs with and without one-press Close Tab, in a hidden Search.

Build first (`./build.sh debug`), then run this file with Python 3. Close Tab,
Reopen Closed Tab and the tab switcher are exercised through the event queue.
Each case runs with its own settings and files, all removed afterwards.
"""
import json
import subprocess
import sys

import keyboard
import split_view as sv


KEY = "tabs.closeGroupedTabs"
GROUP = "Work"


def state():
    return sv.sp("state")


def rows(st):
    return {tab["id"]: tab for tab in st["tabs"]}


def press(character, *modifiers, code=None):
    if code is None:
        code = keyboard.code(character)
    if code is None:
        raise RuntimeError(f"No key types {character} on the active keyboard layout")
    sv.cmd({"do": "press", "code": code, "chars": character, "mods": modifiers})
    return state()


def close():
    return press("w", "cmd")


def reopen():
    return press("t", "cmd", "shift")


def group(*ids):
    for index, tab in enumerate(ids):
        sv.cmd({"do": "group", "id": tab, "new": index == 0, "name": GROUP})


def work():
    return next((group for group in sv.cmd({"do": "group"})["groups"] if group["name"] == GROUP), None)


def test_default(t):
    """the untouched setting still puts a grouped page away on the first press"""
    sv.setup(sidebar=True)
    sv.launch()
    loose, grouped = sv.page("loose"), sv.page("grouped")
    group(grouped)
    sv.sp("select", id=grouped)

    closed = close()
    t.ok("first ⌘W retains the sleeping row and selects the awake tab",
         rows(closed).get(grouped, {}).get("asleep") is True and closed["activeID"] == loose, closed)
    t.ok("putting away adds nothing to Recently Closed", closed["ghosts"] == 0, closed["ghosts"])

    sv.sp("select", id=grouped)
    closed = close()
    t.ok("⌘W on the same page again removes its row", grouped not in rows(closed), closed)

    grouped = sv.page("switcher")
    group(grouped)
    sv.sp("select", id=loose)
    sv.cmd({"do": "switcher", "keys": True})
    press("\t", "ctrl", code=48)
    selected = sv.cmd({"do": "switcher"})
    t.ok("the switcher has picked the grouped tab", selected["selected"] == grouped, selected)
    closed = press("w", "ctrl")
    t.ok("default ⌃W keeps the grouped row asleep and leaves focus where it was",
         rows(closed).get(grouped, {}).get("asleep") is True and closed["activeID"] == loose, closed)


def test_top_tabs_and_address(t):
    """top tabs, address field priority, and restoring a group that went empty"""
    sv.setup(sidebar=False, **{KEY: True})
    sv.launch()
    t.ok("tabs are across the top", sv.cmd({"do": "probe"})["sidebar"] is False)
    loose, grouped = sv.page("loose"), sv.page("grouped")
    group(grouped)
    sv.sp("select", id=grouped)
    for tab in rows(state()).values():
        if tab["blank"]:
            sv.sp("close", id=tab["id"])
    sv.cmd({"do": "group", "name": GROUP, "fold": True})

    sv.cmd({"do": "peek", "url": f"{sv.BASE}/peek"})
    t.ok("Peek is open over the grouped tab", sv.cmd({"do": "probe"})["peekShown"])
    closed = close()
    t.ok("⌘W dismisses Peek before closing the grouped tab",
         grouped in rows(closed) and not sv.cmd({"do": "probe"})["peekShown"], closed)

    press("l", "cmd")
    closed = close()
    t.ok("the first ⌘W dismisses the address field without closing the tab",
         grouped in rows(closed) and closed["activeID"] == grouped, closed)
    closed = close()
    t.ok("the next ⌘W removes the last tab of the group", grouped not in rows(closed) and work() is None, closed)
    t.ok("focus goes to the remaining tab", closed["activeID"] == loose, closed["activeID"])

    restored = reopen()
    member = (work() or {}).get("tabs", [])
    t.ok("⇧⌘T restores the group with its page active",
         member == [restored["activeID"]] and rows(restored)[restored["activeID"]]["url"].endswith("/grouped"), restored)


def test_close_under_address_field(t):
    """the two close settings work together when the grouped page is the only tab"""
    sv.setup(**{KEY: True, "tabs.closeUnderField": True, "tabs.keepWindow": True})
    sv.launch()
    grouped = sv.page("only")
    group(grouped)
    for tab in rows(state()).values():
        if tab["blank"]:
            sv.sp("close", id=tab["id"])
    press("l", "cmd")

    closed = close()
    t.ok("⌘W closes the page under the field, leaving a new tab",
         work() is None and len(closed["tabs"]) == 1 and closed["tabs"][0]["blank"], closed)
    blank = closed["activeID"]
    t.ok("Keep the window leaves the new tab on a second ⌘W", close()["activeID"] == blank)
    restored = reopen()
    grouped = restored["activeID"]
    t.ok("the grouped page still reopens", (work() or {}).get("tabs") == [grouped], restored)

    sv.cmd({"do": "settings", "set": "keys.singleNavigation", "value": True})
    sv.cmd({"do": "key", "id": grouped, "text": "g"})
    closed = press("d")
    t.ok("single-key Close Tab honors the opt-in", grouped not in rows(closed), closed)


def test_selection_and_split(t):
    """selected grouped split and a loose tab close together; a selected pin stays"""
    sv.setup(sidebar=True, splitView=True, **{KEY: True})
    sv.launch()
    pinned, loose, left, right, front = (sv.page(name) for name in ("pin", "loose", "left", "right", "front"))
    group(left, right)
    sv.cmd({"do": "pin", "id": pinned})
    sv.sp("pair", id=right, **{"with": left}, side="right")
    sv.sp("select", id=right)

    closed = close()
    t.ok("⌘W closes the focused page of the split and keeps the other in the group",
         right not in rows(closed) and closed["activeID"] == left and (work() or {}).get("tabs") == [left], closed)
    restored = reopen()
    members = (work() or {}).get("tabs", [])
    t.ok("⇧⌘T puts both pages back in the split",
         len(members) == 2 and any(set(split["tabs"]) == set(members) for split in restored["splits"]), restored)

    sv.sp("select", id=front)
    sv.sp("pick", ids=[pinned, loose, *members, front])
    closed = close()
    t.ok("⌘W closes the picked split and loose tab; the pin sleeps and focus stays put",
         rows(closed).keys().isdisjoint((loose, *members)) and rows(closed).get(pinned, {}).get("asleep") is True
         and closed["activeID"] == front and closed["reopenTitle"] == "Reopen 3 Closed Tabs", closed)
    restored = reopen()
    members = (work() or {}).get("tabs", [])
    t.ok("one ⇧⌘T restores the loose tab and puts the grouped split back together",
         len(members) == 2 and any(set(split["tabs"]) == set(members) for split in restored["splits"])
         and any(tab["url"].endswith("/loose") for tab in restored["tabs"]), restored)


def test_switcher_and_remapped(t):
    """the tab switcher and a reassigned Close Tab key both honor the setting"""
    sv.setup(sidebar=True, **{KEY: True, "sidebar.icons": True})
    shortcuts = {"file.closeTab": {"key": {
        "key": "w", "command": True, "shift": False, "option": True, "control": False,
    }}}
    subprocess.run(["defaults", "write", sv.SUITE, "shortcuts", "-data", json.dumps(shortcuts).encode().hex()],
                   check=True)
    sv.launch()
    sv.cmd({"do": "ui", "side": "right", "look": "dark"})
    layout = sv.cmd({"do": "probe"})
    icons = sv.cmd({"do": "icons"})
    t.ok("the right-hand column is in icons-only mode",
         layout["sidebar"] and layout["sidePosition"] == "right" and icons["on"] and icons["columnWidth"] < 100,
         (layout, icons))
    grouped, front = sv.page("grouped"), sv.page("front")
    group(grouped)
    sv.sp("select", id=grouped)
    still_open = close()
    t.ok("the old shortcut no longer closes the grouped tab", grouped in rows(still_open), still_open)
    closed = press("w", "opt", "cmd")
    t.ok("the remapped Close Tab shortcut removes it", grouped not in rows(closed), closed)

    restored = reopen()
    grouped = restored["activeID"]
    sv.sp("select", id=front)
    sv.cmd({"do": "switcher", "keys": True})
    press("\t", "ctrl", code=48)
    selected = sv.cmd({"do": "switcher"})
    t.ok("the switcher has picked the background grouped tab", selected["selected"] == grouped, selected)
    closed = press("w", "ctrl")
    t.ok("⌃W removes the grouped card and tab without switching focus",
         grouped not in rows(closed) and closed["activeID"] == front, closed)


def test_internal_page(t):
    """Search's own pages reopen in the same group without duplicating an open page"""
    sv.setup(sidebar=True, splitView=True, **{KEY: True})
    sv.launch()
    loose = sv.page("loose")
    sv.cmd({"do": "ui", "show": "search://history"})
    history = state()["activeID"]
    group(history)

    closed = close()
    t.ok("⌘W removes History and its now-empty group", history not in rows(closed) and work() is None, closed)
    restored = reopen()
    members = (work() or {}).get("tabs", [])
    t.ok("⇧⌘T restores History into its group",
         members == [restored["activeID"]] and rows(restored)[restored["activeID"]]["internal"] == "search://history",
         restored)

    if not work():  # Keep the already-open check independent of the previous check.
        group(restored["activeID"])
    close()
    sv.cmd({"do": "ui", "show": "search://history"})
    open_history = state()["activeID"]
    restored = reopen()
    t.ok("⇧⌘T uses the already-open History tab without moving it",
         [tab["id"] for tab in restored["tabs"] if tab.get("internal") == "search://history"] == [open_history]
         and restored["activeID"] == open_history and work() is None, restored)

    group(loose, open_history)
    sv.sp("pair", id=open_history, **{"with": loose}, side="right")
    sv.sp("select", id=open_history)
    closed = close()
    restored = reopen()
    members = (work() or {}).get("tabs", [])
    t.ok("a grouped History tab also rejoins its split",
         open_history not in rows(closed) and restored["activeID"] in members
         and rows(restored)[restored["activeID"]]["internal"] == "search://history"
         and any(set(split["tabs"]) == set(members) for split in restored["splits"]), restored)


def main():
    t = sv.T()
    cases = {
        "default": test_default,
        "top": test_top_tabs_and_address,
        "field": test_close_under_address_field,
        "split": test_selection_and_split,
        "switcher": test_switcher_and_remapped,
        "history": test_internal_page,
    }
    for name, case in cases.items():
        sv.use(f"close-g-{name}")
        print(f"— {case.__doc__}")
        try:
            case(t)
        except Exception as error:
            t.ok(f"{case.__name__} ran to the end", False, error)
        finally:
            sv.finish()
    t.done()
    return 1 if t.failed else 0


if __name__ == "__main__":
    sys.exit(main())
