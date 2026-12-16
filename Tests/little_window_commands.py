#!/usr/bin/env python3
"""A small window's page commands act on its own page, not on the browser
window's tab behind it (#2548), in a hidden probe.

Build first (`./build.sh`), then `python3 Tests/little_window_commands.py`.
It uses the split suite's harness in a world of its own (little-commands):
started hidden, no window shown, everything removed afterwards. Keys are
pressed on the small window through the app's own event queue (`press`
with "little"), so the menus see what a real press leaves them.

On main before the fix, ⇧⌘W closed the browser window with its tabs, ⇧⌘V
loaded the clipboard in the browser's tab, ⌥⇧⌘C copied that tab's address
and ⌘P printed nothing in the small window.

Copying writes the Mac's pasteboard; the text on it before is put back.
"""
import subprocess
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402
import keyboard  # noqa: E402

sv.use("little-commands")
t = sv.T()


def little(what="look", **f): return sv.cmd({"do": "little", "what": what, **f})
def press(chars, *mods):
    code = keyboard.code(chars)
    if code is None:
        print(f"  skip  no key types {chars} on this keyboard layout"); return False
    sv.cmd({"do": "press", "code": code, "chars": chars, "mods": list(mods), "little": True}); time.sleep(0.6)
    return True
def paste(): return subprocess.run(["pbpaste"], capture_output=True, text=True).stdout
def copy(text): subprocess.run(["pbcopy"], input=text, text=True)
def behind(): return [x.get("url") for x in sv.cmd({"do": "tabs"})["tabs"]]


saved = subprocess.run(["pbpaste"], capture_output=True).stdout
try:
    sv.setup(); sv.launch()
    back = f"{sv.BASE}/behind"
    sv.cmd({"do": "open", "url": back}); time.sleep(1.5)
    tabs_before = behind()
    page = f"{sv.BASE}/aside"
    little(page); time.sleep(2)
    t.ok("a small window over the browser window", little()["littles"] == [page], little())

    if press("c", "cmd", "shift", "opt"):
        t.ok("⌥⇧⌘C copies the small window's clean link", paste() == page, paste())
        t.ok("and says so there", little()["said"] == "Clean link copied", little()["said"])

    if press("b", "cmd", "shift"):
        t.ok("⇧⌘B keeps the small window's page as a bookmark", little()["said"].startswith("Bookmarked"), little()["said"])
        press("b", "cmd", "shift")
        t.ok("and says when it already is one", little()["said"] == "Already a bookmark", little()["said"])

    if press("p", "cmd"):
        t.ok("⌘P prints the small window's page", little().get("printed") == page, little())

    onward = f"{sv.BASE}/pasted"
    copy(onward)
    if press("v", "cmd", "shift"):
        time.sleep(1.5)
        t.ok("⇧⌘V goes to the copied place in the small window", little()["littles"] == [onward], little()["littles"])
        t.ok("and not in the browser's tab", behind() == tabs_before, behind())
        # While typing in the page, ⇧⌘V pastes, never leaving what you type in.
        little("js", js="document.body.innerHTML='<textarea id=e></textarea>'; document.getElementById('e').focus(); 1")
        copy("plain words")
        press("v", "cmd", "shift"); time.sleep(0.5)
        typed = little("js", js="document.getElementById('e').value").get("value")
        t.ok("⇧⌘V while typing pastes into the field", typed == "plain words", typed)
        t.ok("and stays on the page", little()["littles"] == [onward], little()["littles"])

    if press("w", "cmd", "shift"):
        time.sleep(1)
        t.ok("⇧⌘W closes the small window", little()["littles"] == [], little()["littles"])
        t.ok("and leaves the browser window and its tabs", behind() == tabs_before, behind())
finally:
    subprocess.run(["pbcopy"], input=saved)
    sv.finish()
    t.done()
    sys.exit(1 if t.failed else 0)
