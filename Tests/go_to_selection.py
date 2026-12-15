#!/usr/bin/env python3
"""Go to a selected address, in the page's right-click menu: words selected
that are an address, or have one in them, give Go to … above Search with,
and choosing it opens the address in a new tab. Words with no address, or
the switch off (Settings › In the right-click menu), give no such item.

Build first (`./build.sh`), then `python3 Tests/go_to_selection.py`. It uses
the split suite's harness: started hidden in a world of its own, no window
shown, everything removed afterwards.
"""
import json
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("go-to-selection")
t = sv.T()
HOST = sv.BASE.split("://", 1)[1]


def select(tab, text, linked):
    """Text on the page, selected, and where to right-click on it."""
    content = '<span id=s></span>'
    if linked:
        content = f'<a href="/elsewhere">{content}</a>'
    return sv.ev(tab, f"""(function () {{
      document.body.innerHTML = '<p style="font-size:40px;margin:20px">{content}</p>';
      var s = document.getElementById('s'); s.textContent = {json.dumps(text)};
      var r = document.createRange(); r.selectNodeContents(s);
      var sel = getSelection(); sel.removeAllRanges(); sel.addRange(r);
      var b = s.getBoundingClientRect(); return [b.left + 10, b.top + b.height / 2]; }})()""")


def menu(tab, text, pick="none", linked=False):
    x, y = select(tab, text, linked); time.sleep(0.3)
    return sv.cmd({"do": "linkmenu", "id": tab, "x": x, "y": y, "pick": pick})


def go_items(items):
    return [i for i in items if i.startswith("Go to ")]


try:
    sv.setup(sidebar=True)
    sv.launch()
    a = sv.page("one"); time.sleep(1.5)

    items = menu(a, f"{HOST}/two").get("menu", [])
    t.ok("an address: Go to it", f"Go to {HOST}/two" in items, items)
    search = next((i for i, x in enumerate(items) if x.startswith("Search")), None)
    t.ok("…above Search with", search is not None and items.index(f"Go to {HOST}/two") == search - 1, items)

    items = menu(a, f"The page is at {HOST}/two, have a look.").get("menu", [])
    t.ok("one address among words: Go to it", f"Go to {HOST}/two" in items, items)

    items = menu(a, "hello world").get("menu", [])
    t.ok("no address: no Go to", not go_items(items), items)

    items = menu(a, f"{HOST}/one and {HOST}/two").get("menu", [])
    t.ok("two addresses: no Go to", not go_items(items), items)

    items = menu(a, f"{HOST}/two", linked=True).get("menu", [])
    t.ok("a link to /elsewhere: Go to the selected address alongside Copy Link",
         go_items(items) == [f"Go to {HOST}/two"] and "Copy Link" in items, items)

    r = menu(a, f"{HOST}/two", pick=f"Go to {HOST}/two"); time.sleep(1.0)
    urls = r.get("urls", [])
    t.ok("chosen: a tab at the address", f"{sv.BASE}/two" in urls, urls)
    t.ok("…in front", r.get("active") != "" and urls.count(f"{sv.BASE}/two") == 1, r.get("active"))
    sv.finish()

    sv.setup(sidebar=True, **{"menu.goToSelection": False})
    sv.launch()
    a = sv.page("one"); time.sleep(1.5)
    items = menu(a, f"{HOST}/two").get("menu", [])
    t.ok("off: no Go to", not go_items(items), items)
finally:
    sv.finish()
    t.done()
    sys.exit(1 if t.failed else 0)
