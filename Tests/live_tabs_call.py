#!/usr/bin/env python3
"""A call goes on as its page moves to the window it's picked in (Move the
page to the window you're using, Twins.takeLivePage), in a hidden probe.

Build first (`./build.sh debug`), then `python3 Tests/live_tabs_call.py`.
Same harness and pretend camera and microphone as call_background.py: the
page sends its camera to a second connection of its own, as a call site
sends it to the others, and counts what goes out.

- picked in window 2, the page on a call comes over: the same view, still
  on a call, its camera and microphone still live, frames still going out;
- picked back in window 1, the same.
"""
import subprocess
import sys
import threading
import time
from http.server import ThreadingHTTPServer, BaseHTTPRequestHandler
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("live-tabs-call")
t = sv.T()

CALL = r"""<!doctype html><title>call</title>
<video id=v autoplay playsinline muted width=320 height=240></video><script>
window.state = 'starting';
(async () => {
  try {
    const stream = await navigator.mediaDevices.getUserMedia({video: true, audio: true});
    window.stream = stream;
    document.getElementById('v').srcObject = stream;
    const a = new RTCPeerConnection(), b = new RTCPeerConnection();
    a.onicecandidate = e => e.candidate && b.addIceCandidate(e.candidate);
    b.onicecandidate = e => e.candidate && a.addIceCandidate(e.candidate);
    stream.getTracks().forEach(t => a.addTrack(t, stream));
    await a.setLocalDescription(await a.createOffer()); await b.setRemoteDescription(a.localDescription);
    await b.setLocalDescription(await b.createAnswer()); await a.setRemoteDescription(b.localDescription);
    window.pa = a; window.state = 'started';
  } catch (e) { window.state = 'error ' + e.name + ' ' + e.message; }
})();
window.sample = () => {
  window.__s = null;
  pa.getStats().then(sa => {
    const o = {t: Date.now()};
    sa.forEach(r => { if (r.type === 'outbound-rtp' && r.kind === 'video') o.sent = r.framesSent; });
    o.tracks = stream.getTracks().map(t => t.kind + ':' + t.readyState);
    window.__s = o;
  });
  return 1;
};
</script>"""


class H(BaseHTTPRequestHandler):
    def do_GET(self):
        body = CALL.encode()
        self.send_response(200); self.send_header("Content-Type", "text/html")
        self.send_header("Content-Length", str(len(body))); self.end_headers(); self.wfile.write(body)

    def log_message(self, *a): pass


srv = ThreadingHTTPServer(("127.0.0.1", 0), H)
threading.Thread(target=srv.serve_forever, daemon=True).start()
sv.BASE = f"http://127.0.0.1:{srv.server_port}"


def state(n):
    return sv.cmd({"do": "split", "action": "state", "window": n})


def tab(n):
    return next((x for x in state(n)["tabs"] if x["url"] == f"{sv.BASE}/call"), None)


def ev(n, js):
    return sv.cmd({"do": "eval", "id": tab(n)["id"], "js": js, "window": n}).get("value")


def sample(n):
    ev(n, "sample()")
    for _ in range(30):
        time.sleep(0.1)
        s = ev(n, "window.__s")
        if s: return s
    return None


def sending(n, secs=3):
    """Video frames a second going out, and the tracks, from window n."""
    a = sample(n); time.sleep(secs); b = sample(n)
    return {"rate": (b["sent"] - a["sent"]) / ((b["t"] - a["t"]) / 1000), "tracks": b["tracks"]}


def until(cond, within=6):
    end = time.time() + within
    while time.time() < end:
        if cond(): return True
        time.sleep(0.2)
    return cond()


def on_call_in(t, n, view, label):
    t.ok(f"{label}: the same view", until(lambda: (tab(n) or {}).get("web") == view), (view, tab(n)))
    t.ok(f"{label}: still on a call", until(lambda: (tab(n) or {}).get("onCall")), tab(n))
    t.ok(f"{label}: the same call, nothing loaded again", ev(n, "window.held || null") == "kept", ev(n, "window.held || null"))
    s = sending(n)
    t.ok(f"{label}: camera and microphone live", sorted(s["tracks"]) == ["audio:live", "video:live"], s)
    t.ok(f"{label}: the camera still goes out", s["rate"] > 10, s)


try:
    sv.setup(spaces=True)
    # The site's camera and microphone answered yes beforehand (Browser.askedForCapture).
    for kind in (0, 1, 2):
        subprocess.run(["defaults", "write", sv.SUITE, f"capture.{sv.BASE}|{kind}", "-bool", "true"])
    sv.launch()
    sv.page("call")
    t.ok("the call starts", until(lambda: ev(1, "window.state") == "started"), ev(1, "window.state"))
    t.ok("WebKit says it's on a call", until(lambda: (tab(1) or {}).get("onCall")), tab(1))
    view = tab(1)["web"]
    ev(1, "window.held = 'kept'")
    before = sending(1)
    t.ok("in 1: the camera goes out", before["rate"] > 10, before)

    sv.cmd({"do": "windows", "action": "new"}); time.sleep(1.5)
    sv.cmd({"do": "settings", "set": "tabs.mirror", "value": True})
    sv.cmd({"do": "settings", "set": "tabs.livePages", "value": True})
    t.ok("window 2 lists the call", until(lambda: tab(2) is not None), state(2)["tabs"])

    sv.sp("select", id=tab(2)["id"], window=2)
    on_call_in(t, 2, view, "picked in 2")
    t.ok("…window 1 says where it went", (tab(1) or {}).get("away") is True, tab(1))

    sv.sp("select", id=tab(1)["id"])
    on_call_in(t, 1, view, "back in 1")
finally:
    t.done(); sv.finish()
sys.exit(1 if t.failed else 0)
