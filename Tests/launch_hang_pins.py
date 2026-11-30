#!/usr/bin/env python3
"""The main thread in the first 40 s after a launch on a large profile, with
YouTube and Gmail pins picked a few seconds in (idea 1456: a 15 s hang
14 s after launch, on clicking those pins, on one Mac).

Build first (`./build.sh`), then
`python3 Tests/launch_hang_pins.py [N] [--at S] [--sample]`.

A hidden probe (SEARCH_MEASURE=1, SEARCH_PERF=1) starts on perf_many_tabs'
made-up profile of N tabs (default 300) over three spaces, plus pins for
YouTube and Gmail (signed out) in the first space. At S seconds (default 8)
the YouTube pin is picked, 3 s later the Gmail one; both muted first. Every
main-thread pass over 50 ms from the start is listed (PerfLog); with --sample,
/usr/bin/sample records the main thread from 2 s before the first pick for
20 s (--sample-from S: from S s instead) into a file whose path is printed.

Nothing here makes, shows, orders in or brings forward a window.
"""
import json
import os
import subprocess
import sys
import time
import uuid
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import perf_many_tabs as pm  # noqa: E402
import split_view as sv  # noqa: E402

args = sys.argv[1:]
N = int(args[0]) if args and args[0].isdigit() else 300
AT = float(args[args.index("--at") + 1]) if "--at" in args else 8.0
SAMPLE = "--sample" in args
# When the sample starts, in seconds after the launch (2 s before the first pick unless given).
FROM = float(args[args.index("--sample-from") + 1]) if "--sample-from" in args else None
UNTIL = 45 if FROM is not None and FROM > 20 else 40
PINS = [("https://www.youtube.com/", "YouTube", "Y"), ("https://mail.google.com/mail/u/0/", "Gmail", "G")]


def main():
    sv.setup(sidebar=True, spaces=True, **{"tabs.groups": True})
    pm.world(N)
    first = json.load(open(f"{sv.SUPPORT}/session.json"))
    pins = [{"url": u, "title": t, "pin": p, "pinID": str(uuid.UUID(int=900 + k)).upper(), "listed": False}
            for k, (u, t, p) in enumerate(PINS)]
    first["tabs"] = pins + first["tabs"]
    first["active"] = len(first["tabs"]) - 1
    json.dump(first, open(f"{sv.SUPPORT}/session.json", "w"))
    t0 = time.time()
    pm.launch()
    pid = pm.app_pid()
    print("probe pid", pid, "socket after", round((time.time() - t0) * 1000), "ms")
    tabs = sv.cmd({"do": "tabs"})["tabs"]
    ids = {}
    for u, t, _ in PINS:
        hit = next((x for x in tabs if x["url"].startswith(u.rstrip("/"))), None)
        if hit:
            ids[t] = hit["id"]
            sv.cmd({"do": "mute", "id": hit["id"]})
    print("pins", ids)
    sampler = None
    out = Path(os.environ.get("TMPDIR", "/tmp")) / f"launch-hang-{pid}.txt"
    def start_sample():
        return subprocess.Popen(["/usr/bin/sample", str(pid), "20", "1", "-mayDie", "-file", str(out)],
                                stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    start = (AT - 2) if FROM is None else FROM
    while FROM is None and time.time() - t0 < start: time.sleep(0.1)
    if SAMPLE and pid and FROM is None:
        sampler = start_sample()
    while time.time() - t0 < AT: time.sleep(0.05)
    steps = []
    for name in ("YouTube", "Gmail"):
        if name not in ids: continue
        at = round((time.time() - t0) * 1000)
        r = sv.cmd({"do": "perftimed", "seconds": 0.8, "inner": {"do": "select", "id": ids[name]}})
        steps.append((at, name, r.get("callMs"), r.get("longestMs")))
        time.sleep(3)
    for name in ids:
        sv.cmd({"do": "mute", "id": ids[name]})
    if SAMPLE and pid and FROM is not None:
        while time.time() - t0 < FROM: time.sleep(0.1)
        sampler = start_sample()
    while time.time() - t0 < UNTIL: time.sleep(0.5)
    watched = sv.cmd({"do": "perfwatch", "seconds": 0.05})
    log = watched["log"]
    print("web processes", len(watched.get("webPids", [])), "built tabs", watched.get("built"), "in rows", watched.get("inRows"))
    if sampler: sampler.wait(timeout=60)
    print("marks", json.dumps(log["marks"]))
    print("picks (ms since the script launched it, name, callMs, longestMs):", steps)
    long = log["long"]
    print(f"passes over 16 ms: {len(long)}; over 100 ms: {sum(1 for l in long if l[1] > 100)}; "
          f"over 1 s: {sum(1 for l in long if l[1] > 1000)}; longest {max((l[1] for l in long), default=0)} ms")
    for at, ms in long:
        if ms > 50: print(f"  at {at / 1000:6.2f} s  {ms:8.1f} ms")
    if sampler: print("sample:", out)
    sv.finish()


if __name__ == "__main__":
    try:
        main()
    finally:
        try: sv.finish()
        except Exception: pass
