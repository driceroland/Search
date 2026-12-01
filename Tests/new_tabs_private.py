#!/usr/bin/env python3
"""Settings › Tabs › New tabs are private (#1889), in a hidden probe.

Build first (`./build.sh debug`), then `python3 Tests/new_tabs_private.py`.
It uses the split suite's harness in a world of its own (new-tabs-private):
started hidden, no window shown, everything removed afterwards.

On, ⌘T and ⌘N open a private tab; with private tabs in a separate window,
in that window. The blank tab left when the last one closes, and the tabs
brought back at launch, stay regular.
"""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("new-tabs-private")
t = sv.T()
SETTING = "tabs.newPrivate"


def windows(action="list", **f): return sv.cmd({"do": "windows", "action": action, **f})["windows"]
def state(n=1): return sv.sp("state", window=n)
def shy(n): return [tab["shy"] for tab in state(n)["tabs"] if not tab.get("pinned")]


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

    # Quit and launch: the regular tabs come back regular.
    sv.quit()
    sv.launch()
    t.ok("the session comes back regular", not any(shy(1)) and len([w for w in windows() if w["open"]]) == 1, windows())
finally:
    t.done(); sv.finish()
sys.exit(1 if t.failed else 0)
