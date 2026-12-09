#!/usr/bin/env python3
"""Settings › General › Start with a fresh window (#406), in a hidden probe.

Build first (`./build.sh`), then `python3 Tests/fresh_window.py`. It uses the
split suite's harness: started hidden, with everything removed afterwards.
"""
import json
import subprocess
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

# Its own world, apart from the split suite's in this checkout: it quits
# and relaunches with settings of its own between runs (see use()).
sv.use("fresh-window")

t = sv.T()
def urls(st): return [x["url"] for x in st["tabs"]]
try:
    sv.setup(splitView=True, spaces=True, **{"tabs.groups": True}); sv.launch()
    m = sv.page("mail"); a = sv.page("a"); b = sv.page("b"); c = sv.page("c")
    sv.cmd({"do": "pin", "id": m})
    sv.sp("pair", id=b, **{"with": a}, side="right"); sv.sp("group", id=c)
    first = sv.sp("state")["spaceID"]
    sv.sp("space", spaceAction="new", name="Two"); time.sleep(1)
    n = sv.page("notes"); x = sv.page("x"); sv.cmd({"do": "pin", "id": n})
    two = sv.sp("state")["spaceID"]
    sv.sp("space", spaceAction="go", spaceID=first); time.sleep(0.8)
    sv.sp("save"); pins_before = json.load(open(f"{sv.SUPPORT}/pins.json"))

    sv.cmd({"do": "windows", "action": "new"})
    a2 = sv.sp("open", window=2, url=f"{sv.BASE}/work-a")["resultID"]
    b2 = sv.sp("open", window=2, url=f"{sv.BASE}/work-b")["resultID"]
    named = sv.sp("open", window=2, url=f"{sv.BASE}/second-named")["resultID"]
    sv.sp("name", window=2, id=named, name="Reference")
    sv.sp("open", window=2, url=f"{sv.BASE}/second-loose")
    sv.cmd({"do": "group", "window": 2, "id": a2, "new": True, "name": "Work"})
    sv.cmd({"do": "group", "window": 2, "id": b2, "name": "Work"})
    sv.cmd({"do": "group", "window": 2, "name": "Work", "colour": 2})
    groups = sv.cmd({"do": "group", "window": 2, "name": "Work", "fold": True})["groups"]
    work = {key: groups[0][key] for key in ("id", "name", "colour", "collapsed")}
    sv.cmd({"do": "windows", "action": "new"})
    sv.sp("open", window=3, url=f"{sv.BASE}/third-loose")
    sv.quit()

    # The group is present at quit; it must survive the fresh-start cleanup.
    records = json.loads(Path(sv.SUPPORT, "windows.json").read_text())
    saved_work = records[1]["rows"][first]["groups"]
    t.ok("quit: the second window's group reached disk", len(records) == 3 and
         saved_work[0]["id"].lower().startswith(work["id"]), saved_work)
    subprocess.run(["defaults", "write", sv.SUITE, "start.fresh", "-bool", "true"])
    sv.launch()
    st = sv.sp("state")
    t.ok("fresh: the pin is back", f"{sv.BASE}/mail" in urls(st) and len(st["pins"]) == 1, urls(st))
    t.ok("fresh: last time's other tabs aren't", not any(u.endswith(("/a", "/b")) for u in urls(st)), urls(st))
    # A group is kept, as tabs that close themselves keep one: Arc's folders
    # come in as groups, and a fresh start emptied every one of them.
    t.ok("fresh: the tab in a group stays, and its group", f"{sv.BASE}/c" in urls(st) and len(st["groups"]) == 1, (urls(st), st["groups"]))
    front = [x for x in st["tabs"] if x["id"] == st["activeID"]]
    t.ok("fresh: an empty tab in front", front and front[0]["blank"], front)
    t.ok("fresh: the pair of loose tabs is gone", st["splits"] == [], st["splits"])
    pins_after = json.load(open(f"{sv.SUPPORT}/pins.json"))
    t.ok("fresh: the pins file untouched (letters, homes, ids)", pins_after == pins_before)
    windows = sv.cmd({"do": "windows"})["windows"]
    t.ok("fresh: the window with a group comes back; the loose-only window doesn't", len(windows) == 2, windows)
    if len(windows) >= 2:
        st = sv.sp("state", window=2)
        groups = sv.cmd({"do": "group", "window": 2})["groups"]
        restored = [{key: group[key] for key in work} for group in groups]
        t.ok("fresh: the second window's group keeps its identity, name, colour and fold", restored == [work], restored)
        by_id = {tab["id"]: tab["url"] for tab in st["tabs"]}
        members = [by_id[member] for group in groups for member in group["tabs"]]
        t.ok("fresh: the grouped tabs come back in order and the loose one doesn't",
             members == [f"{sv.BASE}/work-a", f"{sv.BASE}/work-b"] and f"{sv.BASE}/second-loose" not in urls(st), st["tabs"])
        t.ok("fresh: the second window's named tab stays too", f"{sv.BASE}/second-named" in urls(st), urls(st))
        t.ok("fresh: the second window also starts on an empty tab",
             any(tab["id"] == st["activeID"] and tab["blank"] for tab in st["tabs"]), st["tabs"])
    sv.sp("space", spaceAction="go", spaceID=two); time.sleep(1); st = sv.sp("state")
    t.ok("fresh: another space keeps its pin, not its tabs", f"{sv.BASE}/notes" in urls(st) and not any(u.endswith("/x") for u in urls(st)), urls(st))
    # Gone to, it opens on an empty tab beside its pin, as the first space
    # did at launch — not on the pin (the rows of the other spaces are made
    # ahead of time, and those put their first tab in front).
    front = [x for x in st["tabs"] if x["id"] == st["activeID"]]
    t.ok("fresh: another space opens on an empty tab, not its pin", front and front[0]["blank"], (front, urls(st)))
    sv.quit()
    subprocess.run(["defaults", "write", sv.SUITE, "start.fresh", "-bool", "false"])
    sv.launch(); sv.page("d"); sv.sp("save"); sv.quit(); sv.launch()
    st = sv.sp("state")
    t.ok("switch off: last time's tabs come back again", f"{sv.BASE}/d" in urls(st), urls(st))
finally:
    t.done(); sv.finish()
sys.exit(1 if t.failed else 0)
