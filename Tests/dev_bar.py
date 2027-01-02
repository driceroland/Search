"""Developer Mode's bar carried to the page's other bottom corner (#2884,
DevMode.swift).

Build first (`./build.sh`), then `python3 Tests/dev_bar.py`. A hidden probe
of its own world; nothing is shown. SwiftUI takes no press in a hidden
window: the drag itself is DevModeTests'. With SHOTS=/a/folder, pictures of
the bar in each corner are left there.
"""
import os
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("dev-bar")
SHOTS = os.environ.get("SHOTS")


def left(id, **put): return sv.cmd({"do": "devmode", "id": id, **put})["left"]


def pane(id): return sv.frames(sv.sp("state"))[id]


def picture(name):
    if SHOTS:
        sv.cmd({"do": "layershot", "path": f"{SHOTS}/{name}", "wide": True, "stage": True, "frames": 1})


def main():
    t = sv.T()
    try:
        sv.setup(**{"developer.local": True})
        sv.launch()
        a = sv.page("one")
        f = pane(a)
        t.ok("starts on the right", left(a) is False)
        picture("right")

        t.ok("moved to the left", left(a, left=True) is True)
        time.sleep(0.6)
        picture("left")

        # The page under the bar's layer still has the pointer.
        sv.ev(a, "window.hits = 0; document.addEventListener('mousedown', () => hits++); 0")
        for x in (0.25, 0.5, 0.75):
            sv.sp("mouse", points=[[f["x"] + f["width"] * x, f["y"] + f["height"] / 2]] * 2, to="view")
        time.sleep(0.4)
        t.ok("the page beside the bar is clicked as before", sv.ev(a, "hits") == 3, sv.ev(a, "hits"))

        b = sv.page("two")
        sv.sp("pair", id=a, **{"with": b})
        time.sleep(0.8)
        both = sv.frames(sv.sp("state"))
        t.ok("two pages up", a in both and b in both, both)
        picture("split-left")
        sv.quit()
        sv.launch()
        c = sv.page("three")
        t.ok("kept through a relaunch", left(c) is True)
    finally:
        sv.finish()
    t.done()
    return t.failed


if __name__ == "__main__":
    sys.exit(1 if main() else 0)
