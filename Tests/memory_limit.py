#!/usr/bin/env python3
"""Limit memory of open pages (#998), in a hidden probe: past the limit the
pages used longest ago sleep, and macOS has their memory back.

Build first (`./build.sh`), then `python3 Tests/memory_limit.py`; it takes
about four minutes, most of it waiting for the look Search takes once a
minute. It uses the split suite's harness: started hidden, in a world of its
own, everything removed afterwards. No window is ever brought forward.

Four pages of about 215 MB each, with `sleep.limit` at 500 MB in place of a
share of this Mac's memory. Each page's process is watched by its pid, not
through the pages still open: a process kept after its page went would show.

Checked here: with the limit Off nothing sleeps; with it on, the pin in the
space on screen and the tab used longest ago sleep, in that order of use, and
their processes end; the pass stops once the rest are under the limit; the
page on screen stays, and so does an old page whose process a page used just
now shares. The menu in Settings is looked at by hand.
"""
import ctypes
import subprocess
import sys
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("memory-limit")

MB = 1024 * 1024
LIMIT = 500


class Pages(BaseHTTPRequestHandler):
    def do_GET(self):
        name = self.path.strip("/")
        # Random bytes, so none of it is compressed away.
        body = f"""<!doctype html><title>{name}</title><a id=link href="/child" target=_blank rel=opener>open</a>
<script>
window.keep = [];
for (let i = 0; i < {200 if name.startswith("heavy") else 0}; i++) {{
  const a = new Uint8Array(1048576);
  for (let j = 0; j < 16; j++) crypto.getRandomValues(a.subarray(j * 65536, (j + 1) * 65536));
  keep.push(a);
}}
</script>""".encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/html")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *a):
        pass


srv = ThreadingHTTPServer(("127.0.0.1", 0), Pages)
threading.Thread(target=srv.serve_forever, daemon=True).start()
BASE = f"http://127.0.0.1:{srv.server_port}"
libproc = ctypes.CDLL("/usr/lib/libproc.dylib")


def footprint(pid):
    """phys_footprint in MB, or None once the process is gone."""
    usage = (ctypes.c_uint64 * 40)()
    if libproc.proc_pid_rusage(pid, 2, ctypes.byref(usage)) != 0:
        return None
    return round(usage[9] / MB)


def processes():
    return set(sv.cmd({"do": "alive"})["processes"])


def tabs():
    return {x["id"]: x for x in sv.sp("state")["tabs"]}


def opened(name):
    """A page opened in front, and the process it came with."""
    before = processes()
    id = sv.sp("open", url=f"{BASE}/{name}")["resultID"]
    time.sleep(3.5)
    return id, processes() - before


def world(limit):
    sv.setup()
    subprocess.run(["defaults", "write", sv.SUITE, "sleep.limit", "-int", str(LIMIT)])
    subprocess.run(["defaults", "write", sv.SUITE, "privacy.popupSites", "-array", "127.0.0.1"])
    if limit:
        subprocess.run(["defaults", "write", sv.SUITE, "tabs.sleep.limit", "-string", limit])
    sv.launch(measure=True)
    ids, pids = {}, {}
    for name in ["heavy-pin", "heavy-old", "heavy-newer", "heavy-recent", "parent"]:
        ids[name], pids[name] = opened(name)
    before = set(tabs())
    sv.cmd({"do": "click", "id": ids["parent"], "selector": "#link"})
    time.sleep(3)
    ids["child"] = next(iter(set(tabs()) - before), None)
    ids["front"], pids["front"] = opened("front")
    sv.cmd({"do": "pin", "id": ids["heavy-pin"]})
    # Short of the half hour after which the clock alone puts a tab to sleep.
    for name, minutes in {"parent": 24, "child": 1, "heavy-pin": 22, "heavy-old": 20, "heavy-newer": 10, "heavy-recent": 2}.items():
        sv.sp("age", id=ids[name], seconds=minutes * 60)
    return ids, pids


def show(label, pids):
    held = {name: [footprint(p) for p in found] for name, found in pids.items()}
    total = sum(mb or 0 for found in held.values() for mb in found)
    print(f"  [{label}] {total} MB · " + " · ".join(f"{n} {'+'.join('gone' if mb is None else str(mb) for mb in found) or '-'}" for n, found in held.items()))
    return total


def asleep(ids):
    now = tabs()
    return {name for name, id in ids.items() if now[id]["asleep"]}


def off(t):
    ids, pids = world(None)
    full = show("Off, before", pids)
    t.ok(f"Off: the pages hold more than {LIMIT} MB", full > LIMIT, full)
    time.sleep(80)
    show("Off, 80 s on", pids)
    t.ok("Off: nothing sleeps", asleep(ids) == set(), asleep(ids))


def on(t):
    ids, pids = world("half")
    full = show("on, before", pids)
    t.ok(f"on: the pages hold more than {LIMIT} MB", full > LIMIT, full)
    t.ok("on: the page a link opened shares its opener's process", ids["child"] is not None and len(pids["parent"]) == 1
         and processes() == set().union(*pids.values()), (ids, pids, processes()))
    gone = set().union(pids["heavy-pin"], pids["heavy-old"])
    start = time.time()
    while time.time() - start < 90 and any(footprint(p) is not None for p in gone):
        time.sleep(0.5)
    print(f"  both gone {time.time() - start:.0f} s on")
    time.sleep(3)
    left = show("on, after the look", pids)
    t.ok("on: the pin and the tab used longest ago sleep, no other", asleep(ids) == {"heavy-pin", "heavy-old"}, asleep(ids))
    t.ok("on: their processes end", all(footprint(p) is None for p in gone), gone)
    t.ok(f"on: what is left is under {LIMIT} MB", left <= LIMIT, left)
    t.ok("on: the pin keeps its place", list(tabs())[0] == ids["heavy-pin"] and tabs()[ids["heavy-pin"]]["pinned"])
    time.sleep(65)
    t.ok("on: under the limit, the next look leaves the rest alone", asleep(ids) == {"heavy-pin", "heavy-old"}, asleep(ids))
    back = sv.sp("select", id=ids["heavy-pin"])
    time.sleep(4)
    t.ok("on: the pin wakes when gone to", not tabs()[ids["heavy-pin"]]["asleep"], back.get("activeID"))


def main():
    t = sv.T()
    try:
        off(t)
        on(t)
    finally:
        sv.finish()
    t.done()
    sys.exit(1 if t.failed else 0)


if __name__ == "__main__":
    main()
