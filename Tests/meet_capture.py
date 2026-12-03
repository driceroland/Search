#!/usr/bin/env python3
"""Google Meet's camera and microphone on a site you always allow, and a
page asking for both at once, in a hidden probe (#1905, idea 1595).

Build first (`./build.sh`), then `python3 Tests/meet_capture.py`. Meet, told
it is Chrome, goes by navigator.permissions: on "prompt" it waits for a click
on each of its buttons before it looks for the camera and microphone, at
every call. A site always allowed both hears "granted" from the start, with
the devices named (enumerateDevices), and gets them with no question; a page
asking for the camera and the microphone apart, at the same moment, has both
asked, the second after the first is answered. WebKit's pretend camera and
microphone only; nothing shown, no sound.
"""
import json
import subprocess
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("meet-capture")
t = sv.T()
OTHER = sv.BASE.replace("127.0.0.1", "localhost")


def until(cond, within=6):
    end = time.time() + within
    while time.time() < end:
        try:
            if cond(): return True
        except Exception:
            pass
        time.sleep(0.2)
    return cond()


QUERY = ("window.Q = {};"
         "['camera','microphone'].forEach(function (n) { navigator.permissions.query({name: n}).then(function (s) { Q[n] = s.state; }); });"
         "navigator.mediaDevices.enumerateDevices().then(function (l) { Q.named = l.some(function (d) {"
         " return d.kind !== 'audiooutput' && d.label !== '' && d.deviceId !== ''; }); }); 1")


def states(id):
    sv.ev(id, QUERY)
    until(lambda: json.loads(sv.ev(id, "JSON.stringify(Q)")).keys() >= {"camera", "microphone", "named"}, 4)
    return json.loads(sv.ev(id, "JSON.stringify(Q)"))


def get(id, name, constraints):
    sv.ev(id, f"window['{name}'] = 'pending'; navigator.mediaDevices.getUserMedia({constraints}).then(function (s) {{"
              f" window['{name}'] = s.getTracks().map(function (x) {{ return x.kind; }}).sort().join('+');"
              f" s.getTracks().forEach(function (x) {{ x.stop(); }}); }}, function (e) {{ window['{name}'] = 'error ' + e.name; }}); 1")


def got(id, name): return sv.ev(id, f"window['{name}']")


asking = lambda: sv.cmd({"do": "notifications"}).get("asking", "")

try:
    sv.setup(splitView=False)
    # 127.0.0.1 stands in for meet.google.com (MeetPiP.testHostKey), its
    # camera and microphone always allowed; localhost: nothing answered.
    subprocess.run(["defaults", "write", sv.SUITE, "meetPiP.testHost", "127.0.0.1"])
    subprocess.run(["defaults", "write", sv.SUITE, "meet.pip", "-bool", "true"])
    for kind in ("0", "1", "2"):
        subprocess.run(["defaults", "write", sv.SUITE, f"capture.{sv.BASE}|{kind}", "-bool", "true"])
    sv.launch()

    # Meet's home page holds no call: nothing is taken to name the devices.
    home = sv.sp("open", url=f"{sv.BASE}/")["resultID"]; time.sleep(0.7)
    q = states(home)
    t.ok("Meet's home page: 'granted', but no device taken to name them", q == {"camera": "granted", "microphone": "granted", "named": False}, q)

    meet = sv.page("meet")
    q = states(meet)
    t.ok("Meet, always allowed both: 'granted' for both, and its list of devices named before it asks", q == {"camera": "granted", "microphone": "granted", "named": True}, q)
    t.ok("with no question from Search", asking() == "", asking())
    again = sv.page("again")
    q = states(again)
    t.ok("the next call's page too", q == {"camera": "granted", "microphone": "granted", "named": True}, q)

    # A site not Meet, never answered: as before, and the microphone and the
    # camera asked for apart, at once, are both asked, one after the other.
    fresh = sv.sp("open", url=f"{OTHER}/fresh")["resultID"]; time.sleep(0.7)
    q = states(fresh)
    t.ok("a site never answered hears 'prompt', nothing named", q == {"camera": "prompt", "microphone": "prompt", "named": False}, q)
    get(fresh, "mic", "{audio: true}")
    get(fresh, "cam", "{video: true}")
    t.ok("Search asks about the first one", until(lambda: asking() != "", 10), asking())
    first = asking()
    time.sleep(0.7)
    sv.cmd({"do": "answer", "with": "always"})
    t.ok("then about the other, rather than refusing it unasked", until(lambda: asking() not in ("", first), 10),
         (first, asking(), got(fresh, "mic"), got(fresh, "cam")))
    time.sleep(0.7)
    sv.cmd({"do": "answer", "with": "always"})
    t.ok("both given", until(lambda: got(fresh, "mic") == "audio" and got(fresh, "cam") == "video", 10), (got(fresh, "mic"), got(fresh, "cam")))
    other = sv.sp("open", url=f"{OTHER}/other")["resultID"]; time.sleep(0.7)
    q = states(other)
    t.ok("not Meet: still 'prompt' until the page has them (idea 1440)", q == {"camera": "prompt", "microphone": "prompt", "named": False}, q)
    get(other, "both", "{video: true, audio: true}")
    t.ok("and let straight in when it asks", until(lambda: got(other, "both") == "audio+video", 8) and asking() == "", (got(other, "both"), asking()))
finally:
    t.done(); sv.finish()
sys.exit(1 if t.failed else 0)
