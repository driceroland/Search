#!/usr/bin/env python3
"""Home bookmark names through both editors, rendering the list, visits and relaunch.

Build with ./build.sh, then run python3 Tests/home_bookmark_names.py.
"""
import json
import time
import uuid
from pathlib import Path

import split_view as sv

sv.use("home-mark-names")


def tiles(action="list", **fields):
    return sv.cmd({"do": "tiles", "action": action, **fields})


def press(code, chars, *mods):
    sv.cmd({"do": "press", "code": code, "chars": chars, "mods": mods})


def test():
    sv.setup()
    urls = [sv.BASE + "/", sv.BASE + "/inbox"]
    names = ["Agenda", "Mail"]
    sites = [{"id": str(uuid.uuid4()).upper(), "url": url, "title": name}
             for url, name in zip(urls, names)]
    file = Path(sv.SUPPORT) / "bookmarks.json"
    file.parent.mkdir(parents=True, exist_ok=True)
    file.write_text(json.dumps([{"id": str(uuid.uuid4()), "title": "Home", "children": sites}]))

    def check(stage):
        result = tiles()
        actual = [(b["id"], b["url"], b["name"]) for b in result["tiles"]]
        expected = [(b["id"], url, name) for b, url, name in zip(sites, urls, names)]
        assert actual == expected, (stage, actual, expected)
        assert result["showing"] and [b["label"] for b in result["tiles"]] == names, (stage, result)
        marks = sv.cmd({"do": "marks"})
        assert [r["label"] for r in marks["list"] if not r["folder"]] == names, (stage, marks["list"])
        assert [r["title"] for r in marks["menu"] if not r["folder"]] == names, (stage, marks["menu"])
        # Disk.write is asynchronous. Read the actual file, without relaunching to flush it.
        until = time.monotonic() + 3
        while True:
            children = json.loads(file.read_text())[0]["children"]
            saved = [(b["id"], b["url"], b["title"]) for b in children]
            if saved == expected:
                break
            assert time.monotonic() < until, (stage, saved, expected)
            time.sleep(0.05)
        print("  ok  ", stage)

    sv.launch()
    tiles("on")
    sv.cmd({"do": "ui", "bookmarks": True})
    rename = {"do": "marks", "askRename": sites[1]["id"]}
    assert sv.cmd({**rename, "name": "Discarded", "cancel": True})["initial"] == names[1]
    tiles("newtab")
    check("canceled a bookmark rename")
    sv.cmd({"do": "ui", "bookmarks": True})
    assert sv.cmd({**rename, "name": "Work inbox"})["initial"] == names[1]
    names[1] = "Work inbox"
    sv.cmd({"do": "ui", "bookmarks": False})
    tiles("newtab")
    check("renamed in Bookmarks")
    sv.quit()
    sv.launch()
    tiles("newtab")
    check("bookmark rename after relaunch")
    press(17, "t", "cmd")
    press(48, "\t")  # From the empty New Tab field to the first chip.
    press(36, "\r", "opt")  # Edit site
    press(0, "a", "cmd")
    press(7, "x")
    press(53, "\x1b")  # Cancel returns focus to the same chip.
    check("canceled a shortcut rename")
    press(36, "\r", "opt")
    press(0, "a", "cmd")
    for code, char in [(4, "h"), (31, "o"), (46, "m"), (14, "e")]:
        press(code, char)
    press(36, "\r")  # Leave Name for Address.
    press(36, "\r")  # Save without changing Address.
    names[0] = "home"
    check("renamed on New Tab with its address field untouched")

    # Home is the only root, so opening the dropdown actually mounts both
    # rows. In 1.0.26 their initial onChange wrote two empty names here.
    dropdown = sv.cmd({"do": "dropdown", "popover": "open"})
    assert dropdown["rowsBuilt"] >= 3, dropdown
    sv.cmd({"do": "dropdown", "popover": "close"})
    check("after displaying the Home folder in Bookmarks")

    for i, url in enumerate(urls):
        tab = sv.cmd({"do": "openmark", "url": url})["active"]
        loaded = sv.cmd({"do": "wait", "id": tab})
        assert loaded["page"] == url and not loaded["failure"], loaded
        title = "Document " + str(i + 1)
        assert sv.ev(tab, "document.title = " + json.dumps(title)) == title
        until = time.monotonic() + 3
        while not any(t["url"] == url and t["title"] == title for t in sv.cmd({"do": "tabs"})["tabs"]):
            assert time.monotonic() < until, ("Search never received the page title", title)
            time.sleep(0.05)
        tiles("newtab")
        check("after receiving " + title)

    sv.quit()
    sv.launch()
    tiles("newtab")
    check("both names after relaunch")

    sv.cmd({**rename, "name": "   "})
    first, blank = tiles()["tiles"]
    assert first["label"] == names[0] and blank["name"] == "", (first, blank)
    assert blank["label"] == sv.BASE.removeprefix("http://"), blank
    rows = sv.cmd({"do": "marks"})["list"]
    assert rows[-1]["label"] == "127.0.0.1/inbox", rows
    print("  ok   intentionally unnamed: host on New Tab, address in Bookmarks")


if __name__ == "__main__":
    try:
        test()
    finally:
        sv.finish()
