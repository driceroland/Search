#!/usr/bin/env python3
"""Move the page to the window you're using (Twins.takeLivePage), in a
hidden probe with two windows and Same tabs in every window on.

Build first (`./build.sh debug`), then `python3 Tests/live_tabs.py`. Same
harness as mirror_tabs.py: started hidden, in a world of its own, driven
through ./bench's socket, everything removed afterwards.

- picked in window 2, the tab awake in window 1 comes over: the same view,
  nothing loaded again (a value the page holds is still there), and window
  1's tab for it asleep, saying where it went over the picture of it;
- picked back in window 1 (Bring here picks it too), it goes back the same
  way;
- put to sleep where it went, picked in the other window, it wakes there;
- out of a Split View pane, the split stays, that pane saying so;
- the window holding the page closed, the page goes on in the other.
"""
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("live-tabs")


def state(n):
    return sv.cmd({"do": "split", "action": "state", "window": n})


def tab(n, path):
    want = f"{sv.BASE}/{path}"
    return next((x for x in state(n)["tabs"] if x["url"] == want), None)


def tid(n, path):
    found = tab(n, path)
    return found and found["id"]


def held(n, path):
    """The value the page was given, or None once it has loaded again."""
    return sv.cmd({"do": "eval", "id": tid(n, path), "js": "window.held || null", "window": n}).get("value")


def settled(cond, within=6):
    end = time.time() + within
    while time.time() < end:
        if cond():
            return True
        time.sleep(0.3)
    return cond()


def main():
    t = sv.T()
    try:
        sv.setup(spaces=True, splitView=True); sv.launch()
        sv.page("a"); sv.page("b")
        sv.cmd({"do": "windows", "action": "new"}); time.sleep(1.5)
        sv.cmd({"do": "settings", "set": "tabs.mirror", "value": True})
        v = sv.cmd({"do": "settings", "set": "tabs.livePages", "value": True})["values"]
        t.ok("switched on", v.get("tabs.livePages") is True, v.get("tabs.livePages"))
        t.ok("window 2 lists a", settled(lambda: tab(2, "a") is not None), state(2)["tabs"])

        sv.sp("select", id=tid(1, "a"))
        t.ok("a awake in 1", settled(lambda: (tab(1, "a") or {}).get("built")), tab(1, "a"))
        sv.cmd({"do": "eval", "id": tid(1, "a"), "js": "window.held = 'kept'"})
        view = tab(1, "a")["web"]

        sv.sp("select", id=tid(2, "a"), window=2)
        t.ok("picked in 2: on screen in 2", settled(lambda: (tab(2, "a") or {}).get("built")), tab(2, "a"))
        t.ok("…the same view", (tab(2, "a") or {}).get("web") == view, (view, tab(2, "a")))
        t.ok("…nothing loaded again", held(2, "a") == "kept", held(2, "a"))
        t.ok("…asleep in 1", not (tab(1, "a") or {}).get("built"), tab(1, "a"))
        t.ok("…still listed in both, in the same place",
             [x["url"] for x in state(1)["tabs"]] == [x["url"] for x in state(2)["tabs"]],
             ([x["url"] for x in state(1)["tabs"]], [x["url"] for x in state(2)["tabs"]]))

        t.ok("…window 1 says where it went", (tab(1, "a") or {}).get("away") is True, tab(1, "a"))
        t.ok("…over the picture of it", settled(lambda: (tab(1, "a") or {}).get("covered")), tab(1, "a"))
        t.ok("…window 2 doesn't", (tab(2, "a") or {}).get("away") is False, tab(2, "a"))

        # Bring here: the button picks the tab, as its row does.
        sv.sp("select", id=tid(1, "a"))
        t.ok("picked back in 1: the same view", settled(lambda: (tab(1, "a") or {}).get("web") == view), tab(1, "a"))
        t.ok("…nothing loaded again", held(1, "a") == "kept", held(1, "a"))
        t.ok("…asleep in 2", not (tab(2, "a") or {}).get("built"), tab(2, "a"))
        t.ok("…window 2 says where it went", (tab(2, "a") or {}).get("away") is True, tab(2, "a"))
        t.ok("…window 1 doesn't", (tab(1, "a") or {}).get("away") is False, tab(1, "a"))

        # Put to sleep in 1 since, out of sight: picked in 2, it wakes there.
        sv.sp("select", id=tid(1, "b"))
        slept = sv.cmd({"do": "sleep", "id": tid(1, "a"), "hand": True})
        t.ok("asleep in 1 now", slept.get("asleep") is True, slept)
        sv.sp("select", id=tid(2, "a"), window=2)
        t.ok("picked in 2: woken there", settled(lambda: (tab(2, "a") or {}).get("built")), tab(2, "a"))
        t.ok("…no longer saying it's elsewhere", (tab(2, "a") or {}).get("away") is False, tab(2, "a"))
        t.ok("…still asleep in 1", not (tab(1, "a") or {}).get("built"), tab(1, "a"))

        # In a Split View in 1, picked in 2: the split stays, that pane
        # saying where its page went, the other page still there.
        sv.page("c")
        t.ok("window 2 lists c", settled(lambda: tab(2, "c") is not None), state(2)["tabs"])
        sv.sp("pair", id=tid(1, "c"), **{"with": tid(1, "b")}, side="right")
        sv.sp("select", id=tid(1, "b"))
        t.ok("b | c on screen in 1", settled(lambda: set(state(1)["visibleIDs"]) == {tid(1, "b"), tid(1, "c")}), state(1)["visibleIDs"])
        t.ok("…both awake", settled(lambda: (tab(1, "b") or {}).get("built") and (tab(1, "c") or {}).get("built")),
             (tab(1, "b"), tab(1, "c")))
        pane = tab(1, "c")["web"]
        beside = tab(1, "b")["web"]

        sv.sp("select", id=tid(2, "c"), window=2)
        t.ok("c picked in 2: the same view there", settled(lambda: (tab(2, "c") or {}).get("web") == pane), (pane, tab(2, "c")))
        st = state(1)
        t.ok("…the split stays in 1", len(st["splits"]) == 1 and set(st["splits"][0]["tabs"]) == {tid(1, "b"), tid(1, "c")}, st["splits"])
        t.ok("…both panes still up", set(st["visibleIDs"]) == {tid(1, "b"), tid(1, "c")}, st["visibleIDs"])
        t.ok("…c's pane says where it went", (tab(1, "c") or {}).get("away") is True, tab(1, "c"))
        t.ok("…over the picture of it", settled(lambda: (tab(1, "c") or {}).get("covered")), tab(1, "c"))
        t.ok("…b untouched beside it", (tab(1, "b") or {}).get("web") == beside, tab(1, "b"))

        sv.sp("select", id=tid(1, "c"))
        t.ok("Bring here in the pane: the same view back", settled(lambda: (tab(1, "c") or {}).get("web") == pane), tab(1, "c"))
        st = state(1)
        t.ok("…in the split still", len(st["splits"]) == 1 and set(st["visibleIDs"]) == {tid(1, "b"), tid(1, "c")},
             (st["splits"], st["visibleIDs"]))
        t.ok("…c's pane no longer away", (tab(1, "c") or {}).get("away") is False, tab(1, "c"))
        t.ok("…window 2 says where it went", (tab(2, "c") or {}).get("away") is True, tab(2, "c"))

        # The window holding the page closed: the page goes on, in window 1,
        # where c's pane said it was elsewhere, as it was.
        sv.sp("select", id=tid(2, "c"), window=2)
        t.ok("c in 2 again", settled(lambda: (tab(2, "c") or {}).get("web") == pane), tab(2, "c"))
        sv.cmd({"do": "eval", "id": tid(2, "c"), "js": "window.held = 'kept'", "window": 2})
        sv.cmd({"do": "windows", "action": "close", "n": 2}); time.sleep(2)
        t.ok("window 2 closed", len(sv.cmd({"do": "windows"})["windows"]) == 1, sv.cmd({"do": "windows"}))
        t.ok("…c's page in 1: the same view", settled(lambda: (tab(1, "c") or {}).get("web") == pane), (pane, tab(1, "c")))
        t.ok("…nothing loaded again", held(1, "c") == "kept", held(1, "c"))
        t.ok("…no longer saying it's elsewhere", (tab(1, "c") or {}).get("away") is False, tab(1, "c"))
        t.ok("…in its pane, the split as it was", set(state(1)["visibleIDs"]) == {tid(1, "b"), tid(1, "c")}, state(1)["visibleIDs"])
    finally:
        t.done(); sv.finish()
    sys.exit(1 if t.failed else 0)


if __name__ == "__main__":
    main()
