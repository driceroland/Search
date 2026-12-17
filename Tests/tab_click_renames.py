#!/usr/bin/env python3
"""Settings › Tabs › In the tab bar › "Double click to rename", in a hidden
probe.

Build first (`./build.sh debug`), then `python3 Tests/tab_click_renames.py`.
On: a double-click on the tab you're on opens its name to type over, no site
card; a click opens the address with its card once the double-click time is
out, or keeps the name with "Clicking the tab you're on keeps its name" on
too. Site Information… still opens the address with its card. Off: a click
opens the address at once, as before. In the column, across the top, and in
the column of icons, where there is no title and nothing renames.
"""
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("tab-click-renames")


def state():
    p = sv.cmd({"do": "probe"})
    return {"card": p["siteCard"], "editing": p["tabEditing"] != "", "renaming": p["tabRenaming"]}


def settled(want, within=3.0):
    """The state once `want` holds, or as it is after `within` seconds."""
    end = time.monotonic() + within
    while True:
        s = state()
        if want(s) or time.monotonic() > end:
            return s
        time.sleep(0.1)


def run(t, sidebar, renames, keeps=False, icons=False):
    sv.setup(**{"sidebar": sidebar, "sidebar.icons": icons, "address.shown": keeps,
                "tabs.clickKeepsName": keeps, "tabs.clickRenames": renames})
    sv.launch()
    sv.page("first")
    label = f"{'column' if sidebar else 'top row'}{' of icons' if icons else ''}, renames {'on' if renames else 'off'}, keeps name {'on' if keeps else 'off'}"
    sv.cmd({"do": "ui", "clicktab": 1})
    waiting = state()
    if renames and not icons:
        t.ok(f"{label}: a click waits out a double-click", not waiting["editing"], waiting)
        if keeps:
            time.sleep(0.9)
            click = state()
            t.ok(f"{label}: then keeps the name", not click["editing"], click)
        else:
            click = settled(lambda s: s["editing"] and s["card"])
            t.ok(f"{label}: then opens its address and card", click["editing"] and not click["renaming"] and click["card"], click)
    elif icons:
        time.sleep(0.9)
        click = state()
        t.ok(f"{label}: a click doesn't rename", not click["renaming"], click)
    else:
        t.ok(f"{label}: a click opens its address at once", waiting["editing"] and not waiting["renaming"], waiting)
    sv.cmd({"do": "ui", "finishedit": True}); time.sleep(0.5)
    sv.cmd({"do": "ui", "clicktab": 1}); sv.cmd({"do": "ui", "clicktab": 2})
    time.sleep(0.9)
    double = state()
    if renames and not icons:
        t.ok(f"{label}: a double-click renames, no card", double["editing"] and double["renaming"] and not double["card"], double)
    else:
        t.ok(f"{label}: a double-click doesn't rename", not double["renaming"], double)
    sv.cmd({"do": "ui", "finishedit": True}); time.sleep(0.5)
    if not icons:
        sv.cmd({"do": "ui", "siteinfo": True}); time.sleep(0.9)
        info = state()
        t.ok(f"{label}: Site Information… still shows the address and card", info["card"] and info["editing"] and not info["renaming"], info)
        sv.cmd({"do": "ui", "finishedit": True}); time.sleep(0.5)
    sv.quit()


def main():
    t = sv.T()
    try:
        run(t, True, True)
        run(t, False, True)
        run(t, True, True, keeps=True)
        run(t, True, False)
        run(t, True, True, icons=True)
    finally:
        sv.finish()
    t.done()
    sys.exit(1 if t.failed else 0)


if __name__ == "__main__":
    main()
