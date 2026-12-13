#!/usr/bin/env python3
"""An alert from a tab behind never stops a call in the same process.

Build first (`./build.sh`), then `python3 Tests/background_alert_call.py`. It
uses the split suite's harness: started hidden, no window made or shown,
removed afterwards. The camera and microphone are WebKit's pretend ones (test
runs only, see ExtensionCapture.mockDevices).

WebKit runs a page and a page it opened with window.open in one process. A
call joined that way (Google Meet from Google Calendar's Join button) shares
its opener's process, and an alert() the opener raises from behind waits
there, unanswered, until you go to its tab: the whole process waits with it,
so the call froze, picture and sound, at Calendar's "starts in 1 minute"
reminder (Calendar's notifications set to Alerts). An alert has no answer to
give, so a page sharing its process with a call is answered at once; the
message is still shown over its page when you go to its tab.
"""
import json
import socket
import subprocess
import sys
import threading
import time
from http.server import ThreadingHTTPServer, BaseHTTPRequestHandler
from pathlib import Path
from urllib.parse import urlparse

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("bld-alert-call")
t = sv.T()

OPENER = r"""<!doctype html><title>calendar</title>
<button id=join onclick="window.open('/call')" style="position:fixed;inset:0;width:100%;height:100%">join</button>"""
CALL = r"""<!doctype html><title>call</title>
<video id=v autoplay playsinline muted width=320 height=240></video><script>
window.ticks = 0; setInterval(() => ticks++, 100);
window.state = 'starting';
navigator.mediaDevices.getUserMedia({video: true, audio: true})
  .then(s => { window.stream = s; document.getElementById('v').srcObject = s; window.state = 'started'; })
  .catch(e => { window.state = 'error ' + e.name; });
</script>"""
PLAIN = "<!doctype html><title>%s</title>"


class H(BaseHTTPRequestHandler):
    def do_GET(self):
        name = self.path.strip("/")
        body = (OPENER if name == "cal" else CALL if name == "call" else PLAIN % name).encode()
        self.send_response(200); self.send_header("Content-Type", "text/html")
        self.send_header("Content-Length", str(len(body))); self.end_headers(); self.wfile.write(body)

    def log_message(self, *a): pass


srv = ThreadingHTTPServer(("127.0.0.1", 0), H)
threading.Thread(target=srv.serve_forever, daemon=True).start()
sv.BASE = f"http://127.0.0.1:{srv.server_port}"


def state(): return sv.sp("state")
def tab(id): return next(x for x in state()["tabs"] if x["id"] == id)
def by_path(path): return next((x["id"] for x in state()["tabs"] if urlparse(x["url"]).path == path), None)
def process(id): return next(x for x in sv.cmd({"do": "tabs"})["tabs"] if x["id"] == id).get("process", 0)
def asked(): return sv.cmd({"do": "probe"})["dialogs"]


def answers(id, js, within=4):
    """The page's answer, or None when its process gives none in time: a
    process stopped on an alert answers nothing (sv.ev would wait 30 s)."""
    with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as c:
        c.settimeout(within)
        try:
            c.connect(sv.SOCK); c.sendall(json.dumps({"do": "eval", "id": id, "js": js}).encode() + b"\n")
            data = b""
            while True:
                ch = c.recv(65536)
                if not ch: break
                data += ch
        except socket.timeout:
            return None
    return json.loads(data.split(b"\n", 1)[0] or b"{}").get("value")


def until(cond, within=6):
    end = time.time() + within
    while time.time() < end:
        if cond(): return True
        time.sleep(0.2)
    return cond()


try:
    sv.setup()
    # The site's camera and microphone answered yes beforehand (Browser.askedForCapture).
    for kind in (0, 1, 2):
        subprocess.run(["defaults", "write", sv.SUITE, f"capture.{sv.BASE}|{kind}", "-bool", "true"])
    sv.launch()

    cal = sv.page("cal")
    sv.cmd({"do": "tap", "id": cal, "selector": "#join"}); time.sleep(1.5)
    call = by_path("/call")
    t.ok("the button opens the call in a tab", call is not None, [x["url"] for x in state()["tabs"]])
    t.ok("the call starts", until(lambda: sv.ev(call, "window.state") == "started"), sv.ev(call, "window.state"))
    t.ok("WebKit says the tab is on a call", until(lambda: tab(call)["onCall"]), tab(call))
    t.ok("the call is in front, its opener behind", state()["activeID"] == call, state()["activeID"])
    pids = (process(cal), process(call))
    t.ok("opener and call share one WebKit process", pids[0] > 0 and pids[0] == pids[1], pids)

    # How fast the call's page goes with nothing asked: a hidden probe's
    # window is never on screen, so WebKit slows its timers.
    a = sv.ev(call, "ticks"); time.sleep(3); calm = (sv.ev(call, "ticks") - a) / 3
    t.ok("the call's page goes on with nothing asked", calm > 0, calm)

    # The opener, behind, raises its reminder.
    before = len(asked())
    sv.ev(cal, "setTimeout(() => { alert('Meeting starts in 1 minute'); window.after = 1 }, 100); 1")
    t.ok("the alert is held for its tab behind", until(lambda: state()["held"].get(cal) == 1), state()["held"])
    t.ok("…not shown over the call", len(asked()) == before, asked())
    a = answers(call, "ticks"); time.sleep(3); b = answers(call, "ticks")
    t.ok("the call's page keeps going as fast", a is not None and b is not None and (b - a) / 3 >= calm / 2,
         (a, b, calm))
    t.ok("the camera is still live", answers(call, "stream.getVideoTracks()[0].readyState") == "live")
    t.ok("the opener went on past its alert", answers(cal, "window.after") == 1)

    # Its tab picked: the reminder is shown there, once.
    sv.sp("select", id=cal); time.sleep(1)
    # A test run writes down the alert's title, the site asking.
    t.ok("picked, the alert is shown over its page, once", asked()[before:] == ["127.0.0.1"], asked()[before:])
    t.ok("…and nothing is left held", state()["held"] == {}, state()["held"])

    # The call over, the opener's alert waits for its tab as before.
    sv.ev(call, "stream.getTracks().forEach(t => t.stop()); 1")
    sv.sp("select", id=call)
    t.ok("the call ends", until(lambda: not tab(call)["onCall"]), tab(call))
    before = len(asked())
    sv.ev(cal, "window.after = 0; setTimeout(() => { alert('Later'); window.after = 2 }, 100); 1")
    t.ok("no call: the alert is held for its tab", until(lambda: state()["held"].get(cal) == 1), state()["held"])
    sv.sp("select", id=cal); time.sleep(1)
    t.ok("picked, shown then answered", asked()[before:] == ["127.0.0.1"] and sv.ev(cal, "window.after") == 2,
         (asked()[before:], sv.ev(cal, "window.after")))
finally:
    sv.finish()
    t.done()
    srv.shutdown()
sys.exit(1 if t.failed else 0)
