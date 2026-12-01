#!/usr/bin/env python3
"""Putting down the last open pin (#1480), in a hidden probe.

Build first (`./build.sh`), then `python3 Tests/close_blank_beside_pins.py`
from a worktree. Putting down the last open pin clears the selection.
With a pin still open, ⌘T then ⌘W returns to that pin.
"""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("close-blank-pins")


def active(st):
    return next((x for x in st["tabs"] if x["id"] == st["activeID"]), None)


def loose(st):
    return [x["id"] for x in st["tabs"] if x["id"] not in st["pins"]]


def main():
    t = sv.T()
    try:
        sv.setup(); sv.launch()
        a = sv.page("a")
        sv.cmd({"do": "pin", "id": a})
        for id in loose(sv.sp("state")):
            sv.sp("close", id=id)
        sv.cmd({"do": "select", "id": a})
        st = sv.sp("state")
        t.ok("one pin, on screen, nothing else", st["pins"] == [a] and loose(st) == [] and st["activeID"] == a, st)

        st = sv.sp("closeTab", id=a)
        t.ok("⌘W on the last pin leaves no selected tab", active(st) is None and not loose(st), st)
        a_now = next((x for x in st["tabs"] if x["id"] == a), {})
        t.ok("the pin stays down", a_now.get("asleep") is True, a_now)

        # A pin still open: ⌘T then ⌘W goes back to it, as before.
        sv.cmd({"do": "select", "id": a}); sv.sp("newTab")
        st = sv.sp("state"); fresh = st["activeID"]
        t.ok("⌘T over an open pin gives a new tab", fresh != a and active(st)["blank"], st)
        st = sv.sp("closeTab", id=fresh)
        t.ok("⌘W on it goes back to the open pin", st["activeID"] == a, st)
        t.ok("and the empty tab is gone", fresh not in [x["id"] for x in st["tabs"]], st["tabs"])
    finally:
        t.done(); sv.finish()
    sys.exit(1 if t.failed else 0)


if __name__ == "__main__":
    main()
