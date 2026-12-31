#!/usr/bin/env python3
"""Every profile's tabs are there after a crash (Session.holds, Windows.restore).

Build first (`./build.sh`), then `python3 Tests/profile_tabs_crash.py` from a
worktree. Two profiles, a window each, driven in a hidden probe of a world of
its own. Each step kills that probe with SIGKILL and starts it again:

  - tabs opened in both after windows.json was last written: all there;
  - the same with windows.json's lines made older by hand, as 1.0.31 could
    leave them: the session files win;
  - every tab of the second profile closed: none comes back;
  - the second profile's session file cut in half: its kept copy comes back;
  - the window last in front is written down.

Nothing here shows a window, and only this world's own probe is killed.
"""
import json
import os
import signal
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("profile-tabs-crash")


def windows():
    found = sv.cmd({"do": "windows"})["windows"]
    if any(w["shown"] for w in found):
        sv.quit()
        sys.exit("a window reached the screen: stopped")
    return found


def tabs(profile):
    return [sorted(u.rsplit("/", 1)[1] for u in w["tabs"] if u.startswith(sv.BASE))
            for w in windows() if w["profile"] == profile]


def number(profile):
    return next(w["n"] for w in windows() if w["profile"] == profile)


def open_in(profile, *names):
    n = number(profile)
    for name in names:
        sv.cmd({"do": "split", "action": "open", "url": f"{sv.BASE}/{name}", "window": n})
        time.sleep(0.4)


def crash():
    pids = sv.pids()
    if len(pids) != 1:
        sys.exit(f"expected one probe of this world, found {pids}")
    os.kill(int(pids[0]), signal.SIGKILL)
    time.sleep(1)


def again(t, label, personal, work):
    sv.launch()
    time.sleep(1)
    t.ok(f"{label}: Personal has its tabs", tabs("Personal") == [personal], tabs("Personal"))
    t.ok(f"{label}: Work has its tabs", tabs("Work") == [work], tabs("Work"))


def main():
    t = sv.T()
    lines = Path(sv.SUPPORT) / "windows.json"
    sv.setup(**{"spaces.on": True})
    try:
        sv.launch()
        made = sv.cmd({"do": "profile", "action": "new", "name": "Work"})
        sv.cmd({"do": "profile", "action": "window", "name": "Work"})
        rows = Path(sv.SUPPORT) / f"session-{made['home']}.json"
        open_in("Personal", "p1", "p2")
        open_in("Work", "w1")
        time.sleep(2.5)
        old = lines.read_bytes()
        open_in("Work", "w2", "w3", "w4")
        open_in("Personal", "p3")
        time.sleep(2.5)
        crash()
        again(t, "killed", ["p1", "p2", "p3"], ["w1", "w2", "w3", "w4"])

        open_in("Work", "w5")
        time.sleep(2.5)
        crash()
        lines.write_bytes(old)
        again(t, "older windows.json", ["p1", "p2", "p3"], ["w1", "w2", "w3", "w4", "w5"])

        crash()
        whole = rows.read_bytes()
        rows.write_bytes(whole[:len(whole) // 2])
        again(t, "session file cut", ["p1", "p2", "p3"], ["w1", "w2", "w3", "w4", "w5"])

        sv.cmd({"do": "windows", "action": "front", "index": number("Work")})
        time.sleep(2.5)
        front = [bool(line.get("front")) for line in json.loads(lines.read_text())]
        t.ok("the window in front is written down", front == [False, True], front)

        n = number("Work")
        for tab in sv.cmd({"do": "split", "action": "state", "window": n})["tabs"]:
            sv.cmd({"do": "split", "action": "close", "id": tab["id"], "window": n})
        time.sleep(2.5)
        crash()
        lines.write_bytes(old)
        again(t, "all closed", ["p1", "p2", "p3"], [])
    finally:
        sv.finish()
    t.done()
    return 1 if t.failed else 0


if __name__ == "__main__":
    sys.exit(main())
