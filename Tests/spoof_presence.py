#!/usr/bin/env python3
"""Spoof Mode › Stay active (SpoofPresence.swift), in the real app.

Build first (`./build.sh`), then `python3 Tests/spoof_presence.py`.

What it checks, on a local page that counts the pointer moves it hears:
- off for the site: nothing moves the pointer on its own;
- on: the page's own script moves it now and then (sooner, for the test);
- on, the window in front: the app's move arrives as a real one
  (isTrusted), as a hand's does;
- another app in front: the page's own moves go on (WebKit hands the page
  no real move while its window isn't key), and IdleDetector reports active;
- another tab selected: WebKit can keep scheduling the detached page, and
  Savannah's automatic sleep check keeps it awake;
- the feature switched off: the page's moves stop without a reload.
- switching it off also updates pages in parked spaces.

The app's window is shown and brought to the front for a while.
"""
import json
import os
import subprocess
import sys
import threading
import time
from http.server import ThreadingHTTPServer, BaseHTTPRequestHandler
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("spoof-presence")
heartbeat = threading.Event()


class Page(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path == "/heartbeat":
            self.send_response(204)
            self.end_headers()
            heartbeat.set()
            return
        body = b"""<!doctype html><title>presence probe</title>
<style>html, body { margin: 0; height: 100%; }</style>
<script>
window.__moves = [];
document.addEventListener('mousemove', e => {
    __moves.push(e.isTrusted ? 'real' : 'script');
    if (!e.isTrusted) fetch('/heartbeat', {cache: 'no-store'}).catch(() => {});
});
</script>
<div style="height: 100%"></div>"""
        self.send_response(200)
        self.send_header("Content-Type", "text/html")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *a):
        pass


server = ThreadingHTTPServer(("127.0.0.1", 0), Page)
threading.Thread(target=server.serve_forever, daemon=True).start()
PAGE = f"http://127.0.0.1:{server.server_port}/page"

failures = []


def check(name, ok, detail=""):
    print(("ok   " if ok else "FAIL ") + name + (f"  ({detail})" if detail and not ok else ""))
    if not ok:
        failures.append(name)


def ev(tab, js):
    return sv.cmd({"do": "eval", "id": tab, "js": js}).get("value")


def moves(tab):
    return json.loads(ev(tab, "JSON.stringify(window.__moves)") or "[]")


def poll(read, ready, within=8):
    deadline = time.monotonic() + within
    value = read()
    while not ready(value) and time.monotonic() < deadline:
        time.sleep(0.1)
        value = read()
    return value


def foreground_owner():
    try:
        result = subprocess.run(
            ["osascript", "-l", "JavaScript", "-e",
             'ObjC.import("AppKit"); $.NSWorkspace.sharedWorkspace.frontmostApplication.bundleIdentifier.js'],
            capture_output=True, text=True, timeout=1,
        )
    except subprocess.TimeoutExpired:
        return ""
    return result.stdout.strip()


def launch_shown():
    """Started with its window shown and in front, as a Teams window left
    open while you are away: WebKit hands a hidden window's page no
    pointer moves at all, a hand's or the app's."""
    if os.path.exists(sv.SOCK):
        os.remove(sv.SOCK)
    before = sv.running()
    subprocess.run(["open", "-n", "--env", f"SEARCH_PROBE={sv.W}", "--env", "SEARCH_MEASURE=1", sv.APP])
    for _ in range(150):
        if os.path.exists(sv.SOCK):
            break
        time.sleep(0.1)
    time.sleep(2)
    sv.started.update((sv.running() - before) & sv.holding())


def reloaded(tab):
    for _ in range(100):
        try:
            if ev(tab, "window.__mark") != "before":
                break
        except Exception:
            pass
        time.sleep(0.1)
    sv.cmd({"do": "wait", "id": tab, "seconds": 20})


def row(tab):
    return next(page for page in sv.sp("state")["tabs"] if page["id"] == tab)


try:
    sv.setup(spaces=True, **{"privacy.httpsFirst": False})
    launch_shown()
    sv.cmd({"do": "spoof", "site": "127.0.0.1", "on": False, "nudgeEvery": 400,
            "settings": {"stayActive": True}})
    tab = sv.sp("open", url=PAGE)["resultID"]
    sv.cmd({"do": "wait", "id": tab, "seconds": 20})
    time.sleep(1.5)
    check("off: nothing moves the pointer", moves(tab) == [], str(moves(tab)))
    check("off: the idle detector is absent", ev(tab, "typeof IdleDetector") == "undefined")
    check("off: WebKit uses its normal scheduling policy", row(tab)["runsWhenDetached"] is False)

    ev(tab, "window.__mark = 'before'; true")
    sv.cmd({"do": "spoof", "site": "127.0.0.1", "on": True})
    reloaded(tab)
    heard = poll(lambda: moves(tab), lambda heard: heard.count("script") >= 2)
    check("on: the page's own moves come", heard.count("script") >= 2, str(heard))

    ev(tab, "window.__moves = []; true")
    sv.cmd({"do": "window"})
    time.sleep(1)
    r = sv.cmd({"do": "spoof", "id": tab, "nudge": True})
    key = r.get("key") is True
    check("on: the app sent its move", r.get("nudged") is True, str(r.get("nudged")))
    for _ in range(20):
        heard = moves(tab)
        if "real" in heard:
            break
        time.sleep(0.1)
    if key:
        check("on: the app's move arrives as a real one", "real" in heard, str(heard))
    else:
        # macOS keeps a test run from taking the front; WebKit takes a real
        # move only into the key window, so this one can't be checked here.
        print("skip on: the app's move arrives as a real one  (the window isn't key in this run)")

    other = sv.sp("open", url="about:blank")
    behind = poll(lambda: row(tab), lambda page: not page["inWindow"])
    check("tab switch: the presence page is detached",
          other["activeID"] != tab and not behind["inWindow"], str(behind))
    check("tab switch: the detached page can keep running",
          behind.get("runsWhenDetached") is True, str(behind))
    check("tab switch: automatic sleep keeps it awake",
          behind["awakeReason"] == "Spoof Mode", behind["awakeReason"])
    heartbeat.clear()
    check("tab switch: the detached page sends a heartbeat on its own", heartbeat.wait(8))
    sv.cmd({"do": "select", "id": tab})

    subprocess.run(["open", "-a", "Finder"])
    front = poll(foreground_owner, lambda owner: owner == "com.apple.finder")
    if front == "com.apple.finder":
        ev(tab, "window.__moves = []; true")
        heard = poll(lambda: moves(tab), lambda heard: "script" in heard)
        check("behind another app: the page's own moves go on", "script" in heard, str(heard))
        ev(tab, """(async () => {
            try {
                window.__idlePermission = await navigator.permissions.query({name: 'idle-detection'});
                const permission = await IdleDetector.requestPermission();
                const detector = window.__detector = new IdleDetector();
                detector.onchange = () => {
                    window.__idle = [permission, __idlePermission.state, detector.userState, detector.screenState];
                };
                await detector.start({threshold: 60000});
            } catch (error) {
                window.__idle = [String(error)];
            }
        })(); true""")
        idle = poll(lambda: ev(tab, "window.__idle"), lambda state: state is not None)
        check("behind another app: idle API reports active and unlocked",
              idle == ["granted", "granted", "active", "unlocked"], str(idle))
        sv.cmd({"do": "spoof", "settings": {"focusVisibility": False}})
        retained = poll(lambda: ev(tab, """[
            JSON.parse(window.__oasisActivityPrivacy_v2.signature).focusVisibility,
            window.__detector?.userState
        ]"""), lambda state: state and state[0] is False)
        check("the detector survives an unrelated settings change", retained == [False, "active"], str(retained))
    else:
        print("skip behind another app: the page's own moves go on  (Finder didn't come to the front)")

    ev(tab, "window.__clear = window.clearInterval; window.clearInterval = () => {}; true")
    sv.cmd({"do": "spoof", "settings": {"stayActive": False}})
    signature = "JSON.parse(window.__oasisActivityPrivacy_v2.signature).stayActive"
    off = poll(lambda: ev(tab, signature), lambda active: active is False)
    check("switched off: the live document applies the setting", off is False, str(off))
    ev(tab, "window.__moves = []; true")
    time.sleep(1.5)
    heard = moves(tab)
    check("switched off: the page's moves stop", "script" not in heard, str(heard))
    idle_off = ev(tab, """[
        typeof IdleDetector, window.__detector?.userState ?? 'stopped',
        window.__idlePermission?.state ?? 'denied'
    ]""")
    check("switched off: the detector and its permission stop",
          idle_off == ["undefined", "stopped", "denied"], str(idle_off))
    check("Stay active off: Spoof Mode still keeps the tab running",
          row(tab)["runsWhenDetached"] is True)
    check("no page errors", ev(tab, "typeof window.__oasisActivityPrivacy_v2") == "object")

    ev(tab, "window.clearInterval = window.__clear; delete window.__clear; true")
    sv.cmd({"do": "spoof", "settings": {"stayActive": True}})
    on = poll(lambda: ev(tab, signature), lambda active: active is True)
    check("switched back on before parking the tab", on is True, str(on))
    ev(tab, """(() => {
        window.__parked = true;
        const state = window.__oasisActivityPrivacy_v2;
        const restore = state.restore;
        state.restore = () => {
            state.restore = restore;
            throw new Error('test: first update fails');
        };
        return true;
    })()""")
    home = sv.sp("state")["spaceID"]
    parked = sv.cmd({"do": "space", "action": "new", "name": "Other"})
    check("tab's space is parked", any(home in space for space in parked["parked"]))
    sv.cmd({"do": "spoof", "settings": {"stayActive": False}})
    sv.sp("space", spaceAction="go", spaceID=home)
    off = poll(lambda: ev(tab, signature), lambda active: active is False)
    check("switched off: the parked document applies the setting after retry",
          off is False and ev(tab, "window.__parked") is True, str(off))

    other_site = sv.sp("open", url=PAGE.replace("127.0.0.1", "localhost"))["resultID"]
    sv.cmd({"do": "wait", "id": other_site, "seconds": 20})
    ev(other_site, "window.__mark = 'before'; true")
    sv.cmd({"do": "spoof", "site": "localhost", "on": True})
    reloaded(other_site)
    sv.cmd({"do": "select", "id": tab})
    behind = poll(lambda: row(other_site), lambda page: not page["inWindow"])
    check("Spoof Mode keeps a non-Teams tab awake with Stay active off",
          not behind["inWindow"] and behind["runsWhenDetached"] and behind["awakeReason"] == "Spoof Mode",
          str(behind))

    sv.cmd({"do": "spoof", "site": "localhost", "on": False})
    restored = row(other_site)
    check("Spoof Mode off: WebKit restores its original scheduling policy",
          restored["runsWhenDetached"] is False)
finally:
    try:
        sv.cmd({"do": "spoof", "site": "127.0.0.1", "on": False, "settings": {"stayActive": False}})
    except Exception:
        pass
    sv.finish()
    server.shutdown()

print("PASS" if not failures else f"FAILED: {', '.join(failures)}")
sys.exit(1 if failures else 0)
