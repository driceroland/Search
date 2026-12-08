#!/usr/bin/env python3
"""Clearing history empties Recently Closed (#749), in a hidden probe.

Build first (`./build.sh`), then `python3 Tests/clear_recently_closed.py`. It
uses the split suite's harness: started hidden in a world of its own,
everything removed afterwards, no window ever on screen.

Clear History took the visits but left History › Recently Closed: the tabs
and windows closed before it still came back with ⇧⌘T. Now the tabs closed
in every window of the profile go with the history, and so do its closed
windows; ⇧⌘T brings back nothing cleared.
"""
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("clear-recently-closed")
t = sv.T()


def windows(): return sv.cmd({"do": "windows"})


def state(window=None):
    req = {"do": "split", "action": "state"}
    if window: req["window"] = window
    return sv.cmd(req)


def main():
    try:
        sv.setup(sidebar=True); sv.launch()
        a = sv.page("a"); b = sv.page("b"); sv.page("c")
        sv.sp("closeTab", id=b); time.sleep(0.4)
        s = state()
        t.ok("a closed tab is in Recently Closed", s["ghosts"] == 1, s["ghosts"])

        # A second window with a page, closed while the first stays open.
        sv.cmd({"do": "windows", "action": "new"}); time.sleep(1.0)
        n = len(windows()["windows"])
        sv.cmd({"do": "split", "action": "open", "url": f"{sv.BASE}/d", "window": n}); time.sleep(0.8)
        sv.cmd({"do": "windows", "action": "close", "n": n}); time.sleep(1.0)
        w = windows()
        t.ok("a closed window is kept for ⇧⌘T", w["closedWindows"], w["closedWindows"])
        t.ok("no window on screen", not any(x["shown"] for x in w["windows"]), w["windows"])

        sv.cmd({"do": "history", "clear": "all"}); time.sleep(0.4)
        s = state()
        w = windows()
        t.ok("clearing history empties the closed tabs", s["ghosts"] == 0, s["ghosts"])
        t.ok("and the closed windows", not w["closedWindows"], w["closedWindows"])

        before = [x["id"] for x in s["tabs"]]
        count = len(w["windows"])
        sv.sp("reopen"); time.sleep(0.8)
        s = state(); w = windows()
        t.ok("⇧⌘T brings back no tab", [x["id"] for x in s["tabs"]] == before, ([x["id"] for x in s["tabs"]], before))
        t.ok("and no window", len(w["windows"]) == count, (len(w["windows"]), count))

        # Closed after the clear: kept, and ⇧⌘T still works.
        sv.sp("closeTab", id=a); time.sleep(0.4)
        t.ok("a tab closed after the clear is kept", state()["ghosts"] == 1)
        sv.sp("reopen"); time.sleep(0.8)
        t.ok("and comes back with ⇧⌘T", any(x.endswith("/a") for x in windows()["windows"][0]["tabs"]), windows()["windows"][0]["tabs"])
    finally:
        t.done(); sv.finish()
    sys.exit(1 if t.failed else 0)


if __name__ == "__main__":
    main()
