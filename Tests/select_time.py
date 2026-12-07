#!/usr/bin/env python3
"""What one tab pick costs, at 25, 100 and 400 tabs, down the column and
across the top: the model, the window's layout and its drawing, and the rows
built. `Bench` "selecttime"; a hidden probe in a world of its own."""
import json
import os
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("select-time")


def session(n):
    os.makedirs(sv.SUPPORT, exist_ok=True)
    tabs = [{"url": f"{sv.BASE}/tab-{i}", "title": f"Tab {i}"} for i in range(n)]
    json.dump({"tabs": tabs, "active": n - 1}, open(f"{sv.SUPPORT}/session.json", "w"))


def measure(n, sidebar):
    sv.setup(sidebar=sidebar)
    session(n)
    sv.launch()
    sv.cmd({"do": "resize", "width": 1280, "height": 860, "steps": 1})
    time.sleep(1.5)
    # Two pages built, so a pick is never a page being made.
    sv.page("a"); sv.page("b")
    time.sleep(0.6)
    sv.cmd({"do": "selecttime", "picks": 5})  # warm-up, not counted
    runs = [sv.cmd({"do": "selecttime", "picks": 30}) for _ in range(3)]
    sv.finish()
    p50 = sorted(r["p50"] for r in runs)[1]
    return {"tabs": runs[0]["tabs"], "p50": p50,
            "modelP50": sorted(r["modelP50"] for r in runs)[1],
            "laidP50": sorted(r["laidP50"] for r in runs)[1],
            "drawnP50": sorted(r["drawnP50"] for r in runs)[1],
            "max": max(r["max"] for r in runs),
            "rows": round(sum(r["rows"] for r in runs) / (len(runs) * runs[0]["picks"]), 1)}


for sidebar in (True, False):
    for n in (25, 100, 400):
        print(f"{'column' if sidebar else 'strip':7} {n:4} tabs  {measure(n, sidebar)}", flush=True)
