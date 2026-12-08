#!/usr/bin/env python3
"""⌘T's new tab keeps the keys, however long after ⌘T the typing starts
(#2150, #2149), in a hidden probe.

Build first (`./build.sh`), then `python3 Tests/new_tab_keys_later.py`.

On 1.0.25 the field of a new tab (New tab in a floating field off) showed,
but typing went nowhere until a click, from the very first ⌘T after a
launch. new_tab_focus.py types 0.3 seconds after ⌘T; here the letters also
come 0.8 and 1.5 seconds after, past the half second in which the field lost
the keys before (#1853), with Search's defaults and with the settings of
the person who reported it.
"""
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

CMD_T, CMD_L, ESC, H = 17, 37, 53, 4

SETUPS = {
    "defaults": {},
    "as reported": {"newtab.floating": False, "field.window": True, "newtab.high": True, "tabs.newEveryTime": True},
}


def press(code, chars, mods=()):
    return sv.cmd({"do": "press", "code": code, "chars": chars, "mods": list(mods)})


def field():
    p = sv.cmd({"do": "probe"})
    typed = sv.cmd({"do": "sitesearch", "action": "state"})["typed"]
    return {"inField": p["responderIsAddress"], "responder": p["responder"], "typed": typed}


def new_tab_then_h(wait):
    press(CMD_T, "t", ["cmd"])
    time.sleep(wait)
    press(H, "h")
    time.sleep(0.3)
    return field()


def main():
    t = sv.T()
    try:
        for name, prefs in SETUPS.items():
            sv.setup(**prefs); sv.launch()
            time.sleep(1.0)
            # The very first ⌘T after a launch, from the window as it opened.
            f = new_tab_then_h(0.8)
            t.ok(f"{name}: the first ⌘T after launch, typing 0.8 s later", f["inField"] and f["typed"] == "h", f)
            press(ESC, "\x1b"); time.sleep(0.3)
            page = sv.page("a")
            for wait in (0.3, 0.8, 1.5):
                sv.sp("select", id=page); time.sleep(0.4)
                f = new_tab_then_h(wait)
                t.ok(f"{name}: ⌘T from a page, typing {wait} s later", f["inField"] and f["typed"] == "h", f)
                press(ESC, "\x1b"); time.sleep(0.3)
            # ⌘L on the new tab ⌘T just opened: on 1.0.26 with The field in
            # the middle of the window on, it found no field either, and
            # only a click gave the keys back (mail, 8 Dec).
            sv.sp("select", id=page); time.sleep(0.4)
            press(CMD_T, "t", ["cmd"]); time.sleep(0.5)
            press(CMD_L, "l", ["cmd"]); time.sleep(0.4)
            press(H, "h"); time.sleep(0.3)
            f = field()
            t.ok(f"{name}: ⌘L on the new tab after ⌘T from a page", f["inField"] and f["typed"].endswith("h"), f)
            press(ESC, "\x1b"); time.sleep(0.3)
            sv.finish()
    finally:
        t.done(); sv.finish()
    sys.exit(1 if t.failed else 0)


if __name__ == "__main__":
    main()
