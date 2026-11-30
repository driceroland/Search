#!/usr/bin/env python3
"""Settings › Tabs › Open private tabs in a separate window, in a hidden probe.

Build first (`./build.sh debug`), then `python3 Tests/private_tab_window.py`.
It uses the split suite's harness in a world of its own (private-tab-window):
started hidden, no window shown, everything removed afterwards.

Off, a private tab opens in the window it was asked for in. On, every
private tab of a profile goes into one private window: whichever space it
was asked for in, holding private tabs alone, with no spaces of its own,
never written down. What it can't hold (Search's own pages, an extension's,
a link from another app) goes to the regular window you were last in.
"""
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("private-tab-window")
t = sv.T()
SETTING = "tabs.privateWindow"


def windows(action="list", **f): return sv.cmd({"do": "windows", "action": action, **f})["windows"]
def state(n=1): return sv.sp("state", window=n)
def shy(n): return [tab["shy"] for tab in state(n)["tabs"]]


try:
    sv.setup(spaces=True)
    sv.launch()
    sv.cmd({"do": "go", "id": windows()[0]["ids"][0], "url": f"{sv.BASE}/regular"})

    # Off by default, and findable.
    found = sv.cmd({"do": "settings", "find": "incognito"})
    t.ok("off by default", found["values"][SETTING] is False, found["values"].get(SETTING))
    t.ok("Find a setting finds it", any(item["id"] == SETTING for item in found["found"]))
    sv.sp("private")
    t.ok("off: the private tab is in the same window", len(windows()) == 1 and shy(1).count(True) == 1, windows())
    sv.sp("closeTab", id=state()["activeID"])

    # On: a window of its own, the regular one as it was.
    sv.cmd({"do": "settings", "set": SETTING, "value": True})
    regular = windows()[0]["ids"]
    sv.sp("private")
    ws = windows()
    t.ok("on: ⇧⌘N opens a second window", len(ws) == 2 and ws[0]["ids"] == regular, ws)
    t.ok("holding one private tab", len(ws[1]["ids"]) == 1 and shy(2) == [True], ws)
    t.ok("not the profile's session files", not ws[1]["files"], ws)
    look = sv.cmd({"do": "space", "window": 2})
    t.ok("washed violet, at Rich", (look["wash"], look["strength"]) == ("Violet", "rich"), look["wash"])
    t.ok("the regular window keeps its own", sv.cmd({"do": "space", "window": 1})["wash"] == "", windows())

    # Open in Private Tab, from the regular window: the same private window.
    sv.sp("private", url=f"{sv.BASE}/bookmark")
    ws = windows()
    t.ok("Open in Private Tab joins it", len(ws) == 2 and f"{sv.BASE}/bookmark" in ws[1]["tabs"], ws)

    # From another space: still the one window, a private window per profile.
    # (Its blank tab is given a page first, or ⇧⌘N would go to that one.)
    blank = next(tab["id"] for tab in state(2)["tabs"] if not tab["url"])
    sv.cmd({"do": "go", "window": 2, "id": blank, "url": f"{sv.BASE}/private"})
    home = state()["spaceID"]
    sv.sp("space", spaceAction="new", name="Work")
    sv.sp("private")
    ws = windows()
    t.ok("⇧⌘N from another space: the same private window", len(ws) == 2 and len(ws[1]["ids"]) == 3, ws)
    t.ok("the regular window is in Work", ws[0]["space"] == "Work", ws)

    # Inside it: ⌘T is private, and it has no spaces to go to.
    windows("front", n=2)
    blank = state(2)["activeID"]
    sv.cmd({"do": "go", "window": 2, "id": blank, "url": f"{sv.BASE}/work"})
    made = sv.sp("newTab", window=2)["resultID"]
    t.ok("⌘T in the private window is private", made in windows()[1]["ids"] and len(shy(2)) == 4 and all(shy(2)), shy(2))
    before = windows()
    sv.sp("space", window=2, spaceAction="go", spaceID=home)
    ws = windows()
    t.ok("a space switch there does nothing", [w["space"] for w in ws] == [w["space"] for w in before], ws)

    # Moves: a private window's tab stays, a regular tab never goes in.
    private_tab = ws[1]["ids"][0]
    sv.cmd({"do": "towindow", "window": 2, "id": private_tab, "to": 1})
    t.ok("Move to Window can't take a tab out of it", private_tab in windows()[1]["ids"], windows())
    regular_tab = windows()[0]["ids"][0]
    sv.cmd({"do": "towindow", "window": 1, "id": regular_tab, "to": 2})
    t.ok("nor put a regular tab in", regular_tab in windows()[0]["ids"], windows())

    # Search's own page asked for in it: in the regular window.
    page = sv.sp("open", window=2, url="search://history")["resultID"]
    ws = windows()
    t.ok("Search's own page opens in the regular window", page in ws[0]["ids"] and len(ws[1]["ids"]) == 4, ws)

    # An extension's page, behind: in the regular window, the private one in front.
    windows("front", n=2)
    opened = sv.sp("open", window=2, url="chrome-extension://private-window-test/page.html", foreground=False)["resultID"]
    ws = windows()
    t.ok("an extension's page opens in the regular window", opened in ws[0]["ids"], ws)
    t.ok("leaving the private window in front", ws[1]["front"], ws)

    # A link from another app, with the private window in front: the regular one.
    count = len(windows()[0]["ids"])
    windows("link", url=f"{sv.BASE}/from-app")
    time.sleep(1)
    ws = windows()
    t.ok("a link from another app opens in the regular window",
         f"{sv.BASE}/from-app" in ws[0]["tabs"] and f"{sv.BASE}/from-app" not in ws[1]["tabs"], ws)

    # Its last tab closed, it goes, and ⇧⌘T doesn't bring it back.
    for tab in state(2)["tabs"]:
        sv.sp("closeTab", window=2, id=tab["id"])
    ws = windows()
    t.ok("closing its last tab closes it", len(ws) == 1, ws)
    t.ok("and ⇧⌘T doesn't bring it back", len(windows("reopen")) == 1)

    # An inline private tab made before the switch keeps its place; Clear
    # there leaves a private tab in that window, not another window.
    sv.cmd({"do": "settings", "set": SETTING, "value": False})
    sv.sp("private", url=f"{sv.BASE}/inline")
    inline = state()["activeID"]
    sv.cmd({"do": "settings", "set": SETTING, "value": True})
    sv.sp("clear")
    ws = windows()
    t.ok("Clear on an inline private tab stays in its window",
         len(ws) == 1 and inline not in ws[0]["ids"] and state()["tabs"][-1]["shy"], ws)

    # Every regular window closed: ⇧⌘N opens the private window alone, and a
    # quit and launch brings back the regular one only.
    windows("close", n=1)
    sv.sp("private")
    ws = windows()
    t.ok("with the window closed, ⇧⌘N opens the private window alone",
         len(ws) == 2 and not ws[0]["open"] and ws[1]["open"], ws)
    sv.quit()
    sv.launch()
    ws = windows()
    t.ok("a private window is never brought back at launch", len(ws) == 1 and not any(shy(1)), ws)
finally:
    t.done(); sv.finish()
sys.exit(1 if t.failed else 0)
