#!/usr/bin/env python3
"""Move Folder to Space, in a hidden probe.

Build first (`./build.sh`), then `python3 Tests/pin_folder_to_space.py`.

A pinned-rows folder's menu › Move Folder to Space takes the folder, the
folders inside it and the pins in them into the other space, with the same
nesting, names, fold and pin order, at the top of its folders. The space it
left has none of them and a tab that stayed in front. They are still there
after ⌘Q and a relaunch. A single pin moved with plain Move to Space still
arrives in no folder.

Nothing here makes, shows or brings forward a window.
"""
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("pin-folder-space")


def space(**f): return sv.cmd({"do": "space", **f})


def pf(**f): return sv.cmd({"do": "pinfolder", **f})


def main():
    t = sv.T()
    try:
        sv.setup(**{"spaces": True, "sidebar": True})
        sv.launch()
        pf(action="on")
        space(action="new", name="Two")
        space(action="go", index=1); time.sleep(0.6)
        a, b, c = (sv.page(n) for n in ("alpha", "beta", "gamma"))
        stay = sv.page("stays")
        solo = sv.page("solo")
        for p in (a, b, c, solo): pf(action="pin", id=p)
        pf(action="new", name="Work", id=a)
        pf(action="new", name="Docs", **{"in": "Work"})
        pf(action="move", id=b, folder="Docs")
        pf(action="move", id=c, folder="Work")
        pf(action="fold", name="Docs")
        sv.sp("select", id=b); time.sleep(0.3)

        r = sv.cmd({"do": "tospace", "pinFolder": "Work", "index": 2}); time.sleep(0.8)
        st = sv.sp("state")
        here = [x["id"] for x in st["tabs"]]
        t.ok("the folders left this space", "Work" not in r["folders"] and "Docs" not in r["folders"], r)
        t.ok("its pins went with them", not {a, b, c} & set(r["tabs"]), r)
        t.ok("a tab that stayed is in front",
             st["activeID"] not in (a, b, c) and st["activeID"] in here and stay in here, (st["activeID"], here))

        def check(label):
            s = pf(action="state")
            folders = {f["name"]: f for f in s["folders"]}
            t.ok(f"{label}: Work at the top, Docs inside it, folded",
                 set(folders) == {"Work", "Docs"} and folders["Work"]["parent"] is None
                 and folders["Docs"]["parent"] == "Work" and folders["Docs"]["collapsed"], s["folders"])
            order = [(x[1], x[2]) for x in s["order"]]
            t.ok(f"{label}: a and c in Work, b in Docs",
                 ("alpha", "Work") in order and ("gamma", "Work") in order and ("beta", "Docs") in order, order)
            t.ok(f"{label}: pins.json has the same", ["alpha", "Work"] in s["saved"] and ["beta", "Docs"] in s["saved"]
                 and ["gamma", "Work"] in s["saved"], s["saved"])

        space(action="go", index=2); time.sleep(0.8)
        check("there")
        # Plain Move to Space for one pin still leaves its folder behind.
        space(action="go", index=1); time.sleep(0.6)
        sv.cmd({"do": "tospace", "id": solo, "index": 2}); time.sleep(0.6)
        space(action="go", index=2); time.sleep(0.8)
        s = pf(action="state")
        t.ok("one pin moved on its own arrives in no folder",
             ("solo", None) in [(x[1], x[2]) for x in s["order"]], s["order"])
        sv.quit(); time.sleep(1); sv.launch(); time.sleep(1)
        space(action="go", index=2); time.sleep(0.8)
        check("after a relaunch")
    finally:
        t.done()
        sv.finish()
    sys.exit(1 if t.failed else 0)


if __name__ == "__main__":
    main()
