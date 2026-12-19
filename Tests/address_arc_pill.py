#!/usr/bin/env python3
"""Show only the site as Arc's pill in the column, with the column's Arc
look on (#2578), in a hidden probe.

Build first (`./build.sh`), then `python3 Tests/address_arc_pill.py`. It uses
the split suite's harness in a world of its own (address-arc-pill): started
hidden, no window shown, everything removed afterwards. The line is read
through the bench's `columnscroll`: how it drew the site (full, centred or
pill), and where the words sit in the line.

The pill puts the site at the line's start, where Show only the site alone
centres it; with either switch off, or for an empty tab, nothing changes.
"""
import subprocess
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("address-arc-pill")
t = sv.T()


def drawn():
    time.sleep(0.8)
    return sv.cmd({"do": "columnscroll"}).get("address")


def start(site_only, arc):
    sv.quit()
    sv.setup(**{"sidebar": True, "address.shown": True, "address.siteOnly": site_only, "sidebar.arc": arc})
    subprocess.run(["defaults", "write", sv.SUITE, "address.place", "-string", "side"])
    sv.launch()


def middle(a): return abs(sum(a["label"]) / 2 - sum(a["line"]) / 2) <= 2
def at_start(a): return a["label"][0] - a["line"][0] <= 14


def case(site_only, arc, want):
    start(site_only, arc)
    name = f"site only {'on' if site_only else 'off'}, Arc look {'on' if arc else 'off'}"
    sv.page("site")
    a = drawn()
    t.ok(f"{name}: a page's line is drawn {want}", a is not None and a.get("look") == want, a)
    if a is None: return
    t.ok(f"{name}: the words whole, inside the line",
         a["label"][1] - a["label"][0] >= a["wants"] - 1 and a["label"][0] >= a["line"][0] - 0.5
         and a["label"][1] <= a["line"][1] + 0.5, a)
    if want == "pill":
        t.ok(f"{name}: the site at the line's start", at_start(a) and not middle(a), a)
        # An empty tab has no site to show: the line it had.
        sv.sp("newTab")
        e = drawn()
        t.ok(f"{name}: an empty tab's line is not the pill", e is not None and e.get("look") == "centred", e)
    if want == "centred":
        t.ok(f"{name}: the site in the line's middle", middle(a), a)


try:
    case(True, True, "pill")
    case(True, False, "centred")
    case(False, True, "full")
finally:
    sv.quit()
t.done(); sv.finish()
sys.exit(1 if t.failed else 0)
