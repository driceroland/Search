#!/usr/bin/env python3
"""Settings › Tabs › New tabs are private (#1889), in a hidden probe.

Build first (`./build.sh debug`), then `python3 Tests/new_tabs_private.py`.
It uses the split suite's harness in a world of its own (new-tabs-private):
started hidden, no window shown, everything removed afterwards.

On, ⌘T and ⌘N open a private tab; with private tabs in a separate window,
in that window. Words typed after ⌘L go with ⌘T to the private tab, and
what a private tab visits stays out of History. The blank tab left when the
last one closes, the tabs brought back at launch, and a group's + stay
regular. Keys are pressed as a person presses them, through the app.
"""
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("new-tabs-private")
t = sv.T()
SETTING = "tabs.newPrivate"


def windows(action="list", **f): return sv.cmd({"do": "windows", "action": action, **f})["windows"]
def state(n=1): return sv.sp("state", window=n)
def shy(n): return [tab["shy"] for tab in state(n)["tabs"] if not tab.get("pinned")]
def opened(): return [w for w in windows() if w["open"]]
def active(n=1):
    now = state(n); return next(tab for tab in now["tabs"] if tab["id"] == now["activeID"])
def press(code, chars, mods=("cmd",), **f):
    sv.cmd({"do": "press", "code": code, "chars": chars, "mods": list(mods), **f}); time.sleep(0.6)
def cmd_t(**f): press(17, "t", **f)
def cmd_l(**f): press(37, "l", **f)
def field(n=1): return sv.cmd({"do": "suggest", "window": n})
def put(text, n=1): sv.cmd({"do": "field", "text": text, "window": n}); time.sleep(0.4)
def enter(n=1): sv.cmd({"do": "suggest", "action": "go", "window": n}); time.sleep(1.2)
def launching(): return sv.cmd({"do": "group"})["launching"]


try:
    sv.setup()
    sv.launch()
    sv.cmd({"do": "go", "id": windows()[0]["ids"][0], "url": f"{sv.BASE}/regular"})

    found = sv.cmd({"do": "settings", "find": "always private"})
    t.ok("off by default", found["values"][SETTING] is False, found["values"].get(SETTING))
    t.ok("Find a setting finds it", any(item["id"] == SETTING for item in found["found"]))
    sv.sp("launch")
    t.ok("off: ⌘T is regular", shy(1) == [False, False], shy(1))
    sv.sp("closeTab", id=state()["activeID"])

    # On, in the window it was asked for in.
    sv.cmd({"do": "settings", "set": SETTING, "value": True})
    sv.sp("launch")
    t.ok("on: ⌘T is private", shy(1) == [False, True], shy(1))
    windows("new")
    ws = windows()
    t.ok("⌘N: a window with one private tab", len(ws) == 2 and shy(2) == [True], (ws, shy(2)))
    # The regular tab last: closing a private one leaves a private blank, as it always did.
    for tab in sorted(state(1)["tabs"], key=lambda tab: not tab["shy"]):
        sv.sp("closeTab", window=1, id=tab["id"])
    t.ok("the blank left by closing the last tab is regular", shy(1) in ([False], []), shy(1))
    windows("close", n=2)

    # ⌘N with the last window closed: it comes back with its tabs, a private one in front.
    sv.cmd({"do": "go", "id": state()["activeID"], "url": f"{sv.BASE}/kept"})
    windows("close", n=1)
    windows("new")
    now = state()
    front = next(tab for tab in now["tabs"] if tab["id"] == now["activeID"])
    t.ok("⌘N brings the closed window back, a private tab in front",
         windows()[0]["open"] and front["shy"] and f"{sv.BASE}/kept" in windows()[0]["tabs"], (windows(), now["tabs"]))
    sv.sp("closeTab", id=now["activeID"])

    # ⌘L, words, then ⌘T: the words go to the private tab.
    kept = state()["activeID"]
    cmd_l(); put("weather berlin"); cmd_t()
    t.ok("⌘T after typing in ⌘L takes the words to a private tab",
         active()["shy"] and field()["typed"] == "weather berlin", (active(), field()["typed"]))

    # A private tab's visit stays out of History; a regular tab's goes in.
    sv.cmd({"do": "go", "id": state()["activeID"], "url": f"{sv.BASE}/secret"}); time.sleep(0.8)
    sv.cmd({"do": "select", "id": kept}); time.sleep(0.4)
    cmd_l(); put(f"{sv.BASE}/public"); enter()
    history = sv.cmd({"do": "profile", "action": "history"})["history"]
    t.ok("History keeps the regular visit, not the private one",
         any(u.endswith("/public") for u in history) and not any(u.endswith("/secret") for u in history), history)

    # The address field's "new tab" command is a new tab asked for by hand.
    cmd_l(); put("new tab")
    count = len(state()["tabs"])
    enter()
    t.ok("\"new tab\" in the address field opens a private tab",
         active()["shy"] and len(state()["tabs"]) == count + 1, active())
    for tab in [tab for tab in state()["tabs"] if tab["shy"]]:
        sv.sp("closeTab", id=tab["id"])

    # With private tabs in a separate window: there.
    sv.cmd({"do": "settings", "set": "tabs.privateWindow", "value": True})
    sv.cmd({"do": "go", "id": state()["activeID"], "url": f"{sv.BASE}/regular"})
    before = windows()[0]["ids"]
    sv.sp("launch")
    ws = [w for w in windows() if w["open"]]
    t.ok("⌘T goes to the private window", len(ws) == 2 and ws[0]["ids"] == before and not ws[1]["files"], ws)
    windows("front", n=1)
    windows("new")
    ws = [w for w in windows() if w["open"]]
    t.ok("⌘N is that private window, no new regular one", len(ws) == 2, ws)

    # Words typed in the regular window's ⌘L go to the private window's tab.
    windows("front", n=1)
    cmd_l(window=1); put("berlin news", n=1); cmd_t(window=1)
    t.ok("⌘L's words go with ⌘T to the private window",
         field(2)["typed"] == "berlin news" and not field(1)["editing"], (field(2)["typed"], field(1)["editing"]))

    # Quit and launch: the regular tabs come back regular.
    sv.quit()
    sv.launch()
    t.ok("the session comes back regular", not any(shy(1)) and len([w for w in windows() if w["open"]]) == 1, windows())

    # Every window closed: ⌘N opens the private window alone. (Here, on a
    # window that hasn't been closed before: the probe's close doesn't reach
    # one brought back, with the setting off as well.)
    sv.sp("launch")
    windows("close", n=2); time.sleep(0.4)
    windows("close", n=1); time.sleep(0.4)
    windows("new")
    ws = opened()
    t.ok("every window closed, ⌘N opens the private window alone", len(ws) == 1 and not ws[0]["files"], ws)

    # The floating field and tab groups: a group's + stays regular, one tab.
    sv.quit()
    sv.setup(**{SETTING: True, "newtab.floating": True, "tabs.groups": True})
    sv.launch()
    sv.cmd({"do": "go", "id": state()["activeID"], "url": f"{sv.BASE}/regular"}); time.sleep(0.8)
    page = state()["activeID"]
    cmd_t()
    t.ok("floating on, ⌘T on a regular page: a private tab, no field", active()["shy"] and not launching(), active())
    sv.sp("closeTab", id=state()["activeID"])
    sv.cmd({"do": "select", "id": page}); time.sleep(0.4)
    sv.cmd({"do": "group", "id": page, "new": True, "name": "G"}); time.sleep(0.4)
    count = len(state()["tabs"])
    sv.cmd({"do": "group", "name": "G", "newTab": True}); time.sleep(0.6)
    t.ok("a group's +: the floating field, no private tab beside it", launching() and len(state()["tabs"]) == count, state()["tabs"])
    put(f"{sv.BASE}/in-group"); enter()
    now = state()
    at = [tab["id"] for tab in now["tabs"]].index(now["activeID"])
    t.ok("Return there makes one regular tab in the group",
         not active()["shy"] and len(now["tabs"]) == count + 1 and now["groupIDs"][at] != "", (now["tabs"], now["groupIDs"]))
finally:
    t.done(); sv.finish()
sys.exit(1 if t.failed else 0)
