#!/usr/bin/env python3
"""A mouse's sideways wheel over the column: one turn brings one space, in
the way it was turned, whether a notch or a driver's smoothed run of points
(MX Master's thumb wheel).
Build first (`./build.sh`), then `python3 Tests/space_wheel_run.py`. It uses
the split suite's harness: started hidden in a world of its own, no window
shown or brought forward, everything removed afterwards.

A spin of the wheel used to bring one space and then wait for the wheel to
have rested 0.3 s, every notch in between restarting the wait: turned
steadily, the wheel brought a space now and then, wherever it paused. A
wheel smoothed by its driver (steps in points, no phase) brought none.
"""
import json
import os
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("space-wheel")
t = sv.T()
IDS = [sv.FIRST_SPACE.upper()] + [f"5E4C0000-0000-4000-8000-0000000000D{k}" for k in range(1, 5)]
NAMES = ["One", "Two", "Three", "Four", "Five"]


def where():
    st = sv.cmd({"do": "space"})
    return NAMES.index(st["current"])


def notches(**f):
    r = sv.cmd({"do": "spacenotch", **f})
    time.sleep(0.6)
    return r


try:
    sv.setup(sidebar=True, spaces=True)
    os.makedirs(sv.SUPPORT, exist_ok=True)
    json.dump([{"id": x, "name": n, "colour": 0, "sharesSignIns": True} for x, n in zip(IDS, NAMES)],
              open(f"{sv.SUPPORT}/spaces.json", "w"))
    for k in range(len(IDS)):
        f = "session.json" if k == 0 else f"session-{IDS[k]}.json"
        tabs = [{"url": f"{sv.BASE}/s{k}-{i}", "title": f"s{k} {i}"} for i in range(3)]
        json.dump({"tabs": tabs, "active": 0}, open(f"{sv.SUPPORT}/{f}", "w"))
    sv.launch()
    sv.cmd({"do": "resize", "width": 1100, "height": 820, "steps": 1})
    time.sleep(1.5)
    t.ok("starts on the first space", where() == 0, where())

    r = notches(dx=1, count=3, every=0.1)
    t.ok("three notches 0.1 s apart (one turn): one space on", where() == 1, (where(), r))
    r = notches(dx=1, count=1)
    t.ok("another notch after the wheel rests: the next space on", where() == 2, (where(), r))
    r = notches(dx=-1, count=2, every=0.15)
    t.ok("two notches 0.15 s apart (one turn): one space back", where() == 1, (where(), r))
    r = notches(dx=3, count=2, every=0.12)
    t.ok("two quick (accelerated, 3-line) notches in one turn: one space, not six", where() == 2, (where(), r))
    r = notches(dx=1, count=3, every=0.2)
    t.ok("a slowly turned wheel, 0.2 s apart and never resting: still one space", where() == 3, (where(), r))
    # A notch smoothed by the driver: 36 points in six steps, no phase,
    # brings one space.
    r = notches(dx=1, count=6, every=0.008, points=6)
    t.ok("a smoothed notch (six 6-point steps, no phase): one space on", where() == 4, (where(), r))
    # One long smoothed swipe: still one space, not one every 30 points.
    r = notches(dx=-1, count=18, every=0.008, points=6)
    t.ok("one long smoothed swipe: one space back, not three", where() == 3, (where(), r))
    # A slow smoothed run, never resting between events: one space.
    r = notches(dx=-1, count=5, every=0.15, points=8)
    t.ok("a slow smoothed turn (5 steps, 0.15 s apart): one space back", where() == 2, (where(), r))
    # Each notch after the wheel rests is its own turn.
    r = notches(dx=-1, count=6, every=0.008, points=6)
    t.ok("a smoothed notch after it rests: one space back", where() == 1, (where(), r))
    r = notches(dx=-1, count=6, every=0.008, points=6)
    t.ok("another smoothed notch: one more space back", where() == 0, (where(), r))
    # A free-spinning notched wheel flicked: one turn, one space.
    r = notches(dx=1, count=20, every=0.01)
    t.ok("a flicked free wheel (20 notches, no pause): one space on", where() == 1, (where(), r))
    r = notches(dx=-1, count=1)
    t.ok("a single notch after it rests: one space back", where() == 0, (where(), r))
    # A tablet pen's pan (Wacom, Pan/Scroll, idea 1391): the page carried left
    # (dx below zero) brings the next space, the way the page moves, natural
    # scrolling on or off; a whole drag is one space.
    r = notches(dx=-1, count=20, every=0.016, pen=True)
    t.ok("a pen's pan carrying the page left: one space on", where() == 1, (where(), r))
    r = notches(dx=-1, count=20, every=0.016, pen=True, inverted=True)
    t.ok("the same, natural scrolling on: one more", where() == 2, (where(), r))
    r = notches(dx=1, count=20, every=0.016, points=4, pen=True, inverted=True)
    t.ok("a pen's pan in points carrying the page right: one space back", where() == 1, (where(), r))
    r = notches(dx=1, count=1)
    t.ok("a mouse's notch after it still goes as before", where() == 2, (where(), r))
finally:
    t.done()
    sv.finish()
