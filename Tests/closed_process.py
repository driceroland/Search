#!/usr/bin/env python3
"""A tab closed or put to sleep takes its page process with it, even while
something in Search still holds its page view (#1806), in a hidden probe.

Build first (`./build.sh`), then `python3 Tests/closed_process.py` from a
worktree. It runs build/Search.app hidden in a world of its own with
split_view.py's harness, against pages it serves itself; the world is
removed afterwards. No window is made or brought forward. About a minute.

WebKit closes a page when its view is freed, and a view a tab let go of can
still be held: by a call into the page waiting for its answer (going to
sleep asks the page three things), a picture being taken, anything else.
A page that doesn't answer never let its view go, and its process ran on
with no tab: hundreds of megabytes each on x.com and Reddit. The bench's
`holdpage` holds a view the way such a call does.

- a held tab, closed, and a held tab put to sleep: their processes end, and
  the views held say their page is closed;
- a held tab blocked in a synchronous request (idle, so Stuck.swift never
  ends it), closed: its process ends too;
- controls: tabs closed and slept with nothing holding them, and a tab left
  open beside them, which still answers.

Processes are counted by the app responsible for them, so only this
probe's are seen.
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

sv.use("closed-process")

_lib = ctypes.CDLL("/usr/lib/libSystem.B.dylib")
_responsible = _lib.responsibility_get_pid_responsible_for_pid

HOLD = 120  # how long /hang keeps a blocked page waiting


class Pages(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path.startswith("/hang"):
            time.sleep(HOLD)
            body = b"late"
        elif self.path.startswith("/blocked"):
            # Loads, then waits on a request that doesn't come back: its
            # main thread is idle and answers nothing.
            body = b"""<!doctype html><title>blocked</title><p>blocked<script>
setTimeout(function () { var x = new XMLHttpRequest(); x.open('GET', '/hang', false);
try { x.send() } catch (e) {} }, 1500)</script>"""
        else:
            body = f"""<!doctype html><title>{self.path}</title><p>{self.path}<script>
window.keep = new Float64Array(8e6).fill(1)</script>""".encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/html")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        try:
            self.wfile.write(body)
        except BrokenPipeError:
            pass

    def log_message(self, *a):
        pass


srv = ThreadingHTTPServer(("127.0.0.1", 0), Pages)
threading.Thread(target=srv.serve_forever, daemon=True).start()
BASE = f"http://127.0.0.1:{srv.server_port}"
# Other sites, so no two pages here share a process.
HOSTS = [BASE, f"http://localhost:{srv.server_port}"]


def page_processes(app):
    """This probe's own page processes."""
    out = subprocess.run(["pgrep", "-x", "com.apple.WebKit.WebContent"], capture_output=True, text=True).stdout
    return sorted(int(p) for p in out.split() if _responsible(int(p)) == app)


def alive(pid):
    return pid > 0 and subprocess.run(["kill", "-0", str(pid)], capture_output=True).returncode == 0


def process(tid):
    for x in sv.cmd({"do": "tabs"})["tabs"]:
        if x["id"] == tid:
            return x.get("process") or 0
    return 0


def open_tab(path, n):
    tid = sv.sp("open", url=f"{HOSTS[n % 2]}{path}?{n}")["resultID"]
    time.sleep(1.2)
    return tid


def main():
    t = sv.T()
    try:
        sv.setup()
        sv.launch()
        time.sleep(2)
        app = int(sv.pids()[0])

        names = ["held-closed", "held-slept", "closed", "slept", "stays"]
        tabs = {name: open_tab(f"/{name}", i) for i, name in enumerate(names)}
        tabs["blocked"] = open_tab("/blocked", 7)
        time.sleep(4)
        pids = {name: process(tid) for name, tid in tabs.items()}
        t.ok("every tab has its own page process", all(pids.values()) and len(set(pids.values())) == len(pids), pids)
        start = page_processes(app)
        print(f"  page processes, all open: {len(start)}")

        for name in ("held-closed", "held-slept", "blocked"):
            sv.cmd({"do": "holdpage", "id": tabs[name]})
        for name in ("slept", "held-slept"):
            said = sv.cmd({"do": "sleep", "id": tabs[name]})
            t.ok(f"{name}: the tab sleeps", said.get("said") == "asleep", said)
        for name in ("held-closed", "closed", "blocked"):
            sv.sp("close", id=tabs[name])

        # Healthy pages go at once; a blocked one is ended by WebKit ten
        # seconds after it has no page left.
        gone_at = {}
        t0 = time.time()
        while time.time() - t0 < 20:
            for name, pid in pids.items():
                if name not in gone_at and not alive(pid):
                    gone_at[name] = time.time() - t0
            if len(gone_at) == len(pids) - 1:
                break
            time.sleep(0.5)
        left = page_processes(app)
        print(f"  page processes after closing and sleeping: {len(left)} "
              + ", ".join(f"{n} gone in {s:.1f} s" for n, s in sorted(gone_at.items(), key=lambda x: x[1])))
        for name in ("closed", "slept", "held-closed", "held-slept", "blocked"):
            t.ok(f"{name}: its page process ended", name in gone_at, pids[name])
        t.ok("only the open tab's page process is left", left == [pids["stays"]], (left, pids))
        held = sv.cmd({"do": "holdpage"})
        t.ok("the views still held say their page is closed", held["held"] == 3 and all(held["closed"]), held)
        t.ok("the open tab still answers", alive(pids["stays"]) and sv.ev(tabs["stays"], "1 + 1") == 2)

        sv.cmd({"do": "holdpage", "release": True})
        time.sleep(1)
        a = sv.cmd({"do": "alive"})
        t.ok("let go, no page view is left but the open tab's", a["pages"] == a["built"] == 1, a)

        # A slept tab wakes into a page and a process of its own again.
        sv.cmd({"do": "select", "id": tabs["held-slept"]})
        time.sleep(3)
        woke = process(tabs["held-slept"])
        t.ok("a slept tab wakes with a new process", woke > 0 and woke != pids["held-slept"] and alive(woke),
             (woke, pids["held-slept"]))
    finally:
        t.done()
        sv.finish()
    sys.exit(1 if t.failed else 0)


if __name__ == "__main__":
    main()
