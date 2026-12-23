#!/usr/bin/env python3
"""Your own sites in View › Side Panel (#2681), in a hidden probe.

Build first (`./build.sh`), then `python3 Tests/side_panel_own_sites.py`. It
uses the split suite's harness in a world of its own (side-panel-own-sites):
started hidden, no window shown, everything removed afterwards. The menu is
read through the bench's `menus`, which lists submenus as "View › Side Panel";
Keep and Remove go through the bench's `sidepanel` keep and remove, as the
menu items call them.

Nothing is in the list until you keep a page; a page kept shows under the
offered sites and opens in the panel; it stays after a relaunch; a site
already there, offered or yours, or a private tab, can't be kept; Remove
shows while yours is in the panel and takes it out.
"""
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("side-panel-own-sites")
t = sv.T()

OFFERED = ["Claude", "ChatGPT", "Gemini", "Perplexity"]


def panel(action="state", **f): return sv.cmd({"do": "sidepanel", "action": action, **f})
def menu(): return sv.cmd({"do": "menus"})["menus"].get("View › Side Panel", [])


try:
    sv.setup(sidebar=True, **{"panel.sites": True}); sv.launch()
    before = menu()
    t.ok("the menu as it was: the offered sites, This Page and Keep", all(n in before for n in OFFERED)
         and "This Page" in before and "Keep This Page in Side Panel" in before, before)
    t.ok("none of yours until you keep one", before.index("This Page") == len(OFFERED) + 1, before)

    page = f"{sv.BASE}/own"
    sv.page("own"); time.sleep(1)
    kept = panel("keep")
    t.ok("Keep This Page adds the page you're on", [s["url"] for s in kept["own"]] == [page], kept)
    name = kept["own"][0]["name"] if kept["own"] else ""
    after = menu()
    t.ok("yours shows under the offered sites", name in after and after.index(name) > after.index("Perplexity")
         and after.index(name) < after.index("This Page"), after)
    again = panel("keep")
    t.ok("a site already there isn't kept twice", len(again["own"]) == 1 and not again["canKeep"], again)

    panel("site", url=page); time.sleep(2)
    st = panel()
    t.ok("it opens in the side panel", st["content"].get("kind") == "site" and st["page"].startswith(page), st)
    t.ok("Remove shows while yours is in the panel", f"Remove {name} from Side Panel" in menu(), menu())

    # A relaunch keeps it.
    sv.quit(); sv.launch()
    t.ok("yours is still there after a relaunch", name in menu(), menu())

    panel("site", url=page); time.sleep(2)
    gone = panel("remove")
    t.ok("Remove takes it out", gone["own"] == [], gone)
    # (The first item reads Close Side Panel now: the panel is open.)
    t.ok("and the menu is as it was", menu()[1:] == before[1:], menu())

    # An offered site, in a tab, is already in the menu.
    sv.cmd({"do": "open", "url": "https://claude.ai/new"}); time.sleep(1)
    t.ok("an offered site can't be kept again", not panel("keep")["canKeep"], panel("keep"))
finally:
    sv.finish()
    t.done()
    sys.exit(1 if t.failed else 0)
