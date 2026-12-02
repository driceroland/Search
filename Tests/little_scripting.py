#!/usr/bin/env python3
"""What AppleScript reads of a small window (Little.swift, Scripting.swift),
in a hidden probe (#1977).

Build first (`./build.sh`), then `python3 Tests/little_scripting.py`. It uses
the split suite's harness in a world of its own (little-scripting): started
hidden, no window shown, everything removed afterwards. Small windows are
made unseen by the bench. What a script reads is read by the bench's
`applescript`, as the dictionary's properties answer it; never osascript,
which would ask the Search someone is using.

Personal has the spaces Personal and Garden, Garden signed in apart; a
second profile, Atelier, has a space Prints and no window open. Checked:

- a browser window answers as it did: its tabs, current tab, space, profile;
  with a private tab in front, no current tab, space or profile, and the
  private tab left out of its tabs;
- a small window for a link answers its one page as its tabs and current
  tab, and the space of the window it was opened for, Garden, with its
  profile; still Garden once that window has switched to Personal;
- a small window its page opens after that switch is in Garden too;
- one opened in a space chosen for it, Prints, answers Prints and Atelier,
  and the current profile is still the browser window's, Personal;
- a tab lifted out of the row answers the space it came from;
- with its space deleted, a small window still answers its page, and
  missing value for the space and the profile.

A private page in a small window, which nothing opens today, is checked in
ScriptLittleWindowTests.
"""
import subprocess
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("little-scripting")
t = sv.T()


def c(req, window=None): return sv.cmd({**req, "window": window} if window else req)
def script(): return sv.cmd({"do": "applescript"})
def little(what): return sv.cmd({"do": "little", "what": what})
def space(action, window=None, **f): return c({"do": "space", "action": action, **f}, window)
def page(name): return f"{sv.BASE}/{name}"
def until(check, seconds=6):
    for _ in range(int(seconds * 10)):
        if check(): return True
        time.sleep(0.1)
    return False
def newest():
    """The newest small window as a script reads it, once its page is on screen."""
    until(lambda: script()["littles"][-1:] and script()["littles"][-1]["current"])
    return script()["littles"][-1]
def go(name, window=None):
    """The window to the space of that name, by its place in the list."""
    names = [s["name"] for s in space("list", window)["spaces"]]
    space("go", window, index=names.index(name) + 1); time.sleep(0.8)
def space_id(name, window=None): return next(s["id"] for s in space("list", window)["spaces"] if s["name"] == name)


try:
    sv.setup(spaces=True)
    # A page may open a window of its own (the window a small window's page opens).
    subprocess.run(["defaults", "write", sv.SUITE, "privacy.popupSites", "-array", "127.0.0.1"], check=True)
    sv.launch()
    space("new", name="Garden", fresh=True); time.sleep(0.8)
    c({"do": "split", "action": "open", "url": page("garden-tab")}); time.sleep(1.2)
    c({"do": "profile", "action": "new", "name": "Atelier"}); time.sleep(0.8)
    c({"do": "profile", "action": "window", "name": "Atelier"}); time.sleep(1)
    space("new", window=2, name="Prints", fresh=True); time.sleep(0.8)
    prints = space_id("Prints", window=2)
    c({"do": "windows", "action": "close", "n": 2}); time.sleep(1)
    c({"do": "windows", "action": "front", "n": 1})

    st = script()
    browser = st["windows"][0]
    t.ok("a browser window answers its tabs, current tab, space and profile",
         page("garden-tab") in browser["tabs"] and browser["current"] == page("garden-tab")
         and (browser["space"], browser["profile"]) == ("Garden", "Personal"), browser)
    t.ok("and the current profile is its profile", st["currentProfile"] == "Personal", st["currentProfile"])

    # A private tab in front of that window, then the page before it again.
    hidden = c({"do": "open", "url": page("hidden"), "private": True}); time.sleep(1.2)
    c({"do": "select", "id": hidden["id"]}); time.sleep(0.3)
    browser = script()["windows"][0]
    t.ok("with a private tab in front, no current tab, space or profile, and that tab not among its tabs",
         page("garden-tab") in browser["tabs"] and page("hidden") not in browser["tabs"]
         and (browser["current"], browser["space"], browser["profile"]) == (None, None, None), browser)
    c({"do": "close", "id": hidden["id"]}); time.sleep(0.3)
    garden_tab = next(x["id"] for x in sv.cmd({"do": "tabs"})["tabs"] if x.get("url") == page("garden-tab"))
    c({"do": "select", "id": garden_tab}); time.sleep(0.3)

    # A link's small window, opened for the window in front, at Garden.
    little(page("plain"))
    w = newest()
    t.ok("a small window's tabs are its one page, and its current tab is that page",
         w["tabs"] == [page("plain")] and w["current"] == page("plain"), w)
    t.ok("its space is the one of the window it was opened for, and that space's profile",
         (w["space"], w["profile"]) == ("Garden", "Personal"), w)
    go("Personal")
    st = script()
    t.ok("that window switched to Personal: the small window is still in Garden, where its page loaded",
         st["littles"][-1]["space"] == "Garden" and st["windows"][0]["space"] == "Personal",
         (st["littles"][-1], st["windows"][0]))

    # A window its page opens now, with Personal on screen behind it.
    c({"do": "little", "what": "js", "js": "window.open('/child'); 1"})
    until(lambda: len(script()["littles"]) == 2)
    child = newest()
    t.ok("a small window its page opens is in Garden too",
         child["tabs"] == [page("child")] and (child["space"], child["profile"]) == ("Garden", "Personal"), child)
    little("close"); little("close"); time.sleep(0.5)

    # A link opened in a space chosen for it, of the other profile.
    opened = c({"do": "windows", "action": "link-in", "url": page("chosen"), "space": prints, "little": True}).get("opened")
    w = newest()
    t.ok("a small window in the space chosen for it answers that space and its profile",
         opened is True and w["current"] == page("chosen") and (w["space"], w["profile"]) == ("Prints", "Atelier"), w)
    st = script()
    t.ok("the current profile is still the browser window's",
         st["currentProfile"] == "Personal", st["currentProfile"])
    little("close"); time.sleep(0.5)

    # A tab lifted out of the row at Personal; the window then goes to Garden.
    lifted = sv.cmd({"do": "open", "url": page("lifted")}); time.sleep(1.5)
    little_state = c({"do": "little", "what": "lift", "id": lifted["id"]})
    go("Garden")
    w = newest()
    t.ok("a tab lifted out of the row answers the space it came from",
         w["tabs"] == [page("lifted")] and w["space"] == "Personal", (little_state.get("littles"), w))
    little("close"); time.sleep(0.5)

    # Garden deleted under a small window that loaded with it.
    little(page("gone"))
    newest()
    left = space("delete"); time.sleep(1)
    w = newest()
    t.ok("its space deleted, a small window still answers its page, and missing value for the space and the profile",
         "Garden" not in [s["name"] for s in left.get("spaces", [])] and w["current"] == page("gone")
         and w["space"] is None and w["profile"] is None, (left.get("spaces"), w))
    little("close"); time.sleep(0.5)

    shown = [x for x in c({"do": "windows"})["windows"] if x["shown"]]
    t.ok("no window on screen", not shown, shown)
except Exception as error:
    t.ok("the small window scripting probe ran to the end", False, repr(error))
finally:
    sv.finish()
t.done()
sys.exit(1 if t.failed else 0)
