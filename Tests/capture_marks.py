#!/usr/bin/env python3
"""A tab using the camera or the microphone says so, and each can be paused
(#870, #2023), in a hidden probe.

Build first (`./build.sh`), then `python3 Tests/capture_marks.py`. WebKit's
pretend camera and microphone only, both already allowed for the probe's
site: nothing shown, no sound, no question asked.

- before the page asks: no marks;
- the page has both: both marks live;
- paused from the tab: the mark says paused and the page's track is muted,
  while the other stays live; resumed: live again, the track unmuted;
- the page stops its tracks: the marks go;
- a tab closed while capturing ends it (its marks with it).
"""
import json
import subprocess
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("capture-marks")
t = sv.T()


def until(cond, within=8):
    end = time.time() + within
    while time.time() < end:
        try:
            if cond():
                return True
        except Exception:
            pass
        time.sleep(0.2)
    return cond()


def marks(id):
    tab = next((x for x in sv.cmd({"do": "tabs"})["tabs"] if x["id"] == id), {})
    return tab.get("camera"), tab.get("microphone")


def muted(id):
    return json.loads(sv.ev(id, "JSON.stringify(window.S ? [S.getVideoTracks()[0].muted, S.getAudioTracks()[0].muted] : null)"))


GET = ("navigator.mediaDevices.getUserMedia({video: true, audio: true}).then(function (s) { window.S = s; window.got = 'ok'; },"
       " function (e) { window.got = 'error ' + e.name; }); 1")

try:
    sv.setup(splitView=False)
    for device in ("0", "1"):
        subprocess.run(["defaults", "write", sv.SUITE, f"capture.{sv.BASE}|{device}", "-bool", "true"])
    sv.launch()

    page = sv.page("call")
    sv.cmd({"do": "mute", "id": page})
    t.ok("before the page asks: no marks", marks(page) == ("none", "none"), marks(page))

    sv.ev(page, GET)
    t.ok("the page gets the pretend camera and microphone", until(lambda: sv.ev(page, "window.got") == "ok"),
         sv.ev(page, "window.got"))
    t.ok("both marks live", until(lambda: marks(page) == ("active", "active")), marks(page))

    sv.cmd({"do": "pause-capture", "id": page, "device": "camera", "paused": True})
    t.ok("camera paused: its mark says so, the microphone stays live",
         until(lambda: marks(page) == ("muted", "active")), marks(page))
    t.ok("the page's camera track is muted, its microphone's isn't", until(lambda: muted(page) == [True, False]), muted(page))

    sv.cmd({"do": "pause-capture", "id": page, "device": "microphone", "paused": True})
    t.ok("microphone paused too", until(lambda: marks(page) == ("muted", "muted")), marks(page))

    sv.cmd({"do": "pause-capture", "id": page, "device": "camera", "paused": False})
    t.ok("camera resumed: live again", until(lambda: marks(page) == ("active", "muted")), marks(page))
    t.ok("and its track unmuted", until(lambda: muted(page) == [False, True]), muted(page))

    sv.ev(page, "S.getTracks().forEach(function (x) { x.stop(); }); 1")
    t.ok("the page stops its tracks: the marks go", until(lambda: marks(page) == ("none", "none")), marks(page))

    other = sv.page("again")
    sv.cmd({"do": "mute", "id": other})
    sv.ev(other, GET)
    t.ok("another tab's marks come up", until(lambda: marks(other) == ("active", "active")), marks(other))
    sv.sp("close", id=other)
    t.ok("closed: the tab is gone, and nothing captures",
         until(lambda: all(x["id"] != other for x in sv.cmd({"do": "tabs"})["tabs"])))
finally:
    t.done(); sv.finish()
sys.exit(1 if t.failed else 0)
