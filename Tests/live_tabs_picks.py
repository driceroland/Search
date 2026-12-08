#!/usr/bin/env python3
"""Move the page to the window you're using: what a pick brings with the
page, and what isn't a pick (Twins.takeLivePage), in a hidden probe with
two windows and Same tabs in every window on.

Build first (`./build.sh debug`), then `python3 Tests/live_tabs_picks.py`.
Same harness as live_tabs.py.

- a question a background page asked, held in the window it was in, comes
  with the page and is asked in the window it's picked in;
- the window holding a page closed, a question it was holding for it goes
  on with the page, still held, rather than answered no;
- a tab landed on that nobody picked (the neighbour of one closed) shows
  where its page is, rather than taking it from the other window; closing
  a tab every window lists leaves its neighbour's page where it is.
"""
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("live-tabs-picks")


def state(n):
    return sv.cmd({"do": "split", "action": "state", "window": n})


def tab(n, path):
    want = f"{sv.BASE}/{path}"
    return next((x for x in state(n)["tabs"] if x["url"] == want), None)


def tid(n, path):
    found = tab(n, path)
    return found and found["id"]


def held(n, path):
    """Questions window n is holding for the tab on `path`."""
    return state(n)["held"].get(tid(n, path), 0)


def asked():
    return sv.cmd({"do": "probe"})["dialogs"]


def loaded(n, path):
    js = "location.pathname + ' ' + document.readyState"
    return sv.cmd({"do": "eval", "id": tid(n, path), "js": js, "window": n}).get("value") == f"/{path} complete"


def settled(cond, within=6):
    end = time.time() + within
    while time.time() < end:
        if cond():
            return True
        time.sleep(0.3)
    return cond()


def pick(n, path):
    sv.sp("select", id=tid(n, path), window=n)


def main():
    t = sv.T()
    try:
        sv.setup(spaces=True); sv.launch()
        for name in "abc":
            sv.page(name)
        sv.cmd({"do": "windows", "action": "new"}); time.sleep(1.5)
        sv.cmd({"do": "settings", "set": "tabs.mirror", "value": True})
        sv.cmd({"do": "settings", "set": "tabs.livePages", "value": True})
        t.ok("window 2 lists c", settled(lambda: tab(2, "c") is not None), state(2)["tabs"])

        # A background page's alert, held in window 1, comes with the page.
        pick(1, "b")
        t.ok("b loaded in 1", settled(lambda: loaded(1, "b")), tab(1, "b"))
        pick(1, "a")
        before = len(asked())
        sv.cmd({"do": "eval", "id": tid(1, "b"), "js": "setTimeout(function () { alert('from b') }, 100); 0", "window": 1})
        t.ok("b's alert held in 1", settled(lambda: held(1, "b") == 1), state(1)["held"])
        t.ok("…not asked over a", len(asked()) == before, asked())
        pick(2, "b")
        t.ok("b picked in 2: its page there", settled(lambda: (tab(2, "b") or {}).get("built")), tab(2, "b"))
        t.ok("…its alert asked there", settled(lambda: len(asked()) == before + 1), asked())
        t.ok("…and nothing left held in 1", state(1)["held"] == {}, state(1)["held"])

        # Window 2 closing with b's page in the background, an alert held
        # for it: the alert stays held, with the page, in window 1.
        pick(2, "a")
        before = len(asked())
        sv.cmd({"do": "eval", "id": tid(2, "b"), "js": "setTimeout(function () { alert('again') }, 100); 0", "window": 2})
        t.ok("b's alert held in 2", settled(lambda: held(2, "b") == 1), state(2)["held"])
        view = tab(2, "b")["web"]
        sv.cmd({"do": "windows", "action": "close", "n": 2}); time.sleep(2)
        t.ok("window 2 closed", len(sv.cmd({"do": "windows"})["windows"]) == 1, sv.cmd({"do": "windows"}))
        t.ok("…b's page in 1", settled(lambda: (tab(1, "b") or {}).get("web") == view), (view, tab(1, "b")))
        t.ok("…its alert still held, not answered", held(1, "b") == 1 and len(asked()) == before,
             (state(1)["held"], asked()))
        pick(1, "b")
        t.ok("b picked in 1: its alert asked", settled(lambda: len(asked()) == before + 1), asked())

        # Landed on, not picked: c, the neighbour of a private tab closed in
        # 1 (a new tab goes at the end), has its page in 2, and it stays.
        sv.cmd({"do": "windows", "action": "new"}); time.sleep(1.5)
        t.ok("a second window again, listing c", settled(lambda: tab(2, "c") is not None), state(2)["tabs"])
        pick(2, "c")
        t.ok("c loaded in 2", settled(lambda: loaded(2, "c")), tab(2, "c"))
        pick(2, "a")
        view = tab(2, "c")["web"]
        pick(1, "b")
        shy = sv.sp("private", url=f"{sv.BASE}/p")
        time.sleep(1)
        p = next((x["id"] for x in state(1)["tabs"] if x["url"] == f"{sv.BASE}/p"), None)
        urls = [x["url"].rsplit("/", 1)[-1] for x in state(1)["tabs"]]
        t.ok("a private tab in 1, after c", p is not None and urls[-2:] == ["c", "p"], (shy, urls))
        sv.sp("close", id=p)
        t.ok("p closed: 1 lands on c", settled(lambda: state(1).get("activeID") == tid(1, "c")), state(1).get("activeID"))
        time.sleep(1)
        t.ok("…c's page still in 2", (tab(2, "c") or {}).get("web") == view and (tab(2, "c") or {}).get("away") is False,
             (view, tab(2, "c")))
        t.ok("…1 says where it is", (tab(1, "c") or {}).get("away") is True and not (tab(1, "c") or {}).get("built"),
             tab(1, "c"))
        pick(1, "c")
        t.ok("Bring here, a real pick: the page comes", settled(lambda: (tab(1, "c") or {}).get("web") == view), tab(1, "c"))

        # #2236 review: close b in 1, which closes it in 2 too, b in front in
        # 2 with its page in 1. Both land on their c, whose page is in 2 in
        # the background: it stays there, and 1 says so.
        pick(2, "c")
        t.ok("c back in 2", settled(lambda: (tab(2, "c") or {}).get("web") == view), tab(2, "c"))
        pick(2, "b")
        t.ok("b awake in 2", settled(lambda: (tab(2, "b") or {}).get("built")), tab(2, "b"))
        pick(1, "b")
        t.ok("b picked in 1: its page there", settled(lambda: (tab(1, "b") or {}).get("built")), tab(1, "b"))
        t.ok("…b in front in 2, saying so", (tab(2, "b") or {}).get("away") is True
             and state(2).get("activeID") == tid(2, "b"), (tab(2, "b"), state(2).get("activeID")))
        sv.sp("close", id=tid(1, "b"))
        t.ok("b closed in both", settled(lambda: tab(1, "b") is None and tab(2, "b") is None),
             ([x["url"] for x in state(1)["tabs"]], [x["url"] for x in state(2)["tabs"]]))
        t.ok("…each on its c", settled(lambda: state(1).get("activeID") == tid(1, "c")
                                       and state(2).get("activeID") == tid(2, "c")),
             (state(1).get("activeID"), state(2).get("activeID")))
        time.sleep(1)
        t.ok("…c's page in 2, where it was", (tab(2, "c") or {}).get("web") == view and (tab(2, "c") or {}).get("away") is False,
             (view, tab(2, "c")))
        t.ok("…1 says where it is", (tab(1, "c") or {}).get("away") is True and not (tab(1, "c") or {}).get("built"),
             tab(1, "c"))
    finally:
        t.done(); sv.finish()
    sys.exit(1 if t.failed else 0)


if __name__ == "__main__":
    main()
