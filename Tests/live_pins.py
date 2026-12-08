#!/usr/bin/env python3
"""A pin's page moves to the window you're using, as an open tab's does
(Twins.peers, Twins.takeLivePage), in a hidden probe with two windows,
Same tabs in every window and its line Move the page to the window
you're using on.

Build first (`./build.sh debug`), then `python3 Tests/live_pins.py`. Same
harness as live_tabs.py: started hidden, in a world of its own, driven
through ./bench's socket, everything removed afterwards.

- picked in window 2, the pin awake in window 1 comes over: the same view,
  nothing loaded again, and window 1's pin asleep, saying where it went
  over the picture of it; the pins as they were in both;
- taken to another page of its site in window 2, picked back in window 1,
  it comes back on that page;
- put to sleep where it is, picked in the other window, it wakes on the
  page it was on there, not the one this window last had;
- the window holding the page closed, the page goes on in the other;
- kept in every space, with a window on a space of its own sign-ins: that
  window's pin keeps a page of its own, and the other window's stays put.
"""
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("live-pins")


def state(n):
    return sv.cmd({"do": "split", "action": "state", "window": n})


def pin(n):
    return next((x for x in state(n)["tabs"] if x.get("pinned")), None)


def pid(n):
    found = pin(n)
    return found and found["id"]


def pins(n):
    return sum(1 for x in state(n)["tabs"] if x.get("pinned"))


def held(n):
    """The value the page was given, or None once it has loaded again."""
    return sv.cmd({"do": "eval", "id": pid(n), "js": "window.held || null", "window": n}).get("value")


def loaded(n, path):
    """Its page on `path` and done loading, so a value given to it now
    stays (a page just woken is on about:blank for a moment)."""
    js = "location.pathname + ' ' + document.readyState"
    return sv.cmd({"do": "eval", "id": pid(n), "js": js, "window": n}).get("value") == f"{path} complete"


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
        sv.setup(spaces=True); sv.launch()
        a = sv.page("a"); b = sv.page("b")
        sv.cmd({"do": "pin", "id": a}); time.sleep(0.8)
        sv.cmd({"do": "windows", "action": "new"}); time.sleep(1.5)
        sv.cmd({"do": "settings", "set": "tabs.mirror", "value": True})
        v = sv.cmd({"do": "settings", "set": "tabs.livePages", "value": True})["values"]
        t.ok("switched on", v.get("tabs.livePages") is True, v.get("tabs.livePages"))
        t.ok("window 2 has the pin", settled(lambda: pin(2) is not None), state(2)["tabs"])

        sv.sp("select", id=pid(1))
        t.ok("the pin awake in 1", settled(lambda: (pin(1) or {}).get("built") and loaded(1, "/a")), pin(1))
        sv.cmd({"do": "eval", "id": pid(1), "js": "window.held = 'kept'"})
        view = pin(1)["web"]

        sv.sp("select", id=pid(2), window=2)
        t.ok("picked in 2: on screen in 2", settled(lambda: (pin(2) or {}).get("built")), pin(2))
        t.ok("…the same view", (pin(2) or {}).get("web") == view, (view, pin(2)))
        t.ok("…nothing loaded again", held(2) == "kept", held(2))
        t.ok("…asleep in 1", not (pin(1) or {}).get("built"), pin(1))
        t.ok("…window 1 says where it went", (pin(1) or {}).get("away") is True, pin(1))
        t.ok("…over the picture of it", settled(lambda: (pin(1) or {}).get("covered")), pin(1))
        t.ok("…window 2 doesn't", (pin(2) or {}).get("away") is False, pin(2))
        t.ok("…one pin in each, as before", pins(1) == 1 and pins(2) == 1, (pins(1), pins(2)))

        # Elsewhere on its site in 2, then picked in 1: there, on that page.
        sv.cmd({"do": "eval", "id": pid(2), "js": f"location.href = '{sv.BASE}/c'", "window": 2})
        t.ok("in 2, on to /c", settled(lambda: loaded(2, "/c")), pin(2))
        sv.cmd({"do": "eval", "id": pid(2), "js": "window.held = 'on c'", "window": 2})
        sv.sp("select", id=pid(1))
        t.ok("picked back in 1: the same view", settled(lambda: (pin(1) or {}).get("web") == view), pin(1))
        t.ok("…on /c, nothing loaded again", (pin(1) or {}).get("url") == f"{sv.BASE}/c" and held(1) == "on c",
             (pin(1), held(1)))
        t.ok("…window 2 says where it went", (pin(2) or {}).get("away") is True, pin(2))

        # Put to sleep in 1, out of sight: picked in 2, it wakes on /c, where
        # 1 left it, not where 2's sleeping pin last was.
        sv.sp("select", id=b)
        slept = sv.cmd({"do": "sleep", "id": pid(1), "hand": True})
        t.ok("asleep in 1 now", slept.get("asleep") is True, slept)
        sv.sp("select", id=pid(2), window=2)
        t.ok("picked in 2: woken there", settled(lambda: (pin(2) or {}).get("built")), pin(2))
        t.ok("…on /c, where 1 left it", settled(lambda: (pin(2) or {}).get("url") == f"{sv.BASE}/c"), pin(2))
        t.ok("…no longer saying it's elsewhere", (pin(2) or {}).get("away") is False, pin(2))

        # The window holding the page closed: it goes on in window 1.
        live = pin(2)["web"]
        t.ok("…its page loaded", settled(lambda: loaded(2, "/c")), pin(2))
        sv.cmd({"do": "eval", "id": pid(2), "js": "window.held = 'kept'", "window": 2})
        sv.cmd({"do": "windows", "action": "close", "n": 2}); time.sleep(2)
        t.ok("window 2 closed", len(sv.cmd({"do": "windows"})["windows"]) == 1, sv.cmd({"do": "windows"}))
        sv.sp("select", id=pid(1))
        t.ok("…the pin's page in 1: the same view", settled(lambda: (pin(1) or {}).get("web") == live), (live, pin(1)))
        t.ok("…nothing loaded again", held(1) == "kept", held(1))
        t.ok("…no longer saying it's elsewhere", (pin(1) or {}).get("away") is False, pin(1))

        # Kept in every space, a window on a space with sign-ins of its own:
        # the page stays where it is, and that window's pin has its own.
        sv.cmd({"do": "pin", "id": pid(1), "everywhere": True}); time.sleep(0.5)
        sv.cmd({"do": "windows", "action": "new"}); time.sleep(1.5)
        sv.cmd({"do": "space", "action": "new", "name": "Separate", "fresh": True, "window": 2}); time.sleep(1.5)
        t.ok("window 2 on a space of its own", state(1)["spaceID"] != state(2)["spaceID"], (state(1)["spaceID"], state(2)["spaceID"]))
        t.ok("…with the pin", settled(lambda: pin(2) is not None), state(2)["tabs"])
        mine = pin(1)["web"]
        sv.sp("select", id=pid(2), window=2)
        t.ok("picked there: a page of its own", settled(lambda: (pin(2) or {}).get("built")), pin(2))
        t.ok("…not window 1's", (pin(2) or {}).get("web") != mine, (mine, pin(2)))
        t.ok("…window 1's still there", (pin(1) or {}).get("web") == mine and (pin(1) or {}).get("away") is False, pin(1))
    finally:
        t.done(); sv.finish()
    sys.exit(1 if t.failed else 0)


if __name__ == "__main__":
    main()
