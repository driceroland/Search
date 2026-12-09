#!/usr/bin/env python3
"""Build with ./build.sh debug; run on a Mac with two Mission Control desktops.

This probe opens visible windows in an isolated Search profile. It moves only
those windows and measures their actual WindowServer desktop membership.
Run it once from each desktop to cover both launch locations.
Use --fresh with a build that includes the fresh-start group retention fix.
"""
import argparse
import json
from pathlib import Path
import subprocess
import tempfile
import time
from urllib.parse import quote
import uuid

import split_view as sv


def pref(enabled):
    subprocess.run(["defaults", "write", sv.SUITE, "windows.restoreDesktops",
                    "-bool", "true" if enabled else "false"], check=True)


def launch():
    before = sv.running()
    Path(sv.SOCK).unlink(missing_ok=True)
    subprocess.run(["open", "-n", "-g", "--env", f"SEARCH_PROBE={sv.W}",
                    "--env", "SEARCH_VISIBLE_DESKTOP_PROBE=1", sv.APP], check=True)
    for _ in range(100):
        owned = (sv.running() - before) & sv.holding()
        if len(owned) == 1:
            sv.started.update(owned)
            return
        time.sleep(0.1)
    raise RuntimeError("Isolated app did not launch")


def call(command, window=1, **args):
    return sv.cmd({"do": command, "window": window, **args})


def windows():
    return {row["profile"]: row for row in call("windows")["windows"]}


def group(window, name):
    url = f"{sv.BASE}/{quote(name)}"
    tab = call("split", window, action="open", url=url)["resultID"]
    call("group", window, new=True, id=tab, name=name)
    return url


def check(test, name, condition, detail=""):
    test.ok(name, condition, detail)
    if not condition:
        raise AssertionError(name)


class Desktops:
    def __init__(self, helper):
        self.helper = helper
        self.display = self.monitors()[0]
        active = self.display["Current Space"]["id64"]
        others = [space for space in self.display["Spaces"] if space["type"] == 0 and space["id64"] != active]
        if self.display["Current Space"]["type"] != 0 or not others:
            raise RuntimeError("Select a regular desktop on the main display with a second desktop available")
        self.active = active
        self.other = others[0]["id64"]
        self.identifiers = {space["id64"]: space["uuid"] for space in self.display["Spaces"]}

    def monitors(self):
        return json.loads(subprocess.check_output([self.helper]))

    def current(self):
        return self.monitors()[0]["Current Space"]["id64"]

    def membership(self, window):
        pid, = set(sv.pids()) & sv.holding()
        return json.loads(subprocess.check_output([self.helper, str(window["windowNumber"]), pid]))

    def place(self, expected):
        live = windows()
        for profile, desktop in expected.items():
            call("windows", action="desktop", n=live[profile]["n"], desktop=self.identifiers[desktop])

    def positions(self):
        return {profile: self.membership(window) for profile, window in windows().items()}


def run(test, desks):
    first = {"Personal": desks.active, "Work": desks.other}
    reverse = {"Personal": desks.other, "Work": desks.active}
    profile_file = Path(sv.SUPPORT, "windows.json")
    pref(True)
    launch()
    personal = group(1, "Personal group")
    call("profile", action="new", name="Work")
    call("profile", action="window", name="Work")
    work = group(2, "Work group")
    original = windows()

    def groups(window):
        urls = dict(zip(window["ids"], window["tabs"]))
        return [{**group, "tabs": [urls[tab] for tab in group["tabs"]]}
                for group in call("group", window["n"])["groups"]]

    expected_groups = {name: groups(window) for name, window in original.items()}

    def content():
        live = windows()
        return live.keys() == original.keys() and all(
            url in live[name]["tabs"] and live[name]["frame"] == original[name]["frame"]
            and groups(live[name]) == expected_groups[name]
            for name, url in [("Personal", personal), ("Work", work)]
        )

    def placement(label, expected):
        actual = desks.positions()
        check(test, label, actual == {name: [desktop] for name, desktop in expected.items()}, actual)
        check(test, "launch desktop did not change", desks.current() == desks.active, desks.current())

    desks.place(first)
    placement("two real windows start on separate desktops", first)
    sv.quit()
    snapshot = profile_file.read_bytes()
    rows = json.loads(snapshot)
    check(test, "each placement was written on the same record as its window",
          [row.get("desktop") for row in rows] == [desks.identifiers[desktop] for desktop in first.values()],
          [row.get("desktop") for row in rows])

    pref(False)
    launch()
    placement("control: without the experiment windows open on the active desktop",
              dict.fromkeys(first, desks.active))
    check(test, "control still restores both profiles, groups and frames", content())
    sv.quit()
    profile_file.write_bytes(snapshot)

    pref(True)
    launch()
    placement("experiment: separate desktop placement restored", first)
    check(test, "both profiles, groups and frames survived", content())
    desks.place(reverse)
    placement("both physical windows moved to the opposite desktops", reverse)
    sv.quit()
    launch()
    placement("the SwiftUI window can also restore to an inactive desktop", reverse)
    check(test, "both groups still belong to their original profiles", content())
    sv.quit()

    rows = json.loads(profile_file.read_bytes())
    rows[0]["desktop"] = str(uuid.uuid4())
    profile_file.write_text(json.dumps(rows))
    launch()
    placement("missing desktop: OS falls back to the active desktop", dict.fromkeys(first, desks.active))
    check(test, "missing desktop does not lose either group or frame", content())
    sv.quit()

    rows[0]["desktop"] = {"invalid": "placement"}
    rows[1].pop("desktop", None)
    profile_file.write_text(json.dumps(rows))
    launch()
    placement("invalid or older window records fall back to normal restore", dict.fromkeys(first, desks.active))
    check(test, "invalid desktop data does not invalidate the window records", content())


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--fresh", action="store_true", help="Open a New Tab page after relaunch")
    args = parser.parse_args()
    sv.use(f"desktop-{uuid.uuid4().hex[:6]}")
    test = sv.T()
    with tempfile.TemporaryDirectory(prefix="search-desktop-") as folder:
        helper = Path(folder, "desktop-probe")
        subprocess.run(["clang", "-fobjc-arc", "-framework", "CoreGraphics", "-framework", "Foundation",
                        str(Path(__file__).with_name("desktop_probe.m")), "-o", str(helper)], check=True)
        desks = Desktops(helper)
        print(f"Launch desktop: {desks.active}; other desktop: {desks.other}")
        try:
            sv.setup(spaces=True, **{"profiles.oneWindow": False, "start.fresh": args.fresh})
            run(test, desks)
        except AssertionError:
            pass  # check() already printed the measured result and stopped the fixture.
        finally:
            sv.finish()
    test.done()
    raise SystemExit(bool(test.failed))
