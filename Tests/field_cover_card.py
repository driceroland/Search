#!/usr/bin/env python3
"""⌘T's floating field over a page keeps the page's card round, in a hidden
probe.

Build first (`./build.sh`), then `python3 Tests/field_cover_card.py`. A world
of its own (split_view.py's harness), started hidden, nothing shown. With the
page as a card, the field raised over a page dims it with a cover drawn over
the page's pane. The cover was square, so in the four slivers outside the
card's round corners it lay over the window's ground: the card's corners
went square while the field was up. Now the cover is cut as the page is, and
those slivers stay the window's ground. Checked alone and as a pair in Split
View, with Glass (Frosted) on, as reported, and off.
"""
import struct
import subprocess
import sys
import tempfile
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("field-cover-card")
OUT = tempfile.mkdtemp(prefix="search-field-cover-")


def picture(name):
    path = f"{OUT}/{name}.png"
    sv.cmd({"do": "picture", "path": path, "page": False})
    bmp = path + ".bmp"
    subprocess.run(["sips", "-s", "format", "bmp", path, "--out", bmp], capture_output=True)
    return open(bmp, "rb").read()


def pixel(data, x, y):
    """The colour at x, y, pixels from the picture's top left, of a BMP
    sips makes (32-bit BGRA, rows bottom first unless its height is negative)."""
    offset = struct.unpack_from("<I", data, 10)[0]
    width, height = struct.unpack_from("<ii", data, 18)
    bpp = struct.unpack_from("<H", data, 28)[0] // 8
    row = (width * bpp + 3) & ~3
    stored = abs(height) - 1 - y if height > 0 else y
    at = offset + row * stored + x * bpp
    b, g, r = data[at:at + 3]
    return r, g, b


def width(data):
    return struct.unpack_from("<i", data, 18)[0]


def near(a, b, by=6):
    return max(abs(p - q) for p, q in zip(a, b)) <= by


def check(t, kind, split, glass):
    sv.setup(sidebar=True, **{"layout.cards": True, "sidebar.hides": True, "newtab.floating": True,
                              "window.glass": glass, "privacy.httpsFirst": False})
    if glass:
        subprocess.run(["defaults", "write", sv.SUITE, "window.glass.style", "frosted"])
    sv.launch()
    sv.cmd({"do": "window"})
    sv.cmd({"do": "resize", "width": 1200, "height": 760, "steps": 1})
    # Dark: the cover is the window's ground over a white page, which in a
    # light window it would match.
    sv.cmd({"do": "ui", "look": "dark"})
    a = sv.page("a")
    if split:
        b = sv.page("b")
        sv.sp("pair", id=b, **{"with": a}, side="right"); time.sleep(0.8)
    sv.sp("focus", id=a); time.sleep(1.2)
    frame = sv.frames(sv.sp("state"))[a]
    x, y = frame["x"], frame["y"]

    # Painted as it would be on screen, from a window off every screen.
    sv.cmd({"do": "pages", "on": True}); time.sleep(1)
    before = picture(f"{kind}-page")
    sv.sp("launch"); time.sleep(1.2)
    after = picture(f"{kind}-field")
    sv.cmd({"do": "pages", "on": False})
    scale = width(after) / 1200

    # A point in the card's top-left corner, outside its round edge, and
    # one well inside the page.
    corner = (round((x + 1) * scale), round((y + 1) * scale))
    inside = (round((x + 40) * scale), round((y + 40) * scale))
    t.ok(f"{kind}: the field's cover is over the page",
         not near(pixel(before, *inside), pixel(after, *inside)), (pixel(before, *inside), pixel(after, *inside)))
    t.ok(f"{kind}: the card's corner is still the window's ground under the field",
         near(pixel(before, *corner), pixel(after, *corner)), (pixel(before, *corner), pixel(after, *corner)))


def main():
    t = sv.T()
    try:
        for split in (False, True):
            for glass in (False, True):
                kind = ("a pair" if split else "one page") + (", glass" if glass else "")
                check(t, kind, split, glass)
                sv.quit()
    finally:
        sv.finish()
    t.done()
    sys.exit(1 if t.failed else 0)


if __name__ == "__main__":
    main()
