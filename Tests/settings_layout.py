#!/usr/bin/env python3
"""Settings in sections and groups, with Find a setting (SettingsIndex.swift),
checked in a hidden probe.

Build first (`./build.sh`), then `python3 Tests/settings_layout.py`. It uses
split_view.py's harness in a world of its own (bld-set2-<checkout>): started
hidden, driven through ./bench's socket, everything removed afterwards.
Nothing here makes, shows or brings forward a window.

- every setting Settings had before the rework is still reachable from the
  find field, by words someone would type, or says it is always on now;
- the merged controls write the keys the two switches did;
- new defaults reach only keys nobody touched;
- an explicit off on a switch that left Settings stays off.
"""
import subprocess
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("bld-set2")

# Every key a switch or choice of Settings wrote before the rework, with
# words that should find it.
BEFORE = {
    "quit.confirm": "quitting", "downloads": "save to", "downloads.ask": "ask where",
    "downloads.button": "downloads button", "look": "dark mode", "pages.dusk": "darken",
    "sidebar": "sidebar", "sidebar.position": "right", "sidebar.hides": "hide the column",
    "layout.cards": "card", "toolbar.left": "back forward", "sidebar.roomy": "roomier",
    "glyph": "favicon", "bookmarks.bar": "bookmarks bar",
    "motion.light": "low power", "tabs.newPlace": "new tab position", "tabs.newAfterLast": "last tab",
    "tabs.lazy": "background tabs", "tabs.popupWindows": "pop-ups", "tabs.sleep": "sleep",
    "tabs.sleep.pace": "sleep", "tabs.close.after": "close tabs", "tabs.shortcuts": "numbers",
    "tabs.address": "address", "search.engine": "search with", "search.custom": "engine",
    "search.suggest": "suggestions", "search.keywords": "site shortcuts", "links.little": "small window",
    "reader.follows": "reading mode", "float.style": "picture in picture",
    "float.leave": "float", "float.away": "switch apps", "media.click": "autoplay",
    "fullscreen.escapeTwice": "esc", "fullscreen.keepsWindow": "desktop", "pageZoom": "zoom", "pages.120.mode": "120", "spaces": "spaces",
    "pins.home": "pins", "pins.peek": "pins", "pins.list": "pinned rows", "newtab.floating": "floating",
    "commandbar": "commands", "start.fresh": "fresh window", "passwords.save": "save passwords",
    "passwords.fill": "fill", "passkeys": "passkeys", "passwords.apple": "apple passwords",
    "shield": "ads", "sites.keep": "tracking", "notifications.ask": "notifications",
    "links.peek": "peek", "links.peekClick": "peek", "autoscroll": "middle button",
    "swipe.history": "swipe", "auto.install": "updates", "bench": "script",
    "autocorrect": "spelling",
    # Always on now: the find field says so.
    "splitView": "split", "tabs.groups": "groups", "panel.sites": "side panel",
    "translate.pages": "translate", "tabs.keepAwake": "awake", "search.sites": "site from the address",
    "pins.shared": "every space", "pins.numberBack": "number again", "switcher.keys": "switcher",
    "links.show": "where links go", "float.flicks": "flick",
}
ALWAYS = {"splitView", "tabs.groups", "panel.sites", "translate.pages", "tabs.keepAwake", "search.sites",
          "pins.shared", "pins.numberBack", "switcher.keys", "links.show", "float.flicks",
          # Built in since Settings was cut in half (27 Nov 2026, Retired).
          "motion.light", "tabs.newAfterLast", "tabs.popupWindows", "reader.follows", "commandbar",
          "swipe.history", "pins.home", "pins.peek"}
# Taken out on 27 Nov 2026: no row finds them any more.
GONE = {"tabs.reading": "how far", "tabs.give": "pressed", "reader.twins": "markdown",
        "field.hidesPage": "hide the page", "tabs.clickAddressOnly": "address only", "pages.bounce": "bounce"}


def settings(**f): return sv.cmd({"do": "settings", **f})
def read(key):
    out = subprocess.run(["defaults", "read", sv.SUITE, key], capture_output=True, text=True)
    return out.stdout.strip() if out.returncode == 0 else None


def case_reachable(t):
    """every setting from before is found by its words"""
    sv.setup(); sv.launch()
    every = settings()
    items = every["items"]
    keys = {k for i in items for k in i["keys"]}
    # The updates switch's key, as Updater names it.
    install = next((i["keys"][0] for i in items if i["id"] == "updates.auto"), None)
    for key, words in BEFORE.items():
        key = install if key == "auto.install" else key
        found = settings(find=words)["found"]
        hit = [i for i in found if key in i["keys"]]
        t.ok(f"“{words}” finds {key}", bool(hit), [i["id"] for i in found])
        if hit and key in ALWAYS:
            t.ok(f"…and says {key} is always there", hit[0]["note"] and hit[0]["findOnly"], hit[0])
    t.ok("no key is left out of the rows", set(BEFORE) - {"auto.install"} <= keys, set(BEFORE) - keys)
    for key, words in GONE.items():
        t.ok(f"{key} is gone from the rows", key not in keys, key)
    # Every result names its section and group.
    found = settings(find="video")["found"]
    t.ok("results carry section and group", found and all(i["page"] and i["groupTitle"] for i in found), found)
    t.ok("…in Browsing › Video", any(i["page"] == "browsing" and i["groupTitle"] == "Video" for i in found))
    drawn = [i for i in items if not i["findOnly"] and not i["within"]]
    shown = [i for i in drawn if not i["advanced"]]
    # Cut in half on 27 Nov 2026, from 163: a budget, not a rule.
    t.ok("at most half of 163 rows on the pages", 60 <= len(shown) <= 81, len(shown))
    # Spoof Mode adds two rows and sidebar sizing adds one grouped row.
    t.ok("about 115 with every Advanced open", len(drawn) <= 115, len(drawn))
    # Under Advanced, or a line of a row of several: still found.
    for words, id in [("middle button", "autoscroll"), ("liquid glass", "tabs.liquid"), ("rename", "tabs.clickRenames"),
                      ("advanced", "bench")]:
        found = settings(find=words)["found"]
        t.ok(f"“{words}” finds {id}", any(i["id"] == id for i in found), [i["id"] for i in found])
    t.ok("thirteen sections, What's New first, with Themes and Spoof Mode",
         len(every["pages"]) == 13 and every["pages"][0] == "whatsNew"
         and {"themes", "spoof"} <= set(every["pages"]), every["pages"])
    # Old addresses land in the new sections.
    sv.cmd({"do": "ui", "show": "search://settings/shortcuts"}); time.sleep(0.6)
    t.ok("search://settings/shortcuts opens Keyboard & Mouse", settings()["settingsPage"] == "keyboard",
         settings()["settingsPage"])
    sv.cmd({"do": "ui", "show": "search://settings/downloads"}); time.sleep(0.6)
    t.ok("search://settings/downloads opens General", settings()["settingsPage"] == "general")


def case_defaults(t):
    """new defaults reach only untouched keys; nothing written just by reading"""
    sv.setup(); sv.launch()
    v = settings()["values"]
    t.ok("pins keep their site, untouched", v["pins.keep"] is True and v["pins.home"] and v["pins.peek"], v)
    t.ok("120 Hz never (60 Hz, as Safari), untouched", v["pages.120"] == "never", v["pages.120"])
    t.ok("hold a swipe on, untouched", v["swipe.history"] is True)
    t.ok("address on the tab on, untouched", v["tabs.address"] is True)
    t.ok("links shown and flicks on, as before", v["links.show"] is True and v["float.flicks"] is True)
    t.ok("sleep Normal, float on switching tabs, peek with Shift", (v["tabs.sleep"], v["float.own"], v["links.peek"]) == ("normal", "tabs", "shift"), v)
    t.ok("every always-on feature is on", all(v["always"].values()), v["always"])
    for key in ["pins.home", "pins.peek", "pages.120.mode", "swipe.history", "tabs.address"]:
        t.ok(f"{key} not written by reading it", read(key) is None, read(key))


def case_explicit(t):
    """explicit choices stand: offs on removed switches, old 120 Hz, pins"""
    sv.setup(**{"links.show": False, "float.flicks": False, "pages.120": False, "swipe.history": False,
                "tabs.address": False, "pins.home": False, "splitView": False, "tabs.groups": False,
                "panel.sites": False})
    sv.launch()
    v = settings()["values"]
    t.ok("show where links go stays off", v["links.show"] is False)
    t.ok("flick stays off", v["float.flicks"] is False)
    t.ok("an old 120 Hz off is Never", v["pages.120"] == "never", v["pages.120"])
    t.ok("hold a swipe stays off", v["swipe.history"] is False)
    t.ok("address on the tab stays off", v["tabs.address"] is False)
    t.ok("one pin key off, the other unset: off", v["pins.keep"] is False, v)
    t.ok("an old off on a command-only switch is on now", all(v["always"].values()), v["always"])
    sv.quit(); time.sleep(0.5)
    sv.setup(**{"pins.peek": True, "pins.home": False}); sv.launch()
    v = settings()["values"]
    t.ok("either pin key on: on, both kept in step", v["pins.keep"] and v["pins.home"] and v["pins.peek"], v)


def case_merged(t):
    """merged controls write the keys the two switches did"""
    sv.setup(); sv.launch()
    def put(id, value): return settings(set=id, value=value)["values"]
    v = put("tabs.layout", "right")
    t.ok("Tabs: Right writes sidebar and its position", (read("sidebar"), read("sidebar.position")) == ("1", "right"), (read("sidebar"), read("sidebar.position")))
    v = put("tabs.layout", "icons")
    t.ok("Tabs: Icons only writes sidebar and sidebar.icons, keeps the side",
         (read("sidebar"), read("sidebar.icons"), read("sidebar.position")) == ("1", "1", "right") and v["tabs.layout"] == "icons",
         (read("sidebar"), read("sidebar.icons"), read("sidebar.position"), v["tabs.layout"]))
    v = put("tabs.layout", "right")
    t.ok("Tabs: Right after Icons only turns the icons off", read("sidebar.icons") == "0" and v["tabs.layout"] == "right", read("sidebar.icons"))
    v = put("tabs.layout", "top")
    t.ok("Tabs: Top writes sidebar off, keeps the position", read("sidebar") == "0" and v["tabs.layout"] == "top")
    put("tabs.sleep", "never")
    t.ok("Sleep: Never writes tabs.sleep off", read("tabs.sleep") == "0")
    put("tabs.sleep", "later")
    t.ok("Sleep: Later writes on and the pace", (read("tabs.sleep"), read("tabs.sleep.pace")) == ("1", "later"))
    put("float.own", "tabsOrApps")
    t.ok("Float: Tabs or apps writes both on", (read("float.leave"), read("float.away")) == ("1", "1"))
    put("float.own", "never")
    t.ok("Float: Never writes both off", (read("float.leave"), read("float.away")) == ("0", "0"))
    put("pins.keep", False)
    t.ok("Pins keep their site off writes both keys", (read("pins.home"), read("pins.peek")) == ("0", "0"))
    put("links.peek", "optionShift")
    t.ok("Peek: Option-Shift writes on and the click", (read("links.peek"), read("links.peekClick")) == ("1", "optionShift"))
    put("links.peek", "off")
    t.ok("Peek: Off writes links.peek off, keeps the click", (read("links.peek"), read("links.peekClick")) == ("0", "optionShift"))
    # Set Up Like Arc, from a world that is nothing like it: tabs on top
    # (the side kept on the right underneath), float and peek off.
    keys = ["sidebar", "sidebar.position", "sidebar.icons", "spaces", "pins.list", "pins.home", "pins.peek",
            "newtab.floating", "tabs.close.after", "float.leave", "float.away", "tabs.swipeBackCloses",
            "links.peek", "links.peekClick"]
    was = {k: read(k) for k in keys}
    t.ok("before Set Up it isn't like Arc", not settings()["values"]["arc"], was)
    v = put("arc.setup", True)
    t.ok("Set Up Like Arc: left, spaces, rows, pins, floating new tab",
         v["arc"] and v["tabs.layout"] == "left" and read("spaces") == "1" and read("pins.list") == "1"
         and read("newtab.floating") == "1" and v["pins.keep"], v)
    t.ok("…and Arc's habits: tabs close after 12 hours, the video floats on leaving a tab, swipe back closes, Shift-click peeks",
         (read("tabs.close.after"), read("float.leave"), read("float.away"),
          read("links.peek"), read("links.peekClick")) == ("12", "1", "0", "1", "shift")
         # Swipe back closes: on with no line since 25 Nov 2026, so Set Up
         # finds it on and writes nothing.
         and read("tabs.swipeBackCloses") in ("1", None)
         and v["float.own"] == "tabs" and v["links.peek"] == "shift", {k: read(k) for k in keys})
    v = put("arc.undo", True)
    now = {k: read(k) for k in keys}
    t.ok("Undo puts every key back as it was", not v["arc"] and v["tabs.layout"] == "top" and v["float.own"] == "never"
         and v["links.peek"] == "off" and all(now[k] == was[k] or (was[k] is None and now[k] in ("0", None))
                                                for k in keys), (was, now))
    t.ok("…the peek click it had included", now["links.peekClick"] == "optionShift", now)
    v = put("arc.setup", True)
    t.ok("Set Up again", v["arc"], v)
    # And it survives a relaunch, read back from the keys alone.
    sv.quit(); time.sleep(0.5); sv.launch()
    v = settings()["values"]
    t.ok("after a relaunch the merged values read back", v["arc"] and v["tabs.sleep"] == "later" and v["float.own"] == "tabs" and v["links.peek"] == "shift", v)


def case_sidebar_sizes(t):
    """sidebar dimensions are discoverable, take effect and survive a relaunch"""
    sv.setup(sidebar=True)
    sv.launch()
    original = settings()["values"]["sidebar.sizes"]
    t.ok("original sidebar sizing is the default", original["width"] == 232 and original["topBar"] == 52
         and original["tabHeight"] == 28 and original["pinHeight"] == 34
         and (original["tabIcon"], original["pinnedTabIcon"], original["pinIcon"]) == (15, 15, 16), original)
    found = settings(find="pinned tile height")["found"]
    t.ok("Find a setting includes pinned tile height", any(i["id"] == "sidebar.size.pinHeight" for i in found), found)
    custom = {"width": 300, "topBar": 60, "tabHeight": 42, "tabSpacing": 8, "pinHeight": 52,
              "tabIcon": 13, "pinnedTabIcon": 20, "pinIcon": 28}
    for key, value in custom.items():
        current = settings(set=f"sidebar.size.{key}", value=value)["values"]["sidebar.sizes"]
        t.ok(f"sidebar setting applies {key}", current[key] == value, current[key])
    t.ok("the sidebar width changes in the window", sv.cmd({"do": "icons"})["columnWidth"] == 300)
    sv.quit()
    sv.launch()
    current = settings()["values"]["sidebar.sizes"]
    t.ok("custom sizes survive relaunch", all(current[key] == value for key, value in custom.items()), current)
    reset = settings(set="sidebar.size.reset", value=True)["values"]["sidebar.sizes"]
    t.ok("reset restores original sizes", reset == original and read("sidebar.sizes") is None, reset)


def main():
    t = sv.T()
    cases = [case_reachable, case_defaults, case_explicit, case_merged, case_sidebar_sizes]
    try:
        for case in cases:
            print(case.__doc__)
            try:
                case(t)
            except Exception as error:  # noqa: BLE001
                t.ok(f"{case.__name__} ran", False, repr(error))
            sv.quit(); time.sleep(0.5)
    finally:
        sv.finish()
    t.done()
    sys.exit(1 if t.failed else 0)


if __name__ == "__main__":
    main()
