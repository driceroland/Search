#!/usr/bin/env python3
"""A worker that keeps asking for an app that is missing or closed is kept, in
a hidden probe (#2592).

Build first (`./build.sh debug`), then `python3 Tests/native_host_missing.py`.
It runs a copy of build/Search.app under a bundle id of its own, in a world
of its own with split_view.py's harness, started hidden; the copy, its
WebKit folders and the world are removed afterwards.

Bitwarden's worker asks for its desktop app with runtime.connectNative every
ten seconds, and without the app each try ends in "Specified native messaging
host not found". WebKit doesn't restart a worker's 30 idle seconds for that
call, and unloaded it; its one-minute alarm started it again, about once a
minute all day. With the app installed but closed, its host starts and exits
without a word, to the same end.

Here one extension's worker does the same for a host nobody registered, and
another's for a host of the probe's own that exits at once (read from the
probe world's NativeMessagingHosts folder), each with a one-minute alarm too.
No page of either is open and nothing reads their storage while they are left
alone, both at once. After `IDLE` seconds, for each:

- it is the same worker, started once, and it went on asking;
- each failure still reached it: onDisconnect, with the reason.

And the asking is all that keeps it: told to stop, it is unloaded when idle
like any other, so that after `AFTER` seconds a new one answers.
"""
import json
import os
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("native-host-missing")
BUNDLE = "com.officecommun.search.nativehostmissing"
# Registered nowhere: no browser's folder has a file of this name.
HOST = "com.officecommun.search.probe.nobody"
# Registered in the probe's own folder: an app that is closed.
CLOSED = "com.officecommun.search.probe.closed"
IDLE = int(os.environ.get("IDLE", "100"))
# Past the 30 idle seconds after which WebKit unloads a worker.
AFTER = int(os.environ.get("AFTER", "75"))
# How often the worker asks, as Bitwarden does.
EVERY = 10
work = Path(tempfile.mkdtemp(prefix="search-nativehostmissing-"))
log = work / "host.log"

def files(name, host):
    return {
        "manifest.json": json.dumps({
            "manifest_version": 3, "name": name, "version": "1.0",
            "background": {"service_worker": "bg.js"},
            "permissions": ["storage", "nativeMessaging", "alarms"],
        }),
        # Asks from the moment it starts, until a page of its own says "stop".
        # The count stays in memory and storage is written only at the start and
        # at the first failure, so the asking is all the worker does.
        "bg.js": f"""
const started = Date.now();
let asked = 0, failed = 0, timer = null, stopped = false;
function ask() {{
  asked++;
  const port = chrome.runtime.connectNative({host!r});
  port.onDisconnect.addListener(p => {{
    const why = (chrome.runtime.lastError && chrome.runtime.lastError.message) || "";
    const error = (p && p.error && p.error.message) || "";
    if (!failed++) chrome.storage.local.set({{ why, error }});
  }});
}}
chrome.storage.local.get(["starts", "stop"]).then(v => {{
  chrome.storage.local.set({{ starts: (v.starts || 0) + 1 }});
  if (v.stop || stopped) return;
  ask();
  timer = setInterval(ask, {EVERY * 1000});
}});
chrome.alarms.onAlarm.addListener(() => {{}});
chrome.alarms.get("again").then(a => a || chrome.alarms.create("again", {{ periodInMinutes: 1 }}));
chrome.runtime.onMessage.addListener((m, s, reply) => {{
  if (m === "stop") {{
    stopped = true;
    clearInterval(timer);
    chrome.storage.local.set({{ stop: true }});
  }}
  reply({{ started, asked, failed }});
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


def answered(tid, expression):
    """What a promise in page `tid` resolves to, {} if it never does."""
    key = f"__r{int(time.time() * 1000)}"
    sv.ev(tid, f"window.{key}=null;{expression}.then(v=>window.{key}=JSON.stringify(v));1")
    for _ in range(40):
        value = sv.ev(tid, f"window.{key}")
        if value:
            return json.loads(value)
        time.sleep(0.25)
    return {}


def stored(tid):
    return answered(tid, "chrome.storage.local.get(null)")


def told(tid, word):
    """The worker's answer: which one it is, and how often it has asked.
    Wakes a new worker if the one before was unloaded."""
    return answered(tid, f"chrome.runtime.sendMessage({word!r})")


def opened(ext_id):
    """A page of the extension's own, once its chrome.runtime is there."""
    tid = sv.cmd({"do": "ext-page", "id": ext_id, "path": "page.html"})["id"]
    for _ in range(40):
        try:
            if sv.ev(tid, "typeof chrome !== 'undefined' && !!chrome.runtime && document.readyState === 'complete'"):
                return tid
        except RuntimeError:
            pass
        time.sleep(0.25)
    return tid


def closed(tid):
    sv.cmd({"do": "close", "id": tid})


def loaded(name, host):
    """The id of an extension asking for `host`, loaded from its own folder."""
    folder = work / name
    folder.mkdir()
    for file, body in files(name, host).items():
        (folder / file).write_text(body)
    sv.cmd({"do": "ext-folder", "path": str(folder), "yes": True})
    for _ in range(60):
        ext = next((x for x in sv.cmd({"do": "extensions"})["extensions"] if x["name"] == name and x["loaded"]), None)
        if ext:
            return ext["id"]
        time.sleep(0.25)
    return None


def runs():
    """How often the closed app's host has been started."""
    return len(log.read_text().splitlines()) if log.exists() else 0


def main():
    t = sv.T()
    program = work / "host.sh"
    program.write_text(f"#!/bin/sh\necho run >> '{log}'\n")
    program.chmod(0o755)
    try:
        sv.APP = probe_copy()
        sv.setup()
        sv.launch()
        ids = {"missing": loaded("NativeMissing", HOST), "closed": loaded("NativeClosed", CLOSED)}
        t.ok("the extensions load", all(ids.values()), ids)
        if not all(ids.values()):
            return t
        # Now its id is known, let the second one start the closed app's host.
        hosts = Path(sv.SUPPORT) / "NativeMessagingHosts"
        hosts.mkdir(parents=True, exist_ok=True)
        (hosts / f"{CLOSED}.json").write_text(json.dumps({
            "name": CLOSED, "description": "probe", "path": str(program), "type": "stdio",
            "allowed_origins": [f"chrome-extension://{ids['closed']}/"],
        }))

        at_first = {}
        for app, ext in ids.items():
            page = opened(ext)
            first = {}
            for _ in range(40):
                at_first[app] = told(page, "how")
                first = stored(page)
                heard = at_first[app].get("failed", 0) >= at_first[app].get("asked", 1)
                if "why" in first and heard and (app == "missing" or runs()):
                    break
                time.sleep(0.5)
            closed(page)
            if app == "missing":
                why = first.get("why") or first.get("error") or ""
                t.ok("missing: the failure reaches the worker: onDisconnect, saying the host isn't found",
                     "not found" in why and at_first[app].get("failed", 0) >= 1, (first, at_first[app]))
            else:
                t.ok("closed: the host starts, and the worker hears its port go",
                     runs() >= 1 and heard, (first, at_first[app], runs()))
            t.ok(f"{app}: one worker so far", first.get("starts") == 1, first)

        # Left alone: no page of their own, nothing asked of them or of the app.
        before = runs()
        time.sleep(IDLE)
        ran = runs() - before
        quiet = {}
        for app, ext in ids.items():
            page = opened(ext)
            now = told(page, "how")
            time.sleep(1.5)
            later = stored(page)
            same = bool(now) and now.get("started") == at_first[app].get("started") and later.get("starts") == 1
            t.ok(f"{app}: after {IDLE}s of asking it is the same worker, started once", same, (at_first[app], now, later))
            t.ok(f"{app}: and it went on asking, hearing of each failure",
                 same and now["asked"] >= IDLE // EVERY and now["failed"] >= now["asked"] - 1, now)
            quiet[app] = told(page, "stop")
            time.sleep(1)
            t.ok(f"{app}: told to stop, it stops", bool(quiet[app]) and stored(page).get("stop") is True, quiet[app])
            closed(page)
        t.ok("closed: each ask started the host", ran >= IDLE // EVERY - 1, ran)

        time.sleep(AFTER)
        for app, ext in ids.items():
            page = opened(ext)
            woken = told(page, "how")
            t.ok(f"{app}: no longer asking, it is unloaded once idle: a new worker {AFTER}s on",
                 bool(woken) and woken.get("started") != quiet[app].get("started") and woken.get("asked") == 0, (quiet[app], woken))
            closed(page)
    finally:
        sv.finish()
        for kind in ("WebKit", "Caches", "HTTPStorages"):
            shutil.rmtree(Path.home() / "Library" / kind / BUNDLE, ignore_errors=True)
        shutil.rmtree(work, ignore_errors=True)
    return t


if __name__ == "__main__":
    t = main()
    t.done()
    sys.exit(1 if t.failed else 0)
