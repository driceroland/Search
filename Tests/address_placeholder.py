#!/usr/bin/env python3
"""The address line's words stay inside it, in the column (#2339), in a
hidden probe.

Build first (`./build.sh`), then `python3 Tests/address_placeholder.py`. It
uses the split suite's harness: started hidden in a world of its own, no
window shown or brought forward, everything removed afterwards.

Always show the address bar on, in the Sidebar, on a new tab: "Search or
enter address" is drawn whole and inside the line, with Show only the site
on and, as the control, off. With it on, the words sit in the line's middle
(#2394), and a site's name is still drawn inside the line. Read
through the bench's `columnscroll`: the words as drawn, the line round them
and the width the words ask for, from the window's left.
"""
import subprocess
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("address-placeholder")

t = sv.T()


def drawn():
    time.sleep(0.8)
    return sv.cmd({"do": "columnscroll"}).get("address")


def start(site_only):
    sv.quit()
    sv.setup(**{"sidebar": True, "address.shown": True, "address.siteOnly": site_only})
    subprocess.run(["defaults", "write", sv.SUITE, "address.place", "-string", "side"])
    sv.launch()


def inside(name, a):
    t.ok(f"{name}: drawn", a is not None, a)
    if a is None: return
    (lo, hi), (left, right), wants = a["label"], a["line"], a["wants"]
    t.ok(f"{name}: starts inside the line", lo >= left - 0.5, a)
    t.ok(f"{name}: ends inside the line", hi <= right + 0.5, a)
    return a


def case(site_only):
    start(site_only)
    word = "site only" if site_only else "full address"
    sv.sp("newTab")
    a = inside(f"{word}, new tab", drawn())
    if a: t.ok(f"{word}, new tab: the words whole", a["label"][1] - a["label"][0] >= a["wants"] - 1, a)
    if a and site_only:
        # In the column the words sit in the line's middle, not leaning
        # towards the window's, which is off past the line's end (#2394).
        (lo, hi), (left, right) = a["label"], a["line"]
        t.ok(f"{word}, new tab: in the line's middle", abs((lo + hi) / 2 - (left + right) / 2) <= 2, a)
    if site_only:
        sv.page("site")
        inside(f"{word}, a page", drawn())


try:
    case(False)
    case(True)
finally:
    sv.quit()
t.done(); sv.finish()
