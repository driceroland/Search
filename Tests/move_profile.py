#!/usr/bin/env python3
"""A space, and tabs, moved to another profile (MoveProfile.swift): which
cookies their pages are sent with, in a hidden probe.

Build first (`./build.sh`), then `python3 Tests/move_profile.py`. It uses
split_view.py's harness, as profiles.py does: every window is made while the
app is hidden, and the run stops if one reaches the screen.

Checked here: a moved space's page asks with the other profile's cookie and
never with the one it had; a space with sign-ins of its own starts with
none; a moved tab the same; nothing is asked for with the old cookie after
the move; cancelling moves nothing; all of it survives a relaunch.
"""
import sys
import threading
import time
from http.server import ThreadingHTTPServer, BaseHTTPRequestHandler
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("move-prof")
asked = []  # (path, Cookie header), in order


class Site(BaseHTTPRequestHandler):
    def do_GET(self):
        asked.append((self.path, self.headers.get("Cookie") or ""))
        self.send_response(200); self.send_header("Content-Type", "text/html")
        if self.path.startswith("/set"):
            self.send_header("Set-Cookie", f"who={self.path.split('v=')[1]}; Path=/; Max-Age=3600")
        body = f"<!doctype html><title>{self.path.strip('/')}</title><p>{self.path}".encode()
        self.send_header("Content-Length", str(len(body))); self.send_header("Cache-Control", "no-store")
        self.end_headers(); self.wfile.write(body)

    def log_message(self, *a): pass


srv = ThreadingHTTPServer(("127.0.0.1", 0), Site)
threading.Thread(target=srv.serve_forever, daemon=True).start()
SITE = f"http://127.0.0.1:{srv.server_port}"


def c(req, window=None): return sv.cmd({**req, "window": window} if window else req)
def space(action, window=None, **f): return c({"do": "space", "action": action, **f}, window)
def profile(action="list", window=None, **f): return c({"do": "profile", "action": action, **f}, window)


def open_tab(path, window=None):
    r = c({"do": "split", "action": "open", "url": SITE + path}, window)["resultID"]
    time.sleep(1.2)
    return r


def windows(t, label):
    all = c({"do": "windows"})["windows"]
    shown = [w for w in all if w["shown"]]
    t.ok(f"no window on screen ({label})", not shown, shown)
    if shown:
        sv.quit(); sys.exit("a window reached the screen: stopped")
    return all


def sent(path, since, within=8):
    until = time.time() + within
    while time.time() < until:
        got = [cookie for p, cookie in asked[since:] if p == path]
        if got: return got
        time.sleep(0.1)
    return []


def names(window=None): return [s["name"] for s in space("list", window)["spaces"]]


def go(name, window):
    space("go", window, index=names(window).index(name) + 1); time.sleep(1.5)


def main():
    t = sv.T()
    try:
        sv.setup(sidebar=True, **{"spaces": True})
        sv.launch()
        c({"do": "ui", "confirm": True})
        windows(t, "start")
        t.ok("one profile: no Move to Profile in the menu",
             not any(i["title"] == "Move to Profile" for i in space("list")["menu"]))
        open_tab("/set?v=personal")
        profile("new", name="Job")
        profile("window", name="Job"); time.sleep(1.5)
        windows(t, "the second profile")
        job = 2
        open_tab("/set?v=job", job)
        menu = {i["title"]: i for i in space("list", job)["menu"]}
        t.ok("a profile's last space can't go", menu["Move to Profile"]["enabled"] is False and not menu["Move to Profile"]["submenu"], menu["Move to Profile"])

        space("new", 1, name="Work"); time.sleep(1)
        open_tab("/work", 1)
        t.ok("before: Work has Personal's cookie", sent("/work", 0) == ["who=personal"], sent("/work", 0))
        menu = {i["title"]: i for i in space("list", 1)["menu"]}
        t.ok("its menu offers the other profile", menu["Move to Profile"]["submenu"] == ["Job…"], menu["Move to Profile"])

        c({"do": "ui", "confirm": False})
        space("toprofile", 1, profile="Job"); time.sleep(1)
        t.ok("cancelled: nothing moved", "Work" in names(1) and "Work" not in names(job), (names(1), names(job)))

        c({"do": "ui", "confirm": True})
        mark = len(asked)
        space("toprofile", 1, profile="Job"); time.sleep(1.5)
        t.ok("moved: gone from Personal, once in Job", "Work" not in names(1) and names(job).count("Work") == 1, (names(1), names(job)))
        go("Work", job)
        t.ok("its page asks with Job's cookie, never Personal's", set(sent("/work", mark)) == {"who=job"}, sent("/work", mark))

        # A space signed out of the others.
        space("new", 1, name="Alone", fresh=True); time.sleep(1)
        open_tab("/set?v=alone", 1); open_tab("/alone", 1)
        t.ok("before: Alone has its own cookie", sent("/alone", 0) == ["who=alone"], sent("/alone", 0))
        mark = len(asked)
        space("toprofile", 1, profile="Job"); time.sleep(2.5)
        go("Alone", job)
        t.ok("moved: still apart, and signed out", set(sent("/alone", mark)) == {""}, sent("/alone", mark))
        own = [s["own"] for s in space("list", job)["spaces"] if s["name"] == "Alone"]
        t.ok("with sign-ins of its own there", own == [True], own)

        # A tab.
        open_tab("/tab", 1)
        mark = len(asked)
        space("toprofile", 1, profile="Job", to="Work", urls=[SITE + "/tab"]); time.sleep(1.5)
        go("Work", job)
        urls = {x["url"]: x["id"] for x in sv.cmd({"do": "split", "action": "state", "window": job})["tabs"]}
        t.ok("the tab is in Job's Work", SITE + "/tab" in urls, list(urls))
        left = [x["url"] for x in sv.cmd({"do": "split", "action": "state", "window": 1})["tabs"]]
        t.ok("and no longer in Personal", SITE + "/tab" not in left, left)
        if SITE + "/tab" in urls:
            c({"do": "split", "action": "select", "id": urls[SITE + "/tab"]}, job); time.sleep(1.5)
        t.ok("it asks with Job's cookie", set(sent("/tab", mark)) == {"who=job"}, sent("/tab", mark))
        t.ok("nothing that moved was asked for with an old cookie",
             not [a for a in asked[mark:] if a[0] in ("/tab", "/work", "/alone") and a[1] not in ("who=job", "")], asked[mark:])

        sv.quit(); time.sleep(1); sv.launch(); time.sleep(2)
        windows(t, "relaunched")
        per = {p["name"]: p["spaces"] for p in profile()["profiles"]}
        t.ok("relaunched: each space where it went", per["Job"].count("Work") == 1 and "Alone" in per["Job"] and not {"Work", "Alone"} & set(per["Personal"]), per)
    finally:
        t.done(); sv.finish()
    sys.exit(1 if t.failed else 0)


if __name__ == "__main__":
    main()
