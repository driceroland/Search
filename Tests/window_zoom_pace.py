#!/usr/bin/env python3
"""The window zooms or grows into full screen without measuring the whole
browser at every step, in a hidden probe.

Build first (`./build.sh`), then `python3 Tests/window_zoom_pace.py`. It
uses the split suite's harness: started hidden in a world of its own,
everything removed afterwards, no window ever on screen.

SwiftUI's window holds the browser in a slot of its own (SceneRoot.Slot).
Telling SwiftUI nothing of its size, the slot was measured by its fitting
size at each step of a resize: AppKit filled a layout engine with every
view of the browser, the more tabs the more of them, and the window lagged
as it zoomed or grew into full screen. Here the window grows and shrinks a
step a display frame, as Search's own zoom into full screen moves it, with
forty tabs; the slot must never be measured so, and each step's time is
shown.
"""
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("window-zoom-pace")
t = sv.T()

SMALL, BIG = [900, 600], [1700, 1050]


def zoom(to):
    return sv.cmd({"do": "paceframes", "kind": "zoom", "to": to, "steps": 30, "tail": 0.3})


def main():
    try:
        sv.setup(sidebar=True); sv.launch()
        for i in range(40): sv.page(f"p{i}")
        sv.cmd({"do": "windows", "action": "frame", "n": 1, "frame": [100, 100] + SMALL}); time.sleep(1.0)
        steps = []
        for to in [BIG, SMALL, BIG, SMALL]:
            r = zoom(to)
            word = "grows" if to == BIG else "shrinks"
            t.ok(f"the window {word} to {to[0]}×{to[1]}", [round(x) for x in r["size"]] == to, r["size"])
            t.ok(f"and as it {word}, the browser inside is never measured whole", r["slotMeasured"] == 0, r["slotMeasured"])
            steps.append(r["stepMedianMs"])
        print(f"  a step's time, median of each zoom: {steps} ms")
    finally:
        t.done(); sv.finish()
    sys.exit(1 if t.failed else 0)


if __name__ == "__main__":
    main()
