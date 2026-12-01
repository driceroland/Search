#!/usr/bin/env python3
"""Every space side by side (SpacesSpread.swift), from the button at the foot.

Build first (`./build.sh debug`), then `python3 Tests/spaces_spread.py`
(needs Pillow). A hidden probe in a world of its own (split_view.py's
harness): spaces on, the button on, three spaces with tabs of their own.
The button lays a panel per space out beside the column, each on its own
colour with the window's ground showing between them; pressed again, they go.
"""
import os
import shutil
import subprocess
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

try:
    from PIL import Image
except ImportError:
    sys.exit("spaces_spread needs Pillow (python3 -m pip install pillow)")

sv.use("spaces-spread")
OUT = Path(sv.SUPPORT) / "frames"


def whole(name):
    r = sv.cmd({"do": "film", "whole": True, "path": str(OUT / name), "frames": 1, "every": 0.05})
    return r["frames"][-1]["file"]


def spread(name):
    """The button pressed, and the window once the panels have settled."""
    r = sv.cmd({"do": "film", "action": "spread", "whole": True, "path": str(OUT / name),
                "frames": 12, "every": 0.06})
    return r["frames"][-1]["file"]


def main():
    t = sv.T()
    try:
        sv.setup(sidebar=True, spaces=True, **{"spaces.spread": True})
        subprocess.run(["defaults", "write", sv.SUITE, "look", "-string", "light"])
        sv.launch()
        sv.cmd({"do": "resize", "width": 1300, "height": 820, "steps": 1})
        time.sleep(1.5)
        for url in ["https://example.com/one", "https://example.org/two"]:
            sv.sp("open", url=url, foreground=False, atEnd=True)
        sv.cmd({"do": "space", "action": "colour", "colour": 3})
        for name, colour, urls in [("Reading", 5, ["https://example.net/a"]),
                                   ("Studio", 2, ["https://example.com/b", "https://example.org/c"])]:
            sv.cmd({"do": "space", "action": "new", "name": name})
            time.sleep(0.8)
            sv.cmd({"do": "space", "action": "colour", "colour": colour})
            for url in urls:
                sv.sp("open", url=url, foreground=False, atEnd=True)
            time.sleep(0.4)
        sv.cmd({"do": "space", "action": "go", "index": 1})
        time.sleep(1.2)
        # A page in front, for its frame to be measured.
        front = sv.cmd({"do": "open", "url": "https://example.com/front"})["id"]
        sv.cmd({"do": "select", "id": front})
        time.sleep(1.5)
        OUT.mkdir(exist_ok=True)

        def pane():
            """The page in the window: where it starts and ends, in points."""
            shown = [f for f in sv.sp("state")["paneFrames"] if f["width"] > 0]
            f = max(shown, key=lambda f: f["width"]) if shown else None
            return (round(f["x"]), round(f["x"] + f["width"])) if f else None

        page_before = pane()
        before = Image.open(whole("before")).convert("RGB")
        # Filmed as they come: each panel out from under the first, the
        # first settled soonest and each after it later (StaggerOut). A
        # whole window is drawn about every 80ms, coarser than the 100ms
        # steps, so the order is what is held to, not the steps themselves.
        film = sv.cmd({"do": "film", "action": "spread", "whole": True, "path": str(OUT / "open"),
                       "frames": 36, "every": 0.03})["frames"]
        shots = [Image.open(f["file"]).convert("RGB") for f in film]
        after = shots[-1]
        k = after.size[0] / 1300
        def settled(i):
            """The first frame from which panel i's empty lower half is as it ends."""
            x = 84 + i * 210 + 40
            box = (int(x * k), int(560 * k), int((x + 120) * k), int(700 * k))
            last = list(after.crop(box).getdata())
            def same(im):
                got = list(im.crop(box).getdata())
                return sum(1 for a, b in zip(got, last) if max(abs(p - q) for p, q in zip(a, b)) > 10) < len(last) // 50
            n = len(shots) - 1
            while n > 0 and same(shots[n - 1]):
                n -= 1
            return n
        when = [settled(i) for i in range(3)]
        # The button stays put, 10 in from the corner, out and away: its
        # glyph's middle, in the corner where nothing else is drawn.
        def glyph(im):
            box = (0, int((820 - 40) * k), int(38 * k), int(820 * k))
            dark = [(x, y) for y in range(box[1], box[3]) for x in range(box[0], box[2])
                    if min(im.getpixel((x, y))) < 175]
            return (sum(x for x, _ in dark) / len(dark) / k, sum(y for _, y in dark) / len(dark) / k) if dark else None
        g_in, g_out = glyph(before), glyph(after)
        t.ok("the button stays in the lower left corner as the panels come out",
             g_in and g_out and abs(g_in[0] - g_out[0]) <= 1 and abs(g_in[1] - g_out[1]) <= 1, (g_in, g_out))
        t.ok("the panels come out one after another, the first soonest",
             when[0] <= when[1] <= when[2] and when[2] > when[0], (when, [f["t"] for f in film]))
        time.sleep(0.6)
        page_spread = pane()
        # The tray, 84, and three panels of 200 with their gaps: 714.
        t.ok("the page shrinks to fit beside the panels, its far edge where it was",
             page_before and page_spread and page_spread[0] >= 714 and abs(page_spread[1] - page_before[1]) <= 2,
             (page_before, page_spread))
        scale = after.size[0] / 1300
        # Right of the column (240 or so wide), where the panels lie: the
        # window changed there, and not past them, where the page shows.
        band = (int(300 * scale), int(200 * scale), int(900 * scale), int(600 * scale))
        changed = sum(1 for a, b in zip(before.crop(band).getdata(), after.crop(band).getdata())
                      if max(abs(x - y) for x, y in zip(a, b)) > 12)
        t.ok("the panels come out beside the column", changed > 2000, changed)

        # The last panel carried onto the first's place: the order on disk
        # is the new one, and marked as the user's, for sync to carry.
        import json
        names = lambda: [x["name"] for x in json.load(open(f"{sv.SUPPORT}/spaces.json"))]
        was = names()
        moved = sv.cmd({"do": "film", "action": "spreadMove", "from": 3, "to": 1, "whole": True,
                        "path": str(OUT / "moved"), "frames": 10, "every": 0.06})["frames"][-1]["file"]
        time.sleep(0.5)
        now = names()
        t.ok("a panel dragged to the front moves its space there, saved", now == [was[2], was[0], was[1]], (was, now))
        kept = subprocess.run(["defaults", "read", sv.SUITE, "spaces.orderKept"], capture_output=True, text=True).stdout.strip()
        t.ok("and the order is kept as the user's", kept == "1", kept)
        shown = Image.open(moved).convert("RGB")
        redrawn = sum(1 for a, b in zip(after.crop(band).getdata(), shown.crop(band).getdata())
                      if max(abs(x - y) for x, y in zip(a, b)) > 12)
        t.ok("and the panels are drawn in the new order", redrawn > 2000, redrawn)

        # A panel's name double-clicked and typed over: kept in spaces.json,
        # for every window and for sync, and drawn on its panel. Blank, it
        # is left as it was.
        before_name = Image.open(whole("named-before")).convert("RGB")
        sv.cmd({"do": "film", "action": "spreadRename", "index": 2, "name": "  Errands  ", "whole": True,
                "path": str(OUT / "renamed"), "frames": 6, "every": 0.06})
        time.sleep(0.5)
        t.ok("a panel's name typed over is kept, trimmed", names()[1] == "Errands", names())
        sv.cmd({"do": "film", "action": "spreadRename", "index": 2, "name": "   ", "whole": True,
                "path": str(OUT / "blank"), "frames": 2, "every": 0.05})
        time.sleep(0.3)
        t.ok("and a blank name leaves it as it was", names()[1] == "Errands", names())
        named = Image.open(whole("named")).convert("RGB")
        # The second panel's heading: past the tray (84) and the first panel.
        head = (int(300 * scale), int(12 * scale), int(480 * scale), int(42 * scale))
        diff = sum(1 for a, b in zip(before_name.crop(head).getdata(), named.crop(head).getdata())
                   if max(abs(x - y) for x, y in zip(a, b)) > 12)
        t.ok("and the panel shows its new name", diff > 100, diff)

        # A panel's icon double-clicked and Music picked from its list: kept
        # in spaces.json as the space menu's Icon keeps it, and drawn.
        icons = lambda: [x.get("icon") for x in json.load(open(f"{sv.SUPPORT}/spaces.json"))]
        sv.cmd({"do": "film", "action": "spreadIcon", "index": 3, "icon": "Music", "whole": True,
                "path": str(OUT / "iconed"), "frames": 6, "every": 0.06})
        time.sleep(0.5)
        t.ok("a panel's icon picked from its list is kept", icons()[2] == "music.note", icons())
        iconed = Image.open(whole("iconed-after")).convert("RGB")
        mark = (int(504 * scale), int(12 * scale), int(530 * scale), int(42 * scale))
        diff = sum(1 for a, b in zip(named.crop(mark).getdata(), iconed.crop(mark).getdata())
                   if max(abs(x - y) for x, y in zip(a, b)) > 12)
        t.ok("and the panel wears it", diff > 20, diff)

        # A tab carried from one panel to another's: out of the one space's
        # row and into the other's, in both their session files. From a
        # space off screen to another off screen, from the one on screen,
        # and onto the one on screen.
        ids = [x["id"] for x in json.load(open(f"{sv.SUPPORT}/spaces.json"))]
        here = sv.sp("state")["spaceID"]
        def urls(i):
            space = ids[i - 1]
            return [e["url"] for e in sv.session(None if space == here else space)["tabs"]]
        def carry(src, dst, at):
            sv.cmd({"do": "film", "action": "spreadTab", "from": src, "to": dst, "tab": at, "whole": True,
                    "path": str(OUT / f"carried-{src}-{dst}"), "frames": 4, "every": 0.06})
            time.sleep(0.8)
        here_at = [i for i, s_id in enumerate(ids, 1) if s_id == here][0]
        off = [i for i in (1, 2, 3) if i != here_at]
        a, b = off
        first = urls(a)[0]
        carry(a, b, 1)
        t.ok("a tab carried between two spaces off screen leaves the one", first not in urls(a), urls(a))
        t.ok("and is the other's last tab", urls(b)[-1] == first, urls(b))
        mine = [x for x in sv.cmd({"do": "tabs"})["tabs"] if x.get("url")]
        two = next(i for i, x in enumerate(mine, 1) if "example.org/two" in x.get("url", ""))
        carry(here_at, a, two)
        t.ok("a tab carried from the space on screen goes as Move to Space takes it",
             "https://example.org/two" not in urls(here_at) and urls(a)[-1] == "https://example.org/two",
             (urls(here_at), urls(a)))
        last = urls(b)[-1]
        carry(b, here_at, len(urls(b)))
        t.ok("and one carried onto the space on screen joins its row",
             urls(here_at)[-1] == last and last not in urls(b), (urls(here_at), urls(b)))
        t.ok("and the spaces stay side by side", sv.sp("state").get("spaceID") == here)

        # A tab carried over another on its own panel takes its place: in a
        # space off screen, in its file; on screen, in its row, as the column
        # moves one dragged along it.
        def order(src, at, to):
            sv.cmd({"do": "film", "action": "spreadOrder", "space": src, "from": at, "to": to, "whole": True,
                    "path": str(OUT / f"order-{src}"), "frames": 4, "every": 0.06})
            time.sleep(0.8)
        away = next(i for i in off if len(urls(i)) >= 2)
        was = urls(away)
        order(away, len(was), 1)
        t.ok("a tab carried to the top of its own panel goes there, off screen", urls(away) == [was[-1]] + was[:-1],
             (was, urls(away)))
        shown = lambda: [x["url"] for x in sv.cmd({"do": "tabs"})["tabs"] if x.get("url")]
        was = shown()
        order(here_at, len(was), 1)
        t.ok("and on screen", shown() == [was[-1]] + was[:-1], (was, shown()))

        # A tab's cross on its panel closes it: off screen, out of that
        # space's file and kept for ⇧⌘T, which brings it back here as any
        # tab closed comes back; on screen, as the column's cross closes it.
        def close(src, at):
            sv.cmd({"do": "film", "action": "spreadClose", "space": src, "tab": at, "whole": True,
                    "path": str(OUT / f"closed-{src}"), "frames": 4, "every": 0.06})
            time.sleep(0.8)
        was = urls(away)
        close(away, 1)
        t.ok("a tab's cross on a panel off screen closes it there", urls(away) == was[1:], (was, urls(away)))
        sv.sp("reopen")
        time.sleep(1)
        t.ok("and ⇧⌘T brings it back", was[0] in shown(), (was[0], shown()))
        was = shown()
        close(here_at, 1)
        t.ok("and one on screen closes as the column's cross closes it", shown() == was[1:], (was, shown()))

        # Groups on a panel, as in the column: Add new Group makes one,
        # renamed and folded from its heading, and a tab carried onto its
        # heading goes in, from its own panel or another's. Kept in each
        # space's file: off screen in its own, on screen in session.json.
        def grp(space, op, **f):
            sv.cmd({"do": "film", "action": "spreadGroup", "space": space, "op": op, "whole": True,
                    "path": str(OUT / f"group-{op}-{space}"), "frames": 3, "every": 0.05, **f})
            time.sleep(0.6)
        def shape(i):
            space = ids[i - 1]
            return sv.session(None if space == here else space)
        # As the panel has them, an empty one too: a file holds a group only
        # once a tab is in it, as the column's groups are kept.
        def groups(i): return sv.cmd({"do": "spreadGroups", "space": i})["groups"]
        def saved(i): return shape(i).get("groups") or []
        def grouped(i, g):
            return [e["url"] for e in shape(i)["tabs"] if e.get("groupID") == g]
        for i in (away, here_at):
            n = len(groups(i))
            grp(i, "add")
            t.ok(f"Add new Group adds one to space {i}", len(groups(i)) == n + 1, groups(i))
            grp(i, "rename", group=n + 1, name="  Trip  ")
            t.ok(f"and its name is kept, trimmed, in space {i}", groups(i)[-1]["name"] == "Trip", groups(i))
            gid = groups(i)[-1]["id"]
            # A tab of the same space onto its heading.
            mine_urls = [u for u in (urls(i) if i != here_at else shown()) if u]
            grp(i, "into", group=n + 1, **{"from": i, "tab": 1})
            t.ok(f"a tab carried onto its heading goes in, space {i}", grouped(i, gid) == [mine_urls[0]],
                 (gid, grouped(i, gid), mine_urls))
            t.ok(f"and the group is saved with its name, space {i}",
                 any(g["id"] == gid and g["name"] == "Trip" for g in saved(i)), saved(i))
            grp(i, "toggle", group=n + 1)
            t.ok(f"and the heading folds it, saved, space {i}",
                 groups(i)[-1]["collapsed"] is True and saved(i)[-1]["collapsed"] is True, saved(i))
            grp(i, "toggle", group=n + 1)
            t.ok(f"and opens it again, saved, space {i}",
                 groups(i)[-1]["collapsed"] is False and saved(i)[-1]["collapsed"] is False, saved(i))
        # From another space's panel into the group on screen's.
        gid = groups(here_at)[-1]["id"]
        moved = urls(away)[-1]
        grp(here_at, "into", group=len(groups(here_at)), **{"from": away, "tab": len(urls(away))})
        t.ok("a tab from another panel goes into a group there", moved in grouped(here_at, gid) and moved not in urls(away),
             (moved, grouped(here_at, gid), urls(away)))

        # A group carried by its heading to another panel: every tab of it,
        # in its order, into that space, where it is the same group, its name
        # kept. From the space on screen (Move Group to Space), between two
        # off screen, and from off screen onto the one on screen.
        other = next(i for i in off if i != away)
        def find(i, gid): return next((g for g in groups(i) if g["id"] == gid), None)
        trip = groups(here_at)[-1]
        gid, inside = trip["id"], grouped(here_at, trip["id"])
        def carry_group(src, dst):
            at = next(n for n, g in enumerate(groups(src), 1) if g["id"] == gid)
            grp(src, "carry", group=at, to=dst)
        carry_group(here_at, away)
        t.ok("a group carried from the panel on screen goes whole",
             find(away, gid) and grouped(away, gid) == inside and not find(here_at, gid) and grouped(here_at, gid) == [],
             (inside, grouped(away, gid), grouped(here_at, gid)))
        carry_group(away, other)
        t.ok("and between two spaces off screen, its name kept",
             (find(other, gid) or {}).get("name") == "Trip" and grouped(other, gid) == inside and not find(away, gid),
             (groups(other), grouped(other, gid)))
        carry_group(other, here_at)
        t.ok("and back onto the space on screen",
             find(here_at, gid) and grouped(here_at, gid) == inside and not find(other, gid),
             (grouped(here_at, gid), groups(other)))
        grp(other, "add")
        empty = groups(other)[-1]["id"]
        sv.cmd({"do": "film", "action": "spreadGroup", "space": other, "op": "carry", "group": len(groups(other)),
                "to": away, "whole": True, "path": str(OUT / "group-empty"), "frames": 3, "every": 0.05})
        time.sleep(0.6)
        t.ok("and an empty one goes as its heading alone",
             any(g["id"] == empty for g in groups(away)) and not any(g["id"] == empty for g in groups(other)),
             (groups(away), groups(other)))
        # A group carried along its own panel takes another's place: on
        # screen as the column moves a group, its tabs following, saved; off
        # screen in that space's groups.
        # An ordinary tab in no group (the bench's own page can't be in one).
        loose = next(n for n, u in enumerate(shown(), 1) if u not in grouped(here_at, gid) and "/front" not in u)
        grp(here_at, "add")
        grp(here_at, "rename", group=len(groups(here_at)), name="Reading list")
        grp(here_at, "into", group=len(groups(here_at)), **{"from": here_at, "tab": loose})
        names = lambda i: [g["name"] for g in groups(i)]
        was = names(here_at)
        grp(here_at, "order", group=len(was), onto=1)
        t.ok("a group carried to the top of its panel goes there, on screen",
             names(here_at) == [was[-1]] + was[:-1] and [g["name"] for g in saved(here_at)][:2] == [was[-1], was[0]],
             (was, names(here_at), saved(here_at)))
        grp(away, "add")
        was = names(away)
        grp(away, "order", group=len(was), onto=1)
        t.ok("and off screen", len(was) >= 2 and names(away) == [was[-1]] + was[:-1], (was, names(away)))

        # The group took the page in front with it, and a neighbour came
        # forward, as Move Group to Space leaves it: that page back in
        # front, for the window to be measured as it was.
        sv.cmd({"do": "select", "id": front})
        time.sleep(1)

        closed = Image.open(spread("closed")).convert("RGB")
        back = sum(1 for a, b in zip(before.crop(band).getdata(), closed.crop(band).getdata())
                   if max(abs(x - y) for x, y in zip(a, b)) > 12)
        t.ok("and go again when it is pressed again", back < 500, back)
        time.sleep(0.6)
        t.ok("and the page has its room back", pane() == page_before, (page_before, pane()))
        # Kept past the world's wipe, to look at, where SPREAD_FRAMES says.
        if os.environ.get("SPREAD_FRAMES"):
            shutil.copytree(OUT, os.environ["SPREAD_FRAMES"], dirs_exist_ok=True)
    finally:
        t.done()
        sv.finish()
    sys.exit(1 if t.failed else 0)


if __name__ == "__main__":
    main()
