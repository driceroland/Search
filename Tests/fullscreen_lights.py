#!/usr/bin/env python3
"""The window's buttons beside the tabs in full screen, in a hidden probe.

Build first (`./build.sh`), then `python3 Tests/fullscreen_lights.py`.
Nothing goes full screen: the window is told it is in full screen (bench
`ui fullscreen`), and Search's own buttons (FullScreenLights) are asked of
the window (bench `probe`, "ownLights"). In the column with titles, the
column of icons and the tabs across the top: with Settings › Window buttons
beside the tabs in full screen off, there are none (the control); on, there
are three, close and zoom taking a click and minimize not, exactly where
macOS's stand with the window out of full screen, and none while the menu
bar's reveal is down, macOS's own coming down with it (#2135). Out of full
screen there are none again. How they look and that a click closes the window or leaves full
screen is checked by hand on a release candidate (idea 1679).
"""
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("full-lights")
REVEAL = 60
LAYOUTS = [
    ("column", {"sidebar": True}),
    ("icons only", {"sidebar": True, "sidebar.icons": True}),
    ("tabs on top", {"sidebar": False}),
]


def own():
    return sv.cmd({"do": "probe"}).get("ownLights", [])


def main():
    t = sv.T()
    try:
        for name, layout in LAYOUTS:
            for on in (False, True):
                label = f"{name}, switch {'on' if on else 'off'}"
                sv.setup(**layout, **{"window.lightsFullScreen": on})
                sv.launch()
                sv.page("a"); time.sleep(0.8)
                theirs = sv.cmd({"do": "probe"})["lights"]
                t.ok(f"{label}: out of full screen, none of Search's own", own() == [], own())
                sv.cmd({"do": "ui", "fullscreen": True}); time.sleep(1)
                rows = own()
                if not on:
                    t.ok(f"{label}: in full screen, none of Search's own", rows == [], rows)
                else:
                    t.ok(f"{label}: in full screen, one row of three", len(rows) == 1 and len(rows[0]) == 3, rows)
                    row = rows[0] if rows else []
                    where = [[b["x"], b["y"]] for b in row]
                    t.ok(f"{label}: where macOS's stand out of full screen", where == theirs, (where, theirs))
                    t.ok(f"{label}: close and zoom take a click, minimize doesn't",
                         [b["enabled"] for b in row] == [True, False, True], row)
                    sv.cmd({"do": "ui", "reveal": float(REVEAL)}); time.sleep(1.2)
                    t.ok(f"{label}: none of Search's own with the menu bar down, macOS's come with it",
                         own() == [], own())
                    sv.cmd({"do": "ui", "reveal": 0.0}); time.sleep(0.8)
                    t.ok(f"{label}: back with the menu bar away", len(own()) == 1, own())
                sv.cmd({"do": "ui", "fullscreen": False}); time.sleep(1)
                t.ok(f"{label}: out of full screen again, none of Search's own", own() == [], own())
                sv.quit()
    finally:
        t.done(); sv.finish()
    sys.exit(1 if t.failed else 0)


if __name__ == "__main__":
    main()
