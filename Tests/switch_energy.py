#!/usr/bin/env python3
"""Energy of switching tabs, the window on a screen (switch-energy).

Build first (`./build.sh`), then
`python3 Tests/switch_energy.py --on-screen [--tabs 11,40] [--every 0.5] [--secs 60] [--settle 20] [--rounds 3] [--out FILE]`
SWITCH_APP=/path/to/Search.app measures another build (a copy kept for before/after).

N local pages (60 boxes, 120 paragraphs and a 1 s timer each, each its own colour), then two phases over
the same tabs: idle, and the next tab every --every seconds, as ⌃Tab does (Browser.step → select).
Search and every process it is responsible for are read with perf_tools' rsample over each phase: the
energy each used (ri_energy_nj) and its CPU time, per kind (Search, web, GPU, network). A switch costs
switching minus idle.

Each page reports visibilitychange to visible + 2 frames back to the test's server: "shown" is that
latency, and a switching phase in which any switch wasn't shown (the display asleep, the screen locked,
the window covered whole) is measured again, three times at most. `caffeinate -di` holds the display on.

It is the one bench that puts a window on your screen, so it does nothing without --on-screen.
Search runs in a test world of its own (SEARCH_PROBE) with SEARCH_MEASURE=visible: its window is on a
screen, behind whatever is in front (`open -g`, never brought forward). Some of it must stay uncovered:
WebKit doesn't draw the pages of a window hidden whole. A hidden probe can't measure this: a page off every screen isn't painted, so a
switch there costs Search's own work only.
"""
import argparse
import json
import os
import statistics
import subprocess
import sys
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import perf_tools  # noqa: E402
import split_view as sv  # noqa: E402

sv.use("switch-energy")
if os.environ.get("SWITCH_APP"):
    sv.APP = os.environ["SWITCH_APP"]

# MARK: - the pages, and what they say back

PAGE = """<!doctype html><title>Page %(id)s</title>
<style>body{font:14px -apple-system;margin:0;background:hsl(%(hue)s 40%% 96%%)}
.b{display:inline-block;width:90px;height:60px;margin:4px;border-radius:6px;background:hsl(%(hue)s 60%% 60%%)}</style>
<body><h1>Page %(id)s</h1>%(boxes)s%(paras)s
<script>
document.addEventListener("visibilitychange", () => {
  const t = performance.now();
  if (document.visibilityState === "visible")
    requestAnimationFrame(() => requestAnimationFrame(() => navigator.sendBeacon("/shown", String(performance.now() - t))));
});
let ticks = 0; setInterval(() => ticks++, 1000);
</script>"""
LOREM = "Lorem ipsum dolor sit amet, consectetur adipiscing elit, sed do eiusmod tempor incididunt ut labore. "
shown = []  # ms from visibilitychange to its second frame, one per switch, as the pages send them


class H(BaseHTTPRequestHandler):
    def do_GET(self):
        if not self.path.startswith("/p/"):
            self.send_response(404)
            self.send_header("Content-Length", "0")
            self.end_headers()
            return
        id = int(self.path[3:])
        body = (PAGE % {"id": id, "hue": id * 37 % 360, "boxes": '<div class="b"></div>' * 60,
                        "paras": f"<p>{LOREM * 3}</p>" * 120}).encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/html")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_POST(self):
        data = self.rfile.read(int(self.headers.get("Content-Length") or 0))
        if self.path == "/shown":
            shown.append(float(data))
        self.send_response(204)
        self.end_headers()

    def log_message(self, *a):
        pass


srv = ThreadingHTTPServer(("127.0.0.1", 0), H)
threading.Thread(target=srv.serve_forever, daemon=True).start()
BASE = f"http://127.0.0.1:{srv.server_port}"


# MARK: - measuring

def kind(name):
    n = name.lower()
    return "web" if "webcontent" in n else "gpu" if "gpu" in n else "net" if "networking" in n else "app"


KINDS = ("app", "web", "gpu", "net")


def measure(pid, secs, work=None):
    """mJ and CPU ms per process kind over `secs`, with `work(end)` running meanwhile."""
    rsample = subprocess.Popen([perf_tools.rsample(), str(pid), str(secs)], stdout=subprocess.PIPE, text=True)
    done = work(time.time() + secs) if work else 0
    s = json.loads(rsample.communicate()[0])
    rows = {k: {"mj": 0.0, "cpuMs": 0.0} for k in KINDS}
    for p in s["procs"]:
        rows[kind(p["name"])]["mj"] += p["ri_energy_nj"] / 1e6
        rows[kind(p["name"])]["cpuMs"] += p["cpu_ms"]
    rows["all"] = {m: sum(rows[k][m] for k in KINDS) for m in ("mj", "cpuMs")}
    return {"secs": s["secs"], "kinds": rows, "switches": done}


def switching(ids, every):
    def work(end):
        k = 0
        while time.time() < end:
            t = time.time()
            k += 1
            sv.cmd({"do": "select", "id": ids[k % len(ids)]})
            time.sleep(max(0, every - (time.time() - t)))
        return k
    return work


# MARK: - a round

def open_pages(n):
    first = sv.sp("state")["tabs"][0]["id"]
    ids = [sv.sp("open", url=f"{BASE}/p/{i}", foreground=True, atEnd=True)["resultID"] for i in range(n)]
    for i in ids:
        sv.cmd({"do": "wait", "id": i, "seconds": 20})
    sv.sp("closeTab", id=first)
    sv.cmd({"do": "select", "id": ids[0]})
    return ids


def one_round(n, every, secs, settle):
    sv.setup()
    sv.launch(env={"SEARCH_MEASURE": "visible"}, hidden=False)
    pids = sv.pids()
    if not pids:
        sys.exit("Search didn't start")
    try:
        ids = open_pages(n)
        time.sleep(settle)
        idle = measure(int(pids[0]), secs)
        for _ in range(3):
            shown.clear()
            busy = measure(int(pids[0]), secs, switching(ids, every))
            time.sleep(1)  # the last switch's beacon
            if len(shown) >= busy["switches"]:
                break
            print(f"{len(shown)} of {busy['switches']} switches shown: measuring again", file=sys.stderr)
        else:
            sys.exit("switches weren't shown: keep part of the Search window uncovered, the display on and the screen unlocked")
    finally:
        sv.quit()
    k = busy["switches"]
    per = {kd: {m: round((busy["kinds"][kd][m] - idle["kinds"][kd][m] * busy["secs"] / idle["secs"]) / k, 2)
                for m in ("mj", "cpuMs")} for kd in (*KINDS, "all")}
    mw = lambda p: {kd: round(p["kinds"][kd]["mj"] / p["secs"], 1) for kd in (*KINDS, "all")}
    return {"tabs": n, "every": every, "secs": secs, "switches": k, "shownMs": round(statistics.median(shown), 1),
            "idleMw": mw(idle), "switchMw": mw(busy), "perSwitch": per}


def report(rs):
    med = lambda f: round(statistics.median(f(r) for r in rs), 1)
    r0 = rs[0]
    print(f"{r0['tabs']} tabs, a switch every {r0['every']} s for {r0['secs']:.0f} s, median of {len(rs)}:", file=sys.stderr)
    print(f"  switching {med(lambda r: r['switchMw']['all'])} mW ("
          + ", ".join(f"{k} {med(lambda r: r['switchMw'][k])}" for k in KINDS)
          + f"), idle {med(lambda r: r['idleMw']['all'])} mW", file=sys.stderr)
    print(f"  per switch {med(lambda r: r['perSwitch']['all']['mj'])} mJ, Search's CPU {med(lambda r: r['perSwitch']['app']['cpuMs'])} ms,"
          f" shown in {med(lambda r: r['shownMs'])} ms", file=sys.stderr)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--on-screen", action="store_true", help="yes, show the test window on this screen, behind the others")
    ap.add_argument("--tabs", default="11", help="tab counts, one round each: 11,40")
    ap.add_argument("--every", type=float, default=0.5, help="seconds between switches")
    ap.add_argument("--secs", type=float, default=60, help="seconds of each phase")
    ap.add_argument("--settle", type=float, default=20, help="seconds after the pages load")
    ap.add_argument("--rounds", type=int, default=1)
    ap.add_argument("--out", help="a file to add a JSON line to per round")
    opt = ap.parse_args()
    if not opt.on_screen:
        ap.error("this bench shows a window on your screen, behind the others: add --on-screen to run it")
    awake = subprocess.Popen(["caffeinate", "-di"])
    try:
        for n in map(int, opt.tabs.split(",")):
            rs = []
            for r in range(opt.rounds):
                rs.append({**one_round(n, opt.every, opt.secs, opt.settle), "round": r})
                print(json.dumps(rs[-1]), flush=True)
                if opt.out:
                    with open(opt.out, "a") as f:
                        f.write(json.dumps(rs[-1]) + "\n")
            report(rs)
    finally:
        awake.terminate()
        sv.finish()


if __name__ == "__main__":
    main()
