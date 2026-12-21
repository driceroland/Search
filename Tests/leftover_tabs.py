#!/usr/bin/env python3
"""Close the leftover tab when a link opens an app, in a hidden probe.

Build first (`./build.sh`), then `python3 Tests/leftover_tabs.py`.

A meeting link's page — Zoom's, Teams' — or an app's sign-in only sends you
on to an app. With Settings › Tabs › Close the leftover tab when a link
opens an app on, a tab a link opened goes once the app has the link: a small
window or a tab for a link from another app, a tab a page's link opened.
A tab you opened yourself stays, as does one lifted into a small window, and
a phone link leaves its page be.

Here /meeting hands x-apple.systempreferences: (System Settings, there on
every Mac) on as it loads, and /call a tel: link. 127.0.0.1 is
allowed to open both before launch, as the box in the Open app question
would leave it (see open_app_always.py), so no question waits. A test run
opens no other app: it says what it would have done (the probe's
`handedOff`).
"""
import subprocess
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("leftover-tabs")
t = sv.T()

SCHEME = "x-apple.systempreferences"
LINK = f"{SCHEME}:com.apple.preference.security"
# System Settings, and what opens phone links on a Mac (calls through the
# iPhone).
APPS = ["com.apple.systempreferences", "com.apple.InCallService", "com.apple.FaceTime"]
ALLOWED = [f"{SCHEME}: allowed"]
_served = sv.H.do_GET


def _get(self):
    path, _, _ = self.path.partition("?")
    pages = {
        # The page hands its link to the app as it loads, as Zoom's does.
        "/meeting": f"<title>Meeting</title><p>Launching<script>location.href = {LINK!r}</script>",
        "/call": "<title>Call</title><p>Calling<script>location.href = 'tel:+10000000000'</script>",
        "/read": "<title>Read</title><p>Nothing to hand on",
        "/invite": "<style>body{margin:0}a{display:block;width:400px;height:200px}</style>"
                   "<a id=go href=/meeting target=_blank>Join</a>",
    }
    if path not in pages: return _served(self)
    data = ("<!doctype html><meta charset=utf-8>" + pages[path]).encode()
    self.send_response(200); self.send_header("Content-Type", "text/html; charset=utf-8")
    self.send_header("Content-Length", str(len(data))); self.end_headers(); self.wfile.write(data)


sv.H.do_GET = _get


def handed(): return sv.cmd({"do": "probe"})["handedOff"]
def littles(): return sv.cmd({"do": "little", "what": "look"})["littles"]
def tabs(): return [x["url"] for x in sv.cmd({"do": "tabs"})["tabs"]]
def has(path): return any(u.startswith(f"{sv.BASE}{path}") for u in tabs())
def count(path): return len([u for u in tabs() if u.startswith(f"{sv.BASE}{path}")])


def until(check, seconds=6):
    end = time.time() + seconds
    while time.time() < end:
        if check(): return True
        time.sleep(0.2)
    return check()


def after(do, seconds=2.5):
    """What was handed on to an app while `do` ran."""
    before = len(handed())
    do(); time.sleep(seconds)
    return handed()[before:]


def linked(path): return after(lambda: sv.cmd({"do": "windows", "action": "link", "url": f"{sv.BASE}{path}"}))


def close_littles():
    for _ in littles(): sv.cmd({"do": "little", "what": "close"}); time.sleep(0.4)


def launch(little, on):
    sv.quit()
    for key, value in (("links.little", little), ("tabs.closeAfterApp", on)):
        subprocess.run(["defaults", "write", sv.SUITE, key, "-bool", "true" if value else "false"], check=True)
    sv.launch()


try:
    sv.setup()
    apps = "".join(f"<string>{a}</string>" for a in APPS)
    subprocess.run(["defaults", "write", sv.SUITE, "privacy.appSites", "-dict", "127.0.0.1", f"<array>{apps}</array>"], check=True)

    launch(little=True, on=False)
    got = linked("/meeting")
    t.ok("the page hands its link to the app", got == ALLOWED, got)
    t.ok("off: its small window stays", littles() == [f"{sv.BASE}/meeting"], littles())
    close_littles()

    launch(little=True, on=True)
    got = after(lambda: sv.cmd({"do": "field", "text": f"{sv.BASE}/meeting", "go": True}))
    t.ok("a tab you opened yourself hands it on", got == ALLOWED, got)
    t.ok("and stays: it may be the site itself, open to be used", has("/meeting"), tabs())
    got = linked("/read")
    t.ok("on: a small window that hands nothing on stays", got == [] and littles() == [f"{sv.BASE}/read"], (got, littles()))
    close_littles()
    got = linked("/meeting")
    t.ok("on: a link from another app hands it on from its small window", got == ALLOWED, got)
    t.ok("on: and its small window closes", until(lambda: littles() == []), littles())

    page = sv.cmd({"do": "open", "url": f"{sv.BASE}/invite"}); time.sleep(1.5)
    before = count("/meeting")
    got = after(lambda: sv.cmd({"do": "tap", "id": page["id"], "selector": "#go"}), 3)
    t.ok("a tab a page's link opened hands it on", got == ALLOWED, got)
    t.ok("and closes", until(lambda: count("/meeting") == before), tabs())
    t.ok("the page with the link stays", has("/invite"), tabs())

    opened = sv.cmd({"do": "open", "url": f"{sv.BASE}/read"}); time.sleep(1.5)
    sv.cmd({"do": "little", "what": "lift", "id": opened["id"]}); time.sleep(1)
    got = after(lambda: sv.cmd({"do": "little", "what": "go", "url": f"{sv.BASE}/meeting"}))
    t.ok("a tab lifted into a small window hands it on", got == ALLOWED, got)
    t.ok("and its small window stays: the tab is yours", littles() == [f"{sv.BASE}/meeting"], littles())
    close_littles()

    # Links from other apps in tabs, not small windows. The tab opened by
    # hand above comes back with the session, and stays.
    launch(little=False, on=True)
    before = count("/meeting")
    got = linked("/meeting")
    t.ok("in tabs: a link from another app hands it on", got == ALLOWED, got)
    t.ok("in tabs: and its tab closes", until(lambda: count("/meeting") == before), tabs())
    t.ok("in tabs: the tab opened by hand stays", before == 1 and count("/meeting") == 1, tabs())
    got = linked("/call")
    t.ok("in tabs: a phone link is handed on", got == ["tel: allowed"], got)
    time.sleep(1)
    t.ok("in tabs: and its page stays", has("/call"), tabs())
finally:
    sv.finish()
t.done()
