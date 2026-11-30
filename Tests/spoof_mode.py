#!/usr/bin/env python3
"""Spoof Mode (Spoof.swift), checked in the real app in a hidden probe.

Build first (`./build.sh`), then `python3 Tests/spoof_mode.py`. The app is
started hidden in a world of its own, driven through ./bench's socket, and
quit; its settings and files are removed afterwards.

What it checks, on a local page with a cross-origin frame:
- off: the page sees WebKit's own identity, nothing patched;
- on for the site: the page and its cross-origin frame see the spoofed
  identity (navigator, userAgentData, window.chrome) and the server sees the
  spoofed User-Agent header; focus, visibility and fullscreen are locked;
- keys: a shortcut outside a text box never reaches the page's listeners,
  a character typed into a text box does;
- a feature switch changes the live page and its frame without a reload,
  and every script evaluation into a frame succeeds (no failed scripts);
- getDisplayMedia is the Spoof Mode bridge, refusing a page that isn't HTTPS;
- off again: the page reloads unpatched.
No page error is raised by any of it.
"""
import sys
import threading
import time
from http.server import ThreadingHTTPServer, BaseHTTPRequestHandler
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("spoof-tests")

seen_agents = []


class Page(BaseHTTPRequestHandler):
    def do_GET(self):
        seen_agents.append((self.path, self.headers.get("User-Agent", "")))
        port = self.server.server_port
        if self.path.startswith("/page"):
            body = f"""<!doctype html><title>spoof probe</title>
<script>
window.__errors = [];
addEventListener('error', e => __errors.push(String(e.message)));
addEventListener('unhandledrejection', e => __errors.push('rejection: ' + String(e.reason)));
window.__keys = [];
document.addEventListener('keydown', e => __keys.push(e.key));
window.__frame = null;
addEventListener('message', e => {{ if (e.data && e.data.probe) window.__frame = e.data; }});
function askFrame() {{ document.querySelector('iframe').contentWindow.postMessage('report', '*'); }}
</script>
<input id=box>
<iframe src="http://localhost:{port}/frame"></iframe>""".encode()
        elif self.path.startswith("/frame"):
            body = b"""<!doctype html><script>
function report() {
  parent.postMessage({probe: true, ua: navigator.userAgent, platform: navigator.platform,
    hidden: document.hidden, focus: document.hasFocus(),
    state: !!window.__oasisActivityPrivacy_v2,
    signature: window.__oasisActivityPrivacy_v2 ? window.__oasisActivityPrivacy_v2.signature : ''}, '*');
}
addEventListener('message', e => { if (e.data === 'report') report(); });
report();
</script>"""
        else:
            body = b"<!doctype html><title>other</title>"
        self.send_response(200)
        self.send_header("Content-Type", "text/html")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *a):
        pass


server = ThreadingHTTPServer(("127.0.0.1", 0), Page)
threading.Thread(target=server.serve_forever, daemon=True).start()
PORT = server.server_port
PAGE = f"http://127.0.0.1:{PORT}/page"

failures = []


def check(name, ok, detail=""):
    print(("ok   " if ok else "FAIL ") + name + (f"  ({detail})" if detail and not ok else ""))
    if not ok:
        failures.append(name)


def ev(tab, js):
    return sv.cmd({"do": "eval", "id": tab, "js": js}).get("value")


def spoof(**f):
    return sv.cmd({"do": "spoof", **f})


def wait(tab):
    sv.cmd({"do": "wait", "id": tab, "seconds": 20})
    time.sleep(0.8)


def frame(tab):
    ev(tab, "askFrame(); true")
    for _ in range(30):
        value = ev(tab, "window.__frame && JSON.stringify(window.__frame)")
        if value:
            import json
            return json.loads(value)
        time.sleep(0.1)
    return {}


def reloaded(tab, before):
    """Until the page is a new document (Spoof Mode reloads on a toggle)."""
    for _ in range(100):
        try:
            if ev(tab, "window.__mark") != before:
                break
        except Exception:
            pass
        time.sleep(0.1)
    wait(tab)


try:
    sv.setup(**{"privacy.httpsFirst": False})
    sv.launch()
    spoof(site="127.0.0.1", on=False)
    tab = sv.cmd({"do": "open", "url": PAGE})["id"]
    wait(tab)

    # Off: WebKit's own identity.
    ua = ev(tab, "navigator.userAgent")
    check("off: page sees Safari's User-Agent", "Safari/" in ua and "Chrome" not in ua, ua)
    check("off: nothing patched", ev(tab, "!!window.__oasisActivityPrivacy_v2") is False)
    check("off: frame unpatched", frame(tab).get("state") is False)

    # On for the website: the toggle reloads the page.
    ev(tab, "window.__mark = 'before'; true")
    state = spoof(site="127.0.0.1", on=True)
    check("site listed", any(s["host"] == "127.0.0.1" for s in state["sites"]))
    reloaded(tab, "before")
    expected = state["userAgent"]
    ua = ev(tab, "navigator.userAgent")
    check("on: page sees the spoofed User-Agent", ua == expected, ua)
    check("on: navigator.platform is Win32", ev(tab, "navigator.platform") == "Win32")
    check("on: userAgentData says Windows",
          ev(tab, "navigator.userAgentData && navigator.userAgentData.platform") == "Windows")
    check("on: window.chrome exists", ev(tab, "!!(window.chrome && window.chrome.app)") is True)
    check("on: vendor is Google", ev(tab, "navigator.vendor") == "Google Inc.")
    page_agents = [a for p, a in seen_agents if p.startswith("/page")]
    check("on: server got the spoofed User-Agent header", page_agents and page_agents[-1] == expected,
          page_agents[-1] if page_agents else "none")
    check("on: document always visible", ev(tab, "document.visibilityState") == "visible"
          and ev(tab, "document.hidden") is False)
    check("on: document always focused", ev(tab, "document.hasFocus()") is True)
    check("on: fullscreen reported", ev(tab, "!!document.fullscreenElement && document.fullscreenEnabled") is True)
    check("on: screen size follows the page",
          ev(tab, "screen.width === innerWidth && screen.height === innerHeight && outerWidth === innerWidth") is True)
    check("on: blur events hidden",
          ev(tab, "(() => { let n = 0; addEventListener('blur', () => n++); dispatchEvent(new Event('blur')); return n; })()") == 0)
    f = frame(tab)
    check("on: cross-origin frame spoofed", f.get("state") is True and f.get("ua") == expected, str(f))
    check("on: cross-origin frame focused and visible", f.get("focus") is True and f.get("hidden") is False, str(f))
    frame_agents = [a for p, a in seen_agents if p.startswith("/frame")]
    check("on: frame request carried the spoofed header", frame_agents and frame_agents[-1] == expected)

    # Keys: a shortcut on the page is hidden; a character in a text box isn't.
    ev(tab, "window.__keys = []; document.activeElement && document.activeElement.blur(); true")
    sv.cmd({"do": "key", "id": tab, "code": 0, "text": "a", "mods": ["control"]})
    time.sleep(0.4)
    check("keys: shortcut hidden from listeners", ev(tab, "window.__keys.length") == 0, str(ev(tab, "JSON.stringify(window.__keys)")))
    ev(tab, "document.getElementById('box').focus(); window.__keys = []; true")
    sv.cmd({"do": "key", "id": tab, "text": "x"})
    time.sleep(0.4)
    check("keys: typed character reaches the page", ev(tab, "JSON.stringify(window.__keys)") == '["x"]',
          str(ev(tab, "JSON.stringify(window.__keys)")))
    check("keys: typing itself works", ev(tab, "document.getElementById('box').value") == "x")

    # A feature switch: applied live, in the frame too, without a reload.
    ev(tab, "window.__mark = 'live'; true")
    before = frame(tab).get("signature")
    spoof(settings={"focusVisibility": False})
    time.sleep(1.0)
    check("live: no reload for a feature change", ev(tab, "window.__mark") == "live")
    check("live: page follows the switch",
          '"focusVisibility":false' in (ev(tab, "window.__oasisActivityPrivacy_v2.signature") or ""))
    after = frame(tab).get("signature")
    check("live: cross-origin frame follows the switch (script reached it)",
          after != before and '"focusVisibility":false' in (after or ""), f"{before} -> {after}")
    spoof(settings={"focusVisibility": True, "browser": "firefox", "platform": "linux64"})
    time.sleep(1.0)
    check("live: identity change reaches the page",
          "Firefox" in ev(tab, "navigator.userAgent") and ev(tab, "navigator.platform") == "Linux x86_64"
          and ev(tab, "'userAgentData' in navigator ? navigator.userAgentData === undefined : true") is True)
    spoof(settings={"browser": "chrome", "platform": "win64"})

    # Screen sharing: the bridge is there, and an HTTP page is refused.
    check("share: supported constraints include displaySurface",
          ev(tab, "navigator.mediaDevices.getSupportedConstraints().displaySurface") is True)
    refusal = ev(tab, """(() => { window.__share = 'pending';
        navigator.mediaDevices.getDisplayMedia({video: true}).then(() => window.__share = 'granted',
          e => window.__share = e.name + ': ' + e.message); return true; })()""")
    time.sleep(0.5)
    share = ev(tab, "window.__share")
    check("share: http page refused by the bridge", share.startswith("NotAllowedError") and "HTTPS" in share, share)

    errors = ev(tab, "JSON.stringify(window.__errors)")
    check("no page errors while spoofed", errors == "[]", errors)

    # Off again: the page reloads unpatched.
    ev(tab, "window.__mark = 'on'; true")
    spoof(site="127.0.0.1", on=False)
    reloaded(tab, "on")
    ua = ev(tab, "navigator.userAgent")
    check("off again: Safari identity back", "Safari/" in ua and "Chrome" not in ua, ua)
    check("off again: nothing patched", ev(tab, "!!window.__oasisActivityPrivacy_v2") is False)
    page_agents = [a for p, a in seen_agents if p.startswith("/page")]
    check("off again: server got Safari's header", "Chrome" not in page_agents[-1], page_agents[-1])
    check("off again: frame unpatched", frame(tab).get("state") is False)
    check("no page errors after", ev(tab, "JSON.stringify(window.__errors)") == "[]")
finally:
    sv.finish()

print()
print(f"{len(failures)} failed" if failures else "all passed")
sys.exit(1 if failures else 0)
