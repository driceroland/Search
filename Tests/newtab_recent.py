#!/usr/bin/env python3
"""The empty floating ⌘T menu selects Open Blank Tab first. Recent places
follow it when enabled, excluding pages already open and private browsing.

Build first (`./build.sh` or `./build.sh debug`), then
`python3 Tests/newtab_recent.py`. It uses the split suite's harness: started
hidden in a world of its own, keys pressed through the app's own event queue.
"""
import subprocess
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("newtab-recent")


def cmd_t():
    sv.cmd({"do": "press", "code": 17, "chars": "t", "mods": ["cmd"], "letgo": True})
    time.sleep(0.8)


def bare(code, chars):
    sv.cmd({"do": "press", "code": code, "chars": chars, "mods": []})
    time.sleep(0.8)


def urls():
    return [t.get("url", "") for t in sv.cmd({"do": "tabs"})["tabs"]]


def world():
    b = sv.page("bravo")
    for name in ("echo", "foxtrot", "golf", "hotel", "bravo"):
        sv.cmd({"do": "history", "take": f"{sv.BASE}/{name}"})
        time.sleep(0.05)
    sv.sp("select", id=b); time.sleep(0.5)
    return b


def main():
    t = sv.T()
    try:
        sv.setup(**{"newtab.floating": True, "newtab.recent": False, "field.top": False, "newtab.arc": False})
        subprocess.run(["defaults", "write", sv.SUITE, "search.engine", "custom"], check=True)
        subprocess.run(["defaults", "write", sv.SUITE, "search.custom", f"{sv.BASE}/search?q=%s"], check=True)
        sv.launch()
        b = world()
        cmd_t()
        s = sv.cmd({"do": "suggest"})
        t.ok("recent places off: only Open Blank Tab, selected with the field empty",
             [o[0] for o in s["offers"]] == ["Open Blank Tab"] and s["picked"] == 0 and not s["completed"], s)
        for code, ch in zip((4, 31, 17, 14, 37), "hotel"):
            sv.cmd({"do": "press", "code": code, "chars": ch})
        s = sv.cmd({"do": "suggest"})
        t.ok("top suggestion off: hotel is listed but not selected",
             s["picked"] == -1 and not s["ending"] and s["offers"][0][2] == f"{sv.BASE}/hotel"
             and all(o[0] != "Open Blank Tab" for o in s["offers"]), s)
        bare(36, "\r")
        t.ok("Return searches hotel even with the matching history page first",
             sv.cmd({"do": "suggest"})["address"] == f"{sv.BASE}/search?q=hotel")
        cmd_t()
        sv.cmd({"do": "field", "text": "lunar sketches"})
        s = sv.cmd({"do": "suggest"})
        t.ok("a fresh query leaves the search row unselected", s["picked"] == -1 and s["offers"][0][1] == "search", s)
        bare(36, "\r")
        t.ok("Return searches the typed words", sv.cmd({"do": "suggest"})["address"] == s["offers"][0][2])
        cmd_t()
        bare(7, "x")
        bare(51, "\x7f")
        bare(36, "\r")
        st = sv.sp("state")
        t.ok("Return lands on a blank tab and leaves Bravo open",
             any(tab["id"] == st["activeID"] and tab["blank"] for tab in st["tabs"])
             and any(tab["id"] == b and tab["url"].endswith("/bravo") for tab in st["tabs"]))
        t.ok("the usual blank tab has no floating menu command", not sv.cmd({"do": "suggest"})["offers"])
        sv.sp("select", id=b)
        cmd_t()
        local_file = Path(__file__).resolve()
        sv.cmd({"do": "field", "text": str(local_file)})
        bare(36, "\r")
        t.ok("a pasted local path opens the file instead of searching for its name",
             sv.cmd({"do": "suggest"})["address"] == local_file.as_uri())
        sv.sp("select", id=b)
        cmd_t()
        secure = f"{sv.BASE}/hotel".replace("http:", "https:")
        sv.cmd({"do": "field", "text": secure})
        s = sv.cmd({"do": "suggest"})
        t.ok("an HTTP history match cannot override a typed HTTPS address",
             any(o[2] == f"{sv.BASE}/hotel" for o in s["offers"]) and s["picked"] == -1 and s["completed"] == secure, s)
        bare(36, "\r")
        sv.sp("select", id=b)
        cmd_t()
        sv.cmd({"do": "field", "text": "vnc://127.0.0.1"})
        s = sv.cmd({"do": "suggest"})
        t.ok("a typed app link isn't turned into a selected web search",
             s["picked"] == -1 and s["completed"] == "vnc://127.0.0.1", s)
        sv.quit()

        sv.setup(**{"newtab.floating": True, "newtab.recent": True, "home.tiles": True, "field.top": True,
                    "newtab.arc": False})
        sv.launch()
        b = world()
        sv.cmd({"do": "tiles", "action": "add", "name": "Saved", "url": f"{sv.BASE}/saved"})
        cmd_t()
        s = sv.cmd({"do": "suggest"})
        offered = [o[2] for o in s["offers"][1:]]
        t.ok("⌘T: Open Blank Tab selected above three recent places",
             s["picked"] == 0 and s["offers"][0][0] == "Open Blank Tab" and len(offered) == 3, s)
        t.ok("newest first, and not Bravo, which is open",
             offered and offered[0].endswith("/hotel") and not any(u.endswith("/bravo") for u in offered), offered)
        tiles = sv.cmd({"do": "tiles"})
        t.ok("the floating menu still shows the saved site chip",
             tiles["showing"] and any(tile["name"] == "Saved" for tile in tiles["tiles"]), tiles)

        bare(124, "\uf703")
        bare(36, "\r")
        t.ok("→ then Return from the default row opens the first saved site",
             sv.cmd({"do": "suggest"})["address"] == f"{sv.BASE}/saved")
        sv.sp("select", id=b)
        cmd_t()

        bare(125, "")
        bare(36, "\r")
        time.sleep(0.8)
        s = sv.cmd({"do": "suggest"})
        t.ok("↓ then Return: the place in a new tab, Bravo still open",
             s["address"].endswith("/hotel") and any(u.endswith("/bravo") for u in urls()), (s["address"], urls()))

        sv.sp("select", id=b)
        cmd_t()
        sv.cmd({"do": "field", "text": "hotel"})
        s = sv.cmd({"do": "suggest"})
        t.ok("top suggestion on: the same hotel match is selected",
             s["picked"] == 0 and s["offers"][0][2] == f"{sv.BASE}/hotel", s)
        bare(36, "\r")
        t.ok("top suggestion on: Return opens the history match", sv.cmd({"do": "suggest"})["address"] == f"{sv.BASE}/hotel")
        cmd_t()
        sv.cmd({"do": "field", "text": "hotel"})
        bare(53, "\x1b")
        s = sv.cmd({"do": "suggest"})
        t.ok("Escape clears the typed pick and keeps the field open", s["editing"] and s["picked"] == -1, s)
        bare(125, "")
        bare(36, "\r")
        t.ok("↓ then Return opens the hotel history result", sv.cmd({"do": "suggest"})["address"] == f"{sv.BASE}/hotel")

        shy = sv.cmd({"do": "open", "url": f"{sv.BASE}/india", "private": True})
        time.sleep(0.8)
        sv.sp("select", id=shy["id"]); time.sleep(0.5)
        cmd_t()
        s = sv.cmd({"do": "suggest"})
        t.ok("from a private tab: no recent places", [o[0] for o in s["offers"]] == ["Open Blank Tab"], s)
        sv.cmd({"do": "suggest", "action": "take", "index": 0})
        st = sv.sp("state")
        t.ok("clicking Open Blank Tab lands on a private blank",
             any(tab["id"] == st["activeID"] and tab["blank"] and tab["shy"] for tab in st["tabs"]))
        sv.quit()

        sv.setup(**{"newtab.floating": True, "newtab.arc": True, "field.top": False})
        sv.launch()
        target = sv.sp("open", url=f"{sv.BASE}/hotel")["resultID"]
        sv.sp("open", url=f"{sv.BASE}/bravo")
        cmd_t()
        sv.cmd({"do": "field", "text": "hotel"})
        s = sv.cmd({"do": "suggest"})
        t.ok("find open tabs on: the open hotel tab is selected", s["picked"] == 0 and s["offers"][0][1] == "open", s)
        count = len(urls())
        bare(36, "\r")
        t.ok("Return switches to the existing tab", sv.sp("state")["activeID"] == target and len(urls()) == count)
    finally:
        t.done()
        sv.finish()
    return 1 if t.failed else 0


if __name__ == "__main__":
    sys.exit(main())
