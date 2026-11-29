"""Spaces, pins, groups and tabs survive what a restart or a crash can do to
their files (idea 1458).

Build first (`./build.sh`), then `python3 Tests/data_loss_1458.py`. A made-up
Arc profile with two spaces, each a pinned page and a folder of two (a tab
group here), is imported into a hidden probe. Then, each followed by a
relaunch that must bring both spaces back with their pins and groups:

  - kill -9 in the middle of a burst of saves (a crash, a power cut);
  - SIGTERM, as launchd ends an app at logout;
  - spaces.json, a space's session file and pins.json each cut in half
    while Search is not running (a file that doesn't read): the file is
    set aside (*.unreadable-*.json) and its copy in Backups/ comes back.

Before the fix, a spaces.json that didn't read came back as the first space
alone, and the next write of the list made that so for good.

Nothing here makes, shows or brings forward a window, and nothing but this
world's own probe is ever stopped.
"""
import json
import os
import signal
import subprocess
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("data-loss-1458")

SPACES = {
    "Work": {"loose": [("Ex", "https://example.com/")],
             "folders": {"Basics": [("IANA", "https://www.iana.org/"), ("RFC", "https://www.rfc-editor.org/")]}},
    "Study": {"loose": [("W3", "https://www.w3.org/")],
              "folders": {"Reading": [("WHATWG", "https://whatwg.org/"), ("MDN", "https://developer.mozilla.org/")]}},
}


def arc():
    root = f"{sv.SUPPORT}/Import/Arc"
    profile = f"{root}/User Data/Default"
    os.makedirs(profile, exist_ok=True)
    items, spaces = [], []
    for name, s in SPACES.items():
        box = f"pin-{name}"
        kids = []
        for i, (title, url) in enumerate(s["loose"]):
            kids.append(f"{box}-l{i}")
            items.append({"id": kids[-1], "title": title, "data": {"tab": {"savedURL": url, "savedTitle": title}}})
        for folder, pages in s["folders"].items():
            fid = f"{box}-{folder}"
            kids.append(fid)
            inside = []
            for i, (title, url) in enumerate(pages):
                inside.append(f"{fid}-{i}")
                items.append({"id": inside[-1], "title": title, "data": {"tab": {"savedURL": url, "savedTitle": title}}})
            items.append({"id": fid, "title": folder, "data": {"list": {}}, "childrenIds": inside})
        items.append({"id": box, "childrenIds": kids})
        spaces.append({"title": name, "profile": {"default": {}}, "containerIDs": ["pinned", box]})
    items.append({"id": "fav", "childrenIds": ["fav-0"]})
    items.append({"id": "fav-0", "title": "GH", "data": {"tab": {"savedURL": "https://github.com/", "savedTitle": "GH"}}})
    sidebar = {"sidebar": {"containers": [{"spaces": spaces, "items": items,
                                           "topAppsContainerIDs": [{"default": {}}, "fav"]}]}}
    Path(f"{root}/StorableSidebar.json").write_text(json.dumps(sidebar))
    Path(f"{profile}/History").write_bytes(b"")


def names():
    try:
        return [s["name"] for s in json.load(open(f"{sv.SUPPORT}/spaces.json"))]
    except (OSError, ValueError):
        return []


def ids():
    return {s["name"]: s["id"] for s in json.load(open(f"{sv.SUPPORT}/spaces.json"))}


def groups(name):
    """A space's file: its groups by name and how many pages each holds."""
    shape = json.load(open(f"{sv.SUPPORT}/session-{ids()[name]}.json"))
    by = {g["id"]: g["name"] for g in shape.get("groups") or []}
    out = {}
    for e in shape["tabs"]:
        if e.get("groupID") in by:
            out[by[e["groupID"]]] = out.get(by[e["groupID"]], 0) + 1
    return out


def pins():
    """Every space's pins, by count, from pins.json."""
    saved = json.load(open(f"{sv.SUPPORT}/pins.json"))
    return sum(len(v) for v in saved.values())


def go(name):
    index = list(ids()).index(name) + 1
    sv.cmd({"do": "space", "action": "go", "index": index})
    time.sleep(1)
    return sv.cmd({"do": "tabs"})["tabs"]


def unreadable(stem):
    return [f for f in os.listdir(sv.SUPPORT) if f.startswith(stem + ".unreadable-")]


def intact(t, tag, pinned):
    want = ["Work", "Study"]
    t.ok(f"{tag}: both spaces listed", all(n in names() for n in want), names())
    for name in want:
        try:
            g = groups(name)
        except (OSError, ValueError, KeyError) as e:
            g = repr(e)
        t.ok(f"{tag}: {name}'s group with both pages is in its file", isinstance(g, dict) and 2 in g.values(), g)
    t.ok(f"{tag}: the pins are all there", pins() >= pinned, (pins(), pinned))


def probe_pid():
    return next(iter(sv.pids()), None)


def run(t):
    sv.setup(**{"tabs.groups": True})
    arc()
    sv.launch()
    out = sv.cmd({"do": "import", "from": "Arc", "what": ["spaces"]}).get("arc") or {}
    t.ok("the two spaces and their pages came in", out.get("spaces") == 2 and out.get("tabs") == 6, out)
    time.sleep(1.5)
    for name in SPACES:
        go(name)
    sv.quit()
    time.sleep(1)
    pinned = pins()
    intact(t, "after ⌘Q", pinned)

    # kill -9 in the middle of a burst of saves.
    sv.launch()
    go("Work")
    for i in range(8):
        try:
            sv.cmd({"do": "open", "url": f"{sv.BASE}/burst{i}"})
        except Exception:
            pass
    pid = probe_pid()
    t.ok("the probe's own pid found", pid is not None, sv.pids())
    if pid:
        os.kill(int(pid), signal.SIGKILL)
    time.sleep(1.5)
    t.ok("kill -9: no file was left that doesn't read", not any(unreadable(s) for s in ("spaces", "pins", "windows")),
         os.listdir(sv.SUPPORT))
    intact(t, "kill -9", pinned)
    sv.launch()
    for name in SPACES:
        go(name)
    sv.quit()
    time.sleep(1)
    intact(t, "relaunch after kill -9", pinned)

    # SIGTERM, as launchd ends an app at logout.
    sv.launch()
    go("Study")
    pid = probe_pid()
    if pid:
        os.kill(int(pid), signal.SIGTERM)
    for _ in range(30):
        if not sv.pids():
            break
        time.sleep(0.2)
    for p in sv.pids():
        os.kill(int(p), signal.SIGKILL)
    time.sleep(1)
    intact(t, "SIGTERM", pinned)

    # Files cut in half while Search isn't running.
    work = ids()["Work"]
    for victim in ("spaces.json", f"session-{work}.json", "pins.json"):
        path = Path(sv.SUPPORT) / victim
        whole = path.read_bytes()
        path.write_bytes(whole[: len(whole) // 2])
        sv.launch()
        for name in SPACES:
            go(name)
        sv.quit()
        time.sleep(1)
        stem = victim[:-5]
        t.ok(f"{victim} cut short: set aside", len(unreadable(stem)) >= 1, os.listdir(sv.SUPPORT))
        t.ok(f"{victim} cut short: Backups/ kept copies", os.path.isdir(f"{sv.SUPPORT}/Backups"), "")
        intact(t, f"{victim} cut short, relaunched", pinned)
    sv.finish()


def main():
    t = sv.T()
    try:
        run(t)
    finally:
        t.done()
        sv.finish()
    sys.exit(1 if t.failed else 0)


if __name__ == "__main__":
    main()
