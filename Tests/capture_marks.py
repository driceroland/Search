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
- a pause holds until it is undone from the tab: the page asking again,
  already allowed, again and again, or after stopping what it had, waits
  until both are resumed there; meanwhile no track it has or is given is
  ever live (each track's `muted` when given, and every mute and unmute
  event, recorded in the page); a new page starts with nothing paused;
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


def stays(cond, within=2):
    end = time.time() + within
    while time.time() < end:
        if not cond():
            return False
        time.sleep(0.2)
    return True


def asks(id):
    sv.ev(id, "window.got = null; 1")
    sv.ev(id, GET)
    return until(lambda: sv.ev(id, "window.got") == "ok")


def heard(id):
    """What the page's tracks said since it was last asked: 'audio given
    live', 'video unmute' and so on."""
    return json.loads(sv.ev(id, "JSON.stringify(window.heard || [])"))


def live(id):
    """Anything live the page was handed or heard of since last cleared."""
    return [x for x in heard(id) if x.endswith(" live") or x.endswith(" unmute")]


def stopall(id):
    sv.ev(id, "(window.kept || []).forEach(function (x) { x.stop(); }); 1")
    return True


def muted(id):
    return json.loads(sv.ev(id, "JSON.stringify(window.S ? [S.getVideoTracks()[0].muted, S.getAudioTracks()[0].muted] : null)"))


GET = ("window.heard = window.heard || [];"
       " navigator.mediaDevices.getUserMedia({video: true, audio: true}).then(function (s) {"
       " window.kept = window.kept || [];"
       " s.getTracks().forEach(function (x) { window.kept.push(x);"
       "  window.heard.push(x.kind + ' given ' + (x.muted ? 'muted' : 'live'));"
       "  x.addEventListener('mute', function () { window.heard.push(x.kind + ' mute'); });"
       "  x.addEventListener('unmute', function () { window.heard.push(x.kind + ' unmute'); }); });"
       " window.S = s; window.got = 'ok'; },"
       " function (e) { window.got = 'error ' + e.name; }); 1")
FORGET = "window.heard = []; 1"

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

    sv.ev(page, FORGET)
    sv.ev(page, "window.got = null; 1")
    for _ in range(3):
        sv.ev(page, GET)
    t.ok("both paused, the page asks again, three times: it waits",
         stays(lambda: sv.ev(page, "window.got") is None, within=3), sv.ev(page, "window.got"))
    t.ok("the marks stay paused", marks(page) == ("muted", "muted"), marks(page))
    t.ok("and nothing it has went live meanwhile, not for a moment",
         live(page) == [] and muted(page) == [True, True], (heard(page), muted(page)))

    sv.cmd({"do": "pause-capture", "id": page, "device": "camera", "paused": False})
    t.ok("camera resumed: live again", until(lambda: marks(page) == ("active", "muted")), marks(page))
    t.ok("its track unmuted, the microphone's not",
         until(lambda: muted(page) == [False, True]) and "audio unmute" not in heard(page), (muted(page), heard(page)))
    t.ok("the microphone still paused: the page still waits",
         stays(lambda: sv.ev(page, "window.got") is None) and marks(page) == ("active", "muted"),
         (sv.ev(page, "window.got"), marks(page)))

    sv.cmd({"do": "pause-capture", "id": page, "device": "microphone", "paused": False})
    t.ok("both resumed: what the page asked for comes", until(lambda: sv.ev(page, "window.got") == "ok"),
         sv.ev(page, "window.got"))
    t.ok("live, both marks and its new tracks",
         until(lambda: marks(page) == ("active", "active") and muted(page) == [False, False]),
         (marks(page), muted(page)))

    # The other two WebKit itself keeps until the page is on screen, as it
    # does any page asking again for what it was given, paused or not, and
    # they hold up all the tab asks after; a hidden probe's never is. Each
    # case below has a tab of its own.
    sv.sp("close", id=page)

    page = sv.page("stopped")
    sv.cmd({"do": "mute", "id": page})
    asks(page)
    until(lambda: marks(page) == ("active", "active"))
    sv.cmd({"do": "pause-capture", "id": page, "device": "microphone", "paused": True})
    until(lambda: marks(page) == ("active", "muted"))
    t.ok("the page stops all it has: the marks go",
         stopall(page) and until(lambda: marks(page) == ("none", "none")), marks(page))
    sv.ev(page, FORGET)
    sv.ev(page, "window.got = null; 1")
    sv.ev(page, GET)
    t.ok("and asks again, the microphone paused: it waits, its mark paused to resume",
         stays(lambda: sv.ev(page, "window.got") is None) and marks(page) == ("none", "muted"),
         (sv.ev(page, "window.got"), marks(page)))
    t.ok("given nothing meanwhile", heard(page) == [], heard(page))
    sv.cmd({"do": "pause-capture", "id": page, "device": "microphone", "paused": False})
    t.ok("resumed from its mark: the page has both, live",
         until(lambda: sv.ev(page, "window.got") == "ok") and until(lambda: marks(page) == ("active", "active")),
         (sv.ev(page, "window.got"), marks(page)))
    sv.sp("close", id=page)

    page = sv.page("reloaded")
    sv.cmd({"do": "mute", "id": page})
    asks(page)
    until(lambda: marks(page) == ("active", "active"))
    sv.cmd({"do": "pause-capture", "id": page, "device": "camera", "paused": True})
    until(lambda: marks(page) == ("muted", "active"))
    sv.ev(page, "window.got = null; 1")
    sv.ev(page, GET)
    t.ok("paused, the page asking waits", stays(lambda: sv.ev(page, "window.got") is None), sv.ev(page, "window.got"))
    sv.ev(page, "location.reload(); 1")
    t.ok("a new page: the marks go", until(lambda: marks(page) == ("none", "none")), marks(page))
    sv.cmd({"do": "mute", "id": page})
    t.ok("and nothing it asks for is paused",
         until(lambda: asks(page)) and until(lambda: marks(page) == ("active", "active")), marks(page))
    stopall(page)
    until(lambda: marks(page) == ("none", "none"))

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
