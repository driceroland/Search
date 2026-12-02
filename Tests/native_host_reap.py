#!/usr/bin/env python3
"""Native messaging hosts never outlive their port, their worker or Search
(idea 1549), in a hidden probe.

Build first (`./build.sh debug`), then `python3 Tests/native_host_reap.py`.
It runs a copy of build/Search.app under a bundle id of its own, in a world
of its own with split_view.py's harness, started hidden; the copy, its
WebKit folders and the world are removed afterwards. The hosts are scripts
of the probe's own, registered only in the probe world's own
NativeMessagingHosts folder. Only processes those scripts started are ever
signalled, and any left at the end are killed by pid.

A 1Password user found 181 copies of its host running with parent pid 1,
one more every two minutes, while Search's log said each host had ended a
moment after it started. Hosts that hand their work to a child of their own
and exit do just that: the browser sees its child end, but the one doing
the work runs on, out of the browser's reach. Chrome launches each host in
a process group of its own; here the whole group is stopped when the
connection ends.

Checked, each host noting its pid, parent and process group as it starts:

- a host that exits on stdin EOF ends when the extension lets go of its port;
- one that ignores SIGTERM and EOF is killed once its grace is up;
- one that hands over to a child (same process group) and exits at once —
  the child ignoring SIGTERM and EOF — leaves no child behind, connect after
  connect;
- a worker that opened a port without ever posting on it and was unloaded
  by WebKit for being idle leaves no host behind once it starts again;
- quitting Search leaves no host behind.
"""
import json
import os
import shutil
import signal
import subprocess
import sys
import tempfile
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("native-host-reap")
BUNDLE = "com.officecommun.search.nativehostreap"
PREFIX = "com.officecommun.search.probe.reap"
# How long WebKit leaves a worker that hasn't posted on a port (#1122: ~150 s).
IDLE = int(os.environ.get("IDLE", "170"))
work = Path(tempfile.mkdtemp(prefix="search-nativehostreap-"))
log = work / "hosts.log"

COMMON = f"""#!/usr/bin/python3 -I
import json, os, signal, struct, sys, time
LOG = {str(log)!r}
KIND = os.path.basename(sys.argv[0]).split(".")[0]
def note(s, role="host"):
    with open(LOG, "a") as f:
        f.write(json.dumps({{"kind": KIND, "role": role, "pid": os.getpid(), "ppid": os.getppid(),
                             "pgid": os.getpgrp(), "t": time.time(), "what": s}}) + "\\n")
def stubborn(role):
    # Ignores SIGTERM and stdin's end: only SIGKILL stops it.
    signal.signal(signal.SIGTERM, lambda *a: note("term ignored", role))
    while True:
        head = sys.stdin.buffer.read(4)
        if len(head) < 4:
            note("eof ignored", role)
            while True: time.sleep(60)
        sys.stdin.buffer.read(struct.unpack("<I", head)[0])
"""

HOSTS = {
    # Reads until EOF and exits, as a well-behaved host does.
    "plain": COMMON + """
note("start")
signal.signal(signal.SIGTERM, lambda *a: (note("term"), sys.exit(0)))
while True:
    head = sys.stdin.buffer.read(4)
    if len(head) < 4:
        note("eof"); break
    m = json.loads(sys.stdin.buffer.read(struct.unpack("<I", head)[0]))
    out = json.dumps({"echo": m}).encode()
    sys.stdout.buffer.write(struct.pack("<I", len(out)) + out); sys.stdout.buffer.flush()
""",
    "stubborn": COMMON + """
note("start")
stubborn("host")
""",
    # Hands over to a child of its own and exits ~50 ms in, as a launcher
    # does. The child keeps stdin and stdout and stays in the group.
    "handover": COMMON + """
note("start")
if os.fork() == 0:
    note("start", "child")
    stubborn("child")
time.sleep(0.05)
note("exit")
os._exit(0)
""",
}

FILES = {
    "manifest.json": json.dumps({
        "manifest_version": 3, "name": "HostReap", "version": "1.0",
        "background": {"service_worker": "bg.js"},
        "permissions": ["storage", "nativeMessaging"],
    }),
    # "go <host> post|quiet": a port to that host, said hello on or not.
    # "drop <host>": the extension lets go of its port.
    "bg.js": f"""
const started = Date.now();
chrome.storage.local.get("starts").then(v => chrome.storage.local.set({{ starts: (v.starts || 0) + 1, started }}));
const ports = {{}};
chrome.runtime.onMessage.addListener((m, s, reply) => {{
  const [what, kind, how] = String(m).split(" ");
  const name = {PREFIX!r} + "." + kind;
  if (what === "go") {{
    const port = chrome.runtime.connectNative(name);
    ports[kind] = port;
    port.onDisconnect.addListener(() => chrome.storage.local.set({{ ["gone_" + kind]: Date.now() - started }}));
    if (how === "post") port.postMessage({{ n: "hello" }});
  }}
  if (what === "drop" && ports[kind]) {{ ports[kind].disconnect(); delete ports[kind]; }}
  reply(started);
}});
""",
    "page.html": "<!doctype html><p>page</p>",
}


def probe_copy():
    """build/Search.app under a bundle id of its own, signed ad hoc."""
    app = work / "Search.app"
    shutil.copytree(Path(sv.ROOT, "build", "Search.app"), app, symlinks=True)
    subprocess.run(["/usr/libexec/PlistBuddy", "-c", f"Set :CFBundleIdentifier {BUNDLE}", str(app / "Contents/Info.plist")], check=True)
    (app / "Contents/embedded.provisionprofile").unlink(missing_ok=True)
    subprocess.run(["codesign", "-f", "-s", "-", "--entitlements", str(Path(sv.ROOT, "Search.entitlements")), "--deep", str(app)],
                   check=True, capture_output=True)
    return str(app)


def stored(tid):
    key = f"__r{int(time.time() * 1000)}"
    sv.ev(tid, f"window.{key}=null;chrome.storage.local.get(null).then(v=>window.{key}=JSON.stringify(v));1")
    for _ in range(20):
        value = sv.ev(tid, f"window.{key}")
        if value:
            return json.loads(value)
        time.sleep(0.25)
    return {}


def opened(ext_id):
    tid = sv.cmd({"do": "ext-page", "id": ext_id, "path": "page.html"})["id"]
    for _ in range(40):
        try:
            if sv.ev(tid, "typeof chrome !== 'undefined' && !!chrome.runtime && document.readyState === 'complete'"):
                return tid
        except RuntimeError:
            pass
        time.sleep(0.25)
    return tid


def notes():
    if not log.exists():
        return []
    return [json.loads(line) for line in log.read_text().splitlines() if line.strip()]


def ours(pid):
    """A process one of this run's host scripts started, still running."""
    try:
        os.kill(pid, 0)
    except OSError:
        return False
    args = subprocess.run(["ps", "-o", "args=", "-p", str(pid)], capture_output=True, text=True).stdout
    return str(work) in args


def alive(kind=None):
    pids = {n["pid"] for n in notes() if n["what"] == "start" and (kind is None or n["kind"] == kind)}
    return sorted(p for p in pids if ours(p))


def started(kind, role="host"):
    return len([n for n in notes() if n["what"] == "start" and n["kind"] == kind and n["role"] == role])


def wait_for(cond, within):
    until = time.time() + within
    while time.time() < until:
        if cond():
            return True
        time.sleep(0.25)
    return cond()


def main():
    t = sv.T()
    folder = work / "ext"
    folder.mkdir()
    for name, body in FILES.items():
        (folder / name).write_text(body)
    programs = {}
    for kind, body in HOSTS.items():
        program = work / f"{kind}.py"
        program.write_text(body)
        program.chmod(0o755)
        programs[kind] = program
    sv.APP = probe_copy()
    hosts = Path(sv.SUPPORT) / "NativeMessagingHosts"

    def register(ext_id):
        hosts.mkdir(parents=True, exist_ok=True)
        for kind, program in programs.items():
            (hosts / f"{PREFIX}.{kind}.json").write_text(json.dumps({
                "name": f"{PREFIX}.{kind}", "description": "probe", "path": str(program), "type": "stdio",
                "allowed_origins": [f"chrome-extension://{ext_id}/"] if ext_id else [],
            }))

    try:
        sv.setup()
        register(None)
        sv.launch()
        sv.cmd({"do": "ext-folder", "path": str(folder), "yes": True})
        ext = None
        for _ in range(60):
            ext = next((x for x in sv.cmd({"do": "extensions"})["extensions"] if x["name"] == "HostReap" and x["loaded"]), None)
            if ext:
                break
            time.sleep(0.25)
        t.ok("the extension loads", ext is not None)
        if not ext:
            return t
        register(ext["id"])
        page = opened(ext["id"])
        say = lambda m: sv.ev(page, f"chrome.runtime.sendMessage({json.dumps(m)}).catch(() => {{}});1")

        # 1. A well-behaved host ends as its port goes.
        say("go plain post")
        t.ok("the plain host starts", wait_for(lambda: alive("plain"), 10), notes())
        say("drop plain")
        t.ok("the plain host ends once the extension lets go", wait_for(lambda: not alive("plain"), 5), notes())

        # 2. One that ignores SIGTERM and EOF is killed after its grace.
        say("go stubborn post")
        t.ok("the stubborn host starts", wait_for(lambda: alive("stubborn"), 10), notes())
        say("drop stubborn")
        t.ok("the stubborn host is killed once its grace is up", wait_for(lambda: not alive("stubborn"), 6), notes())

        # 3. A host that hands over to a child and exits: three connections,
        # as an extension reconnecting to it would make.
        # The child carries the connection on, as in Chrome (idea 1689): it
        # is still there past the launcher's exit and the exit grace, and
        # goes when the extension lets go of its port.
        kept = []
        for _ in range(3):
            before = started("handover", "child")
            say("go handover post")
            wait_for(lambda: started("handover", "child") > before, 10)
            time.sleep(3)
            kept.append(len(alive("handover")) == 1)
            say("drop handover")
            wait_for(lambda: not alive("handover"), 5)
        t.ok("each handed-over child keeps its connection past the exit grace", all(kept), kept)
        children = [n for n in notes() if n["kind"] == "handover" and n["role"] == "child" and n["what"] == "start"]
        t.ok("the handing-over host started three times", len(children) == 3, notes())
        t.ok("its children ran in the host's process group, outside Search's view",
             all(n["pgid"] != n["pid"] for n in children), children)
        t.ok("no child of a handing-over host is left", wait_for(lambda: not alive("handover"), 4),
             [n for n in notes() if n["kind"] == "handover"])

        # 4. A worker's port it never posted on: WebKit unloads the idle
        # worker; started again, it connects again. The first host goes.
        first = stored(page)
        say("go stubborn quiet")
        t.ok("a quiet port's host starts", wait_for(lambda: len(alive("stubborn")) == 1, 10), notes())
        time.sleep(IDLE)
        page = opened(ext["id"])
        say = lambda m: sv.ev(page, f"chrome.runtime.sendMessage({json.dumps(m)}).catch(() => {{}});1")
        say("go stubborn quiet")
        time.sleep(1)
        later = stored(page)
        restarted = later.get("starts", 0) > first.get("starts", 0)
        print(f"  ..   worker restarted while idle: {restarted} ({first.get('starts')} -> {later.get('starts')})")
        wait_for(lambda: started("stubborn") >= 3, 10)
        t.ok("after the worker started again, one quiet host is left, not two",
             wait_for(lambda: len(alive("stubborn")) <= 1, 6), (alive("stubborn"), later))

        # 5. Quitting Search leaves no host running.
        say("go plain post")
        say("go handover post")
        wait_for(lambda: alive("plain") and alive("handover"), 10)
        sv.quit()
        t.ok("no host is left once Search has quit", wait_for(lambda: not alive(), 4), [n for n in notes() if ours(n["pid"])])
    finally:
        sv.finish()
        for pid in alive():
            os.kill(pid, signal.SIGKILL)
        for kind in ("WebKit", "Caches", "HTTPStorages"):
            shutil.rmtree(Path.home() / "Library" / kind / BUNDLE, ignore_errors=True)
        shutil.rmtree(work, ignore_errors=True)
    return t


if __name__ == "__main__":
    t = main()
    t.done()
    sys.exit(1 if t.failed else 0)
