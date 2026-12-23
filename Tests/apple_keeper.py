#!/usr/bin/env python3
"""The Apple Passwords keeper outlives Search's quit, as real processes.

Debug build only (`./build.sh debug`), then `python3 Tests/apple_keeper.py`:
a release never runs a made-up helper. The hidden probe starts the keeper with
a script that only listens in place of Apple's helper (bench `applekeeper`),
leaves a made-up pairing in the test world's own file and quits: the keeper
still runs, in a session of its own, and the next Search picks the pairing up.
Then the keeper is killed, or asked to end, while Search is away: the next
Search says which it was. No keychain, never Apple's helper.
"""
import os
import subprocess
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("apple-keeper")
FLAG = "--apple-passwords-keeper"


def keepers():
    """Only this checkout's own build's keepers."""
    out = subprocess.run(["pgrep", "-f", f"{sv.APP}/Contents/MacOS/Search {FLAG}"], capture_output=True, text=True).stdout
    return [int(p) for p in out.split()]


def pick_up():
    """How the pick-up at launch went, once it is over."""
    for _ in range(80):
        r = sv.cmd({"do": "applekeeper"})
        if not r["picking"] and (r["paired"] or r["lost"]): break
        time.sleep(0.25)
    return r


def main():
    t = sv.T()
    try:
        sv.setup(**{"passwords.apple": True, "passwords.apple.keep": True}); sv.launch()
        helper = f"{sv.SUPPORT}/helper.sh"
        with open(helper, "w") as f:
            f.write("#!/bin/sh\nwhile read -r line; do :; done\n")
        os.chmod(helper, 0o700)
        for how, signal, said in (("killed", 9, "killed, or crashed"), ("asked to end", 15, "ended by itself")):
            sv.cmd({"do": "applekeeper", "start": helper}); time.sleep(1)
            pids = keepers()
            t.ok("one keeper runs", len(pids) == 1, pids)
            t.ok("in a session of its own", pids and os.getsid(pids[0]) == pids[0], pids)
            sv.quit()
            time.sleep(8)
            t.ok("8 s after the quit it still runs", keepers() == pids, keepers())
            sv.launch(); got = pick_up()
            t.ok("the next Search picks the pairing up", got["paired"], got)
            sv.quit(); time.sleep(1)
            t.ok("and leaves it at its own quit", keepers() == pids, keepers())
            for pid in keepers(): os.kill(pid, signal)
            time.sleep(4)
            t.ok(f"{how}: gone", keepers() == [], keepers())
            sv.launch(); got = pick_up()
            t.ok(f"{how}: the next Search says so", not got["paired"] and said in got["lost"], got)
    finally:
        for pid in keepers(): os.kill(pid, 9)
        t.done(); sv.finish()
    sys.exit(1 if t.failed else 0)


if __name__ == "__main__":
    main()
