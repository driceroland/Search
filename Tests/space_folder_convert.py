#!/usr/bin/env python3
"""Convert to Space… on a bookmarks folder, and Convert to Folder… on a space, in a hidden probe.

Build first (`./build.sh`), then `python3 Tests/space_folder_convert.py`.

A folder's Convert to Space… asks first; yes brings the new-space card with
the folder at its foot, and Create makes the space with every link of the
folder (its inner folder's too, in order) pinned there as a row, and takes
the folder out of the bookmarks. Cancel on the card leaves the folder where
it was, and the next New Space… is an ordinary one, with no pins.

A space's Convert to Folder… asks first; no leaves everything as it was; yes
makes a bookmarks folder of the space's name holding its pins, then its open
tabs, and deletes the space.

Nothing here makes, shows or brings forward a window.
"""
import json
import sys
import time
import uuid
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("space-folder-convert")


def space(**f): return sv.cmd({"do": "space", **f})


def marks(): return json.load(open(f"{sv.SUPPORT}/bookmarks.json"))


def pins(): return json.load(open(f"{sv.SUPPORT}/pins.json"))


def site(title, url): return {"id": str(uuid.uuid4()).upper(), "title": title, "url": url}


def folder(title, kids): return {"id": str(uuid.uuid4()).upper(), "title": title, "children": kids}


def main():
    t = sv.T()
    try:
        sv.setup(**{"spaces": True, "pins.list": True})
        reading = [site("One", "https://one.example/"), site("Two", "https://two.example/a"),
                   folder("Inner", [site("Three", "https://three.example/")])]
        Path(sv.SUPPORT).mkdir(parents=True, exist_ok=True)
        json.dump([folder("Reading", reading), folder("Keep", [site("Kept", "https://kept.example/")])],
                  open(f"{sv.SUPPORT}/bookmarks.json", "w"))
        sv.launch()
        sv.cmd({"do": "ui", "confirm": True})

        # Folder to Space: the card, then Create.
        r = space(action="fromfolder", name="Reading"); time.sleep(1.5)
        r = space()
        t.ok("yes to the question: the card is up, made from the folder",
             r["making"] and r["fromFolder"] == "Reading", (r["making"], r["fromFolder"]))
        r = space(action="create", name="Reading"); time.sleep(1)
        ids = {s["name"]: s["id"] for s in r["spaces"]}
        t.ok("Create: the space is made and on screen", r["current"] == "Reading" and "Reading" in ids, r["spaces"])
        t.ok("and the card forgets the folder", r["fromFolder"] == "", r["fromFolder"])
        made = pins().get(ids.get("Reading", ""), [])
        t.ok("every link of the folder pinned there as a row, in order",
             [(p["home"], p.get("listed")) for p in made]
             == [("https://one.example/", True), ("https://two.example/a", True), ("https://three.example/", True)], made)
        t.ok("the folder is gone from the bookmarks, the other kept",
             [n["title"] for n in marks()] == ["Keep"], [n["title"] for n in marks()])

        # Cancel leaves the folder, and the next new space is plain.
        space(action="fromfolder", name="Keep"); time.sleep(1.5)
        r = space(action="cancel"); time.sleep(1)
        t.ok("Cancel: the card goes, the folder forgotten", not r["making"] and r["fromFolder"] == "", r)
        t.ok("and the folder is still in the bookmarks", [n["title"] for n in marks()] == ["Keep"], marks())
        r = space(action="new", name="Plain"); time.sleep(1)
        plain = {s["name"]: s["id"] for s in r["spaces"]}["Plain"]
        t.ok("a New Space after it has no pins", not pins().get(plain), pins().get(plain))
        t.ok("and Keep stays a folder", [n["title"] for n in marks()] == ["Keep"], marks())

        # Space to Folder: no changes nothing.
        space(action="go", index=[s["name"] for s in r["spaces"]].index("Reading") + 1); time.sleep(0.8)
        sv.page("open-tab")
        sv.cmd({"do": "ui", "confirm": False})
        r = space(action="tofolder"); time.sleep(0.5)
        t.ok("no to the question: the space stays, no folder made",
             "Reading" in [s["name"] for s in r["spaces"]] and [n["title"] for n in marks()] == ["Keep"], marks())

        # Yes: a folder of its name, its pins then its tab, and the space gone.
        sv.cmd({"do": "ui", "confirm": True})
        r = space(action="tofolder"); time.sleep(1)
        t.ok("yes: the space is deleted", "Reading" not in [s["name"] for s in r["spaces"]], r["spaces"])
        top = marks()
        made = next((n for n in top if n["title"] == "Reading" and "url" not in n), None)
        urls = [k["url"] for k in (made or {}).get("children", [])]
        t.ok("a folder of its name at the top level", made is not None, [n["title"] for n in top])
        t.ok("holding its pins, then its open tab",
             urls[:3] == ["https://one.example/", "https://two.example/a", "https://three.example/"]
             and len(urls) == 4 and urls[3].endswith("/open-tab"), urls)
        sv.quit()
    finally:
        t.done()
        sv.finish()
    sys.exit(1 if t.failed else 0)


if __name__ == "__main__":
    main()
