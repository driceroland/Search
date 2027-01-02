#!/usr/bin/env python3
"""The window's buttons kept at the top left (idea 1736), in a hidden probe.

Build first (`./build.sh`), then `python3 Tests/lights_at_left.py`. With the
address bar above the page, in every layout the row can have: the switch off,
the buttons go with the column as they always did (the control); on, they
stand where a column on the left has them, with the column hidden or on the
right, and back in the column's corner when it comes back. The address and
its doors start clear of them. LIGHTS_SHOTS=<folder> keeps a picture of each.
The slide of a hidden column coming out is checked by eye.
"""
import os, subprocess, sys, time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("lights-left")
SHOTS = os.environ.get("LIGHTS_SHOTS")


def probe(): return sv.cmd({"do": "probe"})


def shot(name):
    if SHOTS: sv.cmd({"do": "picture", "path": f"{SHOTS}/{name}.png"})


def main():
    t = sv.T()
    try:
        for cards in (True, False):
            for icons in (False, True):
                for right in (False, True):
                    for on in (False, True):
                        label = f"{'card' if cards else 'edge to edge'}, {'icons' if icons else 'titles'}, {'right' if right else 'left'}, switch {'on' if on else 'off'}"
                        sv.setup(sidebar=True, **{"address.shown": True, "address.lights": on, "layout.cards": cards, "sidebar.icons": icons})
                        for k, v in {"address.place": "page", "sidebar.position": "right" if right else "left"}.items():
                            subprocess.run(["defaults", "write", sv.SUITE, k, "-string", v])
                        sv.launch(); sv.page("a"); time.sleep(1)
                        out = probe()
                        slug = label.replace(", ", "-").replace(" ", "_")
                        shot(slug + "-out")
                        corner = [[19, 26], [42, 26], [65, 26]]
                        near = lambda row: len(row) == 3 and abs(row[0][0] - 19) <= 1 and len({y for _, y in row}) == 1 and abs(row[0][1] - 26) <= 1
                        if right and on:
                            t.ok(f"{label}: at the top left", near(out["lights"]) and not out["lightsHidden"], out["lights"])
                        elif right:
                            t.ok(f"{label}: with the column", out["lights"][0][0] > 200, out["lights"])
                        elif not icons:
                            t.ok(f"{label}: in the column's corner", near(out["lights"]), (out["lights"], corner))
                        sv.cmd({"do": "ui", "folded": True}); time.sleep(1.5)
                        away = probe()
                        shot(slug + "-folded")
                        t.ok(f"{label}: folded", away["folded"] is True, away["folded"])
                        t.ok(f"{label}: hidden column, buttons {'there' if on else 'gone with it'}",
                             away["lightsHidden"] is (not on) and (not on or near(away["lights"])), (away["lightsHidden"], away["lights"]))
                        sv.cmd({"do": "ui", "folded": False}); time.sleep(1.5)
                        back = probe()
                        t.ok(f"{label}: the column back, as it was",
                             back["lights"] == out["lights"] and not back["lightsHidden"], (back["lights"], out["lights"]))
                        sv.quit()
    finally:
        t.done(); sv.finish()
    sys.exit(1 if t.failed else 0)


if __name__ == "__main__":
    main()
