#!/usr/bin/env python3
"""The welcome's finish (#2692), in a hidden probe.

Build first (`./build.sh`), then `python3 Tests/welcome_finish.py`. It uses
the split suite's harness in a world of its own (welcome-finish): started
hidden, no window shown, everything removed afterwards. The bench's `welcome`
says whether the welcome is up and how many have been made since launch, and
draws one page apart from the window as a picture.

Nothing of the welcome is made at a launch after it has been seen; it is made
once it's opened, and at a first launch; each of the four pages draws, light
and dark, at the window's smallest size and a usual one. With SHOTS=<folder>
the pictures are kept there.
"""
import os
import struct
import sys
import tempfile
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("welcome-finish")
t = sv.T()
PAGES = ["welcome", "bring", "hold", "links"]


def welcome(**f): return sv.cmd({"do": "welcome", **f})


def png_size(path):
    with open(path, "rb") as f:
        head = f.read(24)
    return struct.unpack(">II", head[16:24]) if head[:8] == b"\x89PNG\r\n\x1a\n" else (0, 0)


def colours(path):
    """How many different bytes the picture has: a blank one has a few."""
    return len(set(Path(path).read_bytes()[100:20000]))


keep = os.environ.get("SHOTS")
folder = Path(keep) if keep else Path(tempfile.mkdtemp(prefix="welcome-finish-"))
folder.mkdir(parents=True, exist_ok=True)

try:
    sv.setup(); sv.launch()
    seen = welcome()
    t.ok("seen before: no welcome made at launch", seen == {"welcome": False, "shown": 0}, seen)

    sv.cmd({"do": "ui", "welcome": True}); time.sleep(1)
    up = welcome()
    t.ok("opened, it is made once", up == {"welcome": True, "shown": 1}, up)
    sv.cmd({"do": "ui", "welcome": False}); time.sleep(0.5)

    for i, name in enumerate(PAGES):
        for dark in (False, True):
            for w, h in ((900, 640), (640, 420)):
                path = folder / f"{i + 1}-{name}{'-dark' if dark else ''}-{w}x{h}.png"
                out = welcome(path=str(path), page=i, dark=dark, width=w, height=h)
                ok = "saved" in out and path.exists() and png_size(path)[0] >= w and colours(path) > 40
                t.ok(f"{name}{' dark' if dark else ''} draws at {w}×{h}", ok, out)
                t.ok(f"  and fits in it", out.get("size") == [w, h], out)
    sv.quit()

    # A first launch: the welcome is up, made once.
    sv.setup(welcomed=False); sv.launch()
    first = welcome()
    t.ok("a first launch shows it, made once", first == {"welcome": True, "shown": 1}, first)
finally:
    sv.finish()
    if keep: print(f"pictures in {folder}")
    t.done()
    sys.exit(1 if t.failed else 0)
