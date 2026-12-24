#!/usr/bin/env python3
"""A script or a coding agent that hangs up before Search has answered it (a
timeout, ⌃C, an agent that moved on) doesn't take Search with it. In a
hidden probe.

Build first (`./build.sh`), then `python3 Tests/gone_client.py`.

Writing to a socket whose other end has closed raises SIGPIPE, which ends
the app at once: no crash report, no crash.log, only macOS saying Search is
not open anymore. And macOS won't turn that off on a connection already
hung up when Search gets to it, as one made while Search was busy is
(setsockopt answers EINVAL): Search is held still here to make one.
"""
import json
import os
import signal
import socket
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("gone-client")
AGENT = f"{sv.SUPPORT}/Agent/agent.sock"
t = sv.T()


def hang_up(path, request, wait=0.0, held=False):
    """Asks, and closes `wait` later. `held`: with Search busy all the while."""
    pid = int(sv.pids()[0])
    if held:
        os.kill(pid, signal.SIGSTOP)
    try:
        with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as c:
            c.connect(path)
            c.sendall(json.dumps(request).encode() + b"\n")
            time.sleep(wait)
    finally:
        if held:
            os.kill(pid, signal.SIGCONT)
    time.sleep(1.2)


def alive(what):
    ok = sv.pids() == before
    t.ok(f"{what}: Search is still there", ok, sv.pids())
    if not ok:
        sv.launch()
        before[:] = sv.pids()


try:
    sv.setup(agents=True)
    sv.launch()
    before = sv.pids()
    t.ok("Search is up, one of it", len(before) == 1, before)
    page = sv.page("a")
    # Answered 0.6 s later, long after the close.
    slow = {"do": "eval", "id": page, "js": "for (const end = Date.now() + 600; Date.now() < end;); 1"}
    hang_up(sv.SOCK, slow)
    alive("a script gone before its answer")
    hang_up(sv.SOCK, {"do": "tabs"}, held=True)
    alive("a script gone before Search got to it")
    t.ok("a script is still answered", "tabs" in sv.cmd({"do": "tabs"}))
    hang_up(AGENT, {"do": "tabs"}, wait=0.2)
    alive("an agent gone once told no")
    hang_up(AGENT, {"do": "tabs"}, held=True)
    alive("an agent gone before Search got to it")
finally:
    sv.finish()
t.done()
sys.exit(1 if t.failed else 0)
