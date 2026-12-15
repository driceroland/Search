#!/usr/bin/env python3
"""Back and Forward moved in Settings › Keyboard & Mouse › Shortcuts to ⌥⌘←
and ⌥⌘→ (reported by email, idea 1519): the keys are saved, and pressing
them goes back and forward, as the defaults ⌘[ and ⌘] do.

Build first (`./build.sh`), then `python3 Tests/rebound_arrow_keys.py`. It
uses the split suite's harness: started hidden in a world of its own, no
window shown, everything removed afterwards. Keys go through the app's event
queue, as a hand's do, with an arrow key's own flags.
"""
import json
import subprocess
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("rebound-arrow-keys")
t = sv.T()


def combo(key, **mods):
    return {"key": key, "command": mods.get("command", True), "shift": mods.get("shift", False),
            "option": mods.get("option", False), "control": mods.get("control", False)}


SHORTCUTS = {"tabs.back": {"key": combo("left", option=True)},
             "tabs.forward": {"key": combo("right", option=True)}}


def url_of(tab):
    return next((x["url"] for x in sv.cmd({"do": "tabs"})["tabs"] if x["id"] == tab), "")


def press(code, mods):
    sv.cmd({"do": "press", "code": code, "chars": "" if code == 123 else "", "mods": mods})
    time.sleep(1.0)


try:
    sv.setup()
    data = json.dumps(SHORTCUTS, separators=(",", ":")).encode().hex()
    subprocess.run(["defaults", "write", sv.SUITE, "shortcuts", "-data", data], check=True)
    sv.launch()
    a, b = f"{sv.BASE}/first", f"{sv.BASE}/second"
    tab = sv.cmd({"do": "open", "url": a})["id"]
    time.sleep(1.2)
    sv.cmd({"do": "select", "id": tab})
    time.sleep(0.5)
    sv.cmd({"do": "go", "id": tab, "url": b})
    time.sleep(1.2)
    t.ok("on the second page", url_of(tab).endswith("/second"), url_of(tab))
    press(123, ["cmd", "opt", "arrow"])
    t.ok("⌥⌘← goes back", url_of(tab).endswith("/first"), url_of(tab))
    press(124, ["cmd", "opt", "arrow"])
    t.ok("⌥⌘→ goes forward", url_of(tab).endswith("/second"), url_of(tab))
    # The page holding the keys, as after a click in it.
    sv.sp("keys", id=tab)
    press(123, ["cmd", "opt", "arrow"])
    t.ok("⌥⌘← goes back with the page holding the keys", url_of(tab).endswith("/first"), url_of(tab))
finally:
    sv.finish()
t.done()
sys.exit(1 if t.failed else 0)
