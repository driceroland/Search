#!/usr/bin/env python3
"""Peek stays with its tab (Settings › Keyboard & Mouse), in a hidden probe.

Build first (`./build.sh debug`), then `python3 Tests/peek_stays.py`. It uses
the split suite's harness in a world of its own (peek-stays): started hidden,
everything removed afterwards.

Off, with the setting turned off: another tab puts a peek away, as it
always has. On, as it is unless turned off: another tab hides it, coming
back shows it, and ⌘W on the other tab closes that tab, not the hidden
peek. A tab keeps its own peek while you open another tab's: the first
waits on its tab, and comes back with it. Closing the peek's own tab, or
going to another space, puts its peek away, so its page doesn't keep
running out of sight.
In Split View the peek stays while either page of its pair is on screen.
A hidden peek's media waits, and plays on from there when it is back in
front; the setting turned off puts a hidden peek away.
"""
import io
import math
import struct
import sys
import threading
import time
import wave
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("peek-stays")
t = sv.T()


def tone():
    """Twenty seconds of a quiet tone, as a WAV: something that plays, and
    doesn't come round to its start again while the test watches."""
    out = io.BytesIO()
    with wave.open(out, "wb") as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(8000)
        w.writeframes(b"".join(struct.pack("<h", int(800 * math.sin(i / 8000 * 2 * math.pi * 440))) for i in range(160000)))
    return out.getvalue()


class Media(BaseHTTPRequestHandler):
    """A page with a looping sound on it, played by the test, muted."""
    WAV = tone()

    def do_GET(self):
        if self.path == "/tone.wav":
            body, kind = Media.WAV, "audio/wav"
        else:
            body, kind = b"<!doctype html><title>media</title><audio id=a muted src=/tone.wav></audio>", "text/html"
        self.send_response(200); self.send_header("Content-Type", kind)
        self.send_header("Content-Length", str(len(body))); self.end_headers(); self.wfile.write(body)

    def log_message(self, *a): pass


media = ThreadingHTTPServer(("127.0.0.1", 0), Media)
threading.Thread(target=media.serve_forever, daemon=True).start()
MEDIA = f"http://127.0.0.1:{media.server_port}/media"
def in_peek(js): return sv.cmd({"do": "peek", "js": js}).get("value")
def played(): return float(in_peek("(document.getElementById('a') || {}).currentTime || 0") or 0)


def probe(): return sv.cmd({"do": "probe"})
def tabs(): return [x["id"] for x in sv.cmd({"do": "tabs"})["tabs"]]
def select(id): sv.cmd({"do": "select", "id": id}); time.sleep(0.4)
def press(code, chars, *mods): sv.cmd({"do": "press", "code": code, "chars": chars, "mods": list(mods)}); time.sleep(0.4)


def until(check, seconds=4):
    """Polled, not slept: a peek's page loads in its own time."""
    for _ in range(int(seconds * 10)):
        if check(): return True
        time.sleep(0.1)
    return False


def pair_and_a_peek():
    """Two pages side by side, and a peek from the right one."""
    # Real tabs: a bench tab never goes into a pair (Browser.canSplit).
    left, right = sv.page("left"), sv.page("right")
    sv.sp("pair", id=right, **{"with": left, "side": "right"}); time.sleep(0.4)
    if not sv.sp("state")["splits"]: raise RuntimeError("no pair made")
    sv.sp("focus", id=right); time.sleep(0.3)
    sv.cmd({"do": "peek", "url": f"{sv.BASE}/peeked"})
    until(lambda: probe()["peekShown"])
    return left, right


def two_tabs_and_a_peek():
    under = sv.cmd({"do": "open", "url": f"{sv.BASE}/under"})["id"]
    other = sv.cmd({"do": "open", "url": f"{sv.BASE}/other"})["id"]
    time.sleep(1)
    select(under)
    sv.cmd({"do": "peek", "url": f"{sv.BASE}/peeked"})
    until(lambda: probe()["peek"].endswith("/peeked"))
    return under, other


peeked = lambda st: st["peekFrom"] != ""

def parked(st, tab_id):
    """The address waiting on `tab_id`, from the probe's parked peeks."""
    for entry in st.get("parkedPeeks", []):
        if entry["from"].lower().startswith(tab_id.lower()):
            return entry["url"]
    return ""

try:
    # Off, turned off: another tab puts the peek away.
    sv.setup(**{"links.peek.stays": False}); sv.launch()
    under, other = two_tabs_and_a_peek()
    st = probe()
    t.ok("off: a peek opens over its tab", st["peek"].endswith("/peeked") and st["peekShown"], st["peek"])
    select(other)
    st = probe()
    t.ok("off: another tab puts it away", not peeked(st) and not st["peekShown"], (st["peek"], st["peekFrom"]))
    select(under)
    t.ok("off: coming back, no peek", not peeked(probe()))
    left, right = pair_and_a_peek()
    sv.sp("focus", id=left); time.sleep(0.4)
    t.ok("off: the other page of a pair puts the peek away", not peeked(probe()), probe()["peekFrom"])
    # Off too: its tab moved to another window, the peek goes rather than
    # staying over the next tab.
    sv.sp("focus", id=right); time.sleep(0.3)
    sv.cmd({"do": "peek", "url": f"{sv.BASE}/peeked"}); until(lambda: probe()["peekShown"])
    sv.sp("moveWindow", id=right); time.sleep(0.6)
    t.ok("off: its tab moved to another window, the peek goes", not peeked(probe()), probe()["peekFrom"])

    # On: the peek waits for its tab.
    sv.setup(**{"links.peek.stays": True, "spaces": True}); sv.launch()
    under, other = two_tabs_and_a_peek()
    select(other)
    st = probe()
    t.ok("on: another tab hides the peek", peeked(st) and not st["peekShown"], st)
    t.ok("on: hidden, it is still the tab's", st["peekFrom"].lower().startswith(under.lower()), (st["peekFrom"], under))
    select(under)
    st = probe()
    t.ok("on: coming back shows the same peek", st["peekShown"] and st["peek"].endswith("/peeked"), st)

    # ⌘W where the peek is hidden closes that tab, not the peek.
    third = sv.cmd({"do": "open", "url": f"{sv.BASE}/third"})["id"]; time.sleep(0.8)
    select(third)
    press(13, "w", "cmd")
    t.ok("on: ⌘W on another tab closes that tab", until(lambda: third not in tabs()), tabs())
    t.ok("on: and leaves the hidden peek", peeked(probe()), probe()["peekFrom"])
    select(under)
    t.ok("on: back on its tab, the peek is there", probe()["peekShown"])
    press(13, "w", "cmd")
    t.ok("on: ⌘W over the peek puts the peek away", until(lambda: not peeked(probe())), probe()["peekFrom"])
    t.ok("on: and keeps its tab", under in tabs(), tabs())

    # Its tab closed while hidden: the peek goes with it.
    sv.cmd({"do": "peek", "url": f"{sv.BASE}/peeked"})
    until(lambda: probe()["peekShown"])
    select(other)
    sv.cmd({"do": "close", "id": under}); time.sleep(0.4)
    t.ok("on: closing its tab puts the hidden peek away", not peeked(probe()), probe()["peekFrom"])

    # Another space: no peek left running out of sight.
    sv.cmd({"do": "peek", "url": f"{sv.BASE}/peeked"})
    until(lambda: probe()["peekShown"])
    sv.cmd({"do": "space", "action": "new", "name": "Two"}); time.sleep(0.5)
    sv.cmd({"do": "space", "action": "go", "index": 2}); time.sleep(0.8)
    t.ok("on: another space puts the peek away", not peeked(probe()), probe()["peekFrom"])

    # Split View: either page of the pair is on screen, so the peek stays.
    left, right = pair_and_a_peek()
    st = probe()
    t.ok("on: a peek from the right page of a pair", st["peekShown"] and st["peekFrom"].lower().startswith(right.lower()), st)
    sv.sp("focus", id=left); time.sleep(0.4)
    t.ok("on: the other page of the pair keeps it in front", probe()["peekShown"], probe())
    lone = sv.cmd({"do": "open", "url": f"{sv.BASE}/lone"})["id"]; time.sleep(0.8)
    select(lone)
    st = probe()
    t.ok("on: a tab out of the pair hides it", peeked(st) and not st["peekShown"], st)
    select(left)
    t.ok("on: back on the pair, it is in front again", probe()["peekShown"], probe())

    # A hidden peek's media waits, and goes on from there when it is back.
    # Without followPeek's suspend, the time ran on by 1.5 s while hidden:
    # a hidden peek's view, out of the window, is not held still by WebKit.
    home = sv.cmd({"do": "open", "url": f"{sv.BASE}/home"})["id"]
    away = sv.cmd({"do": "open", "url": f"{sv.BASE}/away"})["id"]; time.sleep(0.8)
    select(home)
    sv.cmd({"do": "peek", "url": MEDIA})
    until(lambda: probe()["peekShown"])
    t.ok("on: the peek's media loads", until(lambda: (in_peek("(document.getElementById('a') || {}).readyState || 0") or 0) >= 2, 6))
    in_peek("document.getElementById('a').play(); 0")
    t.ok("on: the peek's media plays in front", until(lambda: played() > 0.5, 5), played())
    select(away); time.sleep(0.5)
    hidden = played(); time.sleep(1.5)
    t.ok("on: hidden, its media waits", abs(played() - hidden) < 0.2, (hidden, played()))
    select(home)
    first = played()
    t.ok("on: back in front, from where it was, not the start", first >= hidden - 0.1, (hidden, first))
    t.ok("on: and it plays on", until(lambda: played() > hidden + 0.5, 5), (hidden, played()))

    # A question the hidden peek asks waits for it, rather than coming up
    # over another tab as that tab's.
    select(away)
    asked = len(probe()["dialogs"])
    in_peek("setTimeout(function () { alert('from the peek') }, 100); 0")
    t.ok("on: hidden, its alert is held", until(lambda: sv.sp("state")["held"].get("peek") == 1), sv.sp("state")["held"])
    t.ok("on: and not shown over this tab", len(probe()["dialogs"]) == asked, probe()["dialogs"])
    select(home)
    t.ok("on: back in front, it asks", until(lambda: len(probe()["dialogs"]) == asked + 1), probe()["dialogs"])
    t.ok("on: and nothing is left held", "peek" not in sv.sp("state")["held"], sv.sp("state")["held"])

    # The microphone, asked for while hidden: asked over another tab, the
    # question would pass for that tab's. WebKit itself holds a page's
    # request while the page is out of sight; either way, it is asked only
    # over the peek, once it is back.
    select(away)
    in_peek("navigator.mediaDevices.getUserMedia({audio: true}).catch(function () {}); 0")
    time.sleep(1.5)
    t.ok("on: hidden, nothing is asked over this tab", probe()["asking"] == "", probe()["asking"])
    select(home)
    t.ok("on: back in front, it asks for the microphone", until(lambda: "microphone" in probe()["asking"]), probe()["asking"])
    # Hidden with its question up: the question goes, rather than staying
    # over the next tab as if that tab asked.
    select(away)
    t.ok("on: hidden, its microphone question goes", until(lambda: probe()["asking"] == ""), probe()["asking"])
    select(home)
    t.ok("on: and isn't asked again over it", probe()["asking"] == "", probe()["asking"])

    # Hidden, it goes on to another site, which WebKit may give a process of
    # its own: that page's media is held too. It doesn't load, and a play()
    # is refused, until the peek is back in front.
    elsewhere = MEDIA.replace("127.0.0.1", "localhost")
    def ready(): return in_peek("(document.getElementById('a') || {}).readyState || 0") or 0
    select(away)
    in_peek(f"location.href = '{elsewhere}'; 0")
    t.ok("on: hidden, it went on to another site",
         until(lambda: (in_peek("location.host + '|' + document.readyState") or "").startswith("localhost") and
               (in_peek("document.readyState") == "complete"), 8), in_peek("location.href"))
    in_peek("document.getElementById('a').play().catch(function () {}); 0"); time.sleep(1.5)
    t.ok("on: the new page's media is held while hidden", played() < 0.2 and ready() < 2, (played(), ready()))
    select(home)
    t.ok("on: back in front, it loads", until(lambda: ready() >= 2, 6), ready())
    in_peek("document.getElementById('a').play(); 0")
    t.ok("on: and plays when the page asks", until(lambda: played() > 0.5, 5), played())

    # A new peek from another tab: the first tab's peek waits on it, and
    # each comes back with its own tab.
    select(away)
    sv.cmd({"do": "peek", "url": f"{sv.BASE}/second-peek"}); until(lambda: probe()["peekShown"])
    st = probe()
    t.ok("on: a new peek opens over this tab",
         st["peek"].endswith("/second-peek") and st["peekFrom"].lower().startswith(away.lower()), st["peekFrom"])
    t.ok("on: the peek over the first tab waits there", parked(st, home).endswith("/media"), st.get("parkedPeeks"))
    select(home)
    st = probe()
    t.ok("on: coming back, its waiting peek is up again", st["peekShown"] and st["peek"].endswith("/media"), st)
    select(away)
    st = probe()
    t.ok("on: and the other tab's is up on it", st["peekShown"] and st["peek"].endswith("/second-peek"), st)
    sv.cmd({"do": "peek", "url": "close"}); time.sleep(0.4)
    select(home)
    t.ok("on: closing the other tab's peek leaves this one",
         probe()["peekShown"] and probe()["peek"].endswith("/media"), probe())
    sv.cmd({"do": "peek", "url": "close"})
    sv.cmd({"do": "peek", "url": f"{sv.BASE}/peeked"}); until(lambda: probe()["peekShown"])

    # The setting turned off with the peek hidden: it goes, rather than
    # coming back over another tab; so does any peek waiting on another.
    select(away)
    t.ok("on: hidden again", peeked(probe()) and not probe()["peekShown"], probe()["peekFrom"])
    sv.cmd({"do": "ui", "peekstays": False}); time.sleep(0.4)
    st = probe()
    t.ok("turned off: the hidden peek goes, and none comes over this tab",
         not peeked(st) and not st["peekShown"] and not st.get("parkedPeeks"), st.get("parkedPeeks"))

    # Groups: a grouped tab put away (⌘W, or the row's cross) takes its
    # hidden peek with it, rather than keeping it for when it is opened.
    sv.setup(**{"links.peek.stays": True, "tabs.groups": True}); sv.launch()
    grouped, other = sv.page("grouped"), sv.page("other")
    sv.cmd({"do": "group", "id": grouped, "new": True, "name": "Work"})
    select(grouped)
    sv.cmd({"do": "peek", "url": f"{sv.BASE}/peeked"}); until(lambda: probe()["peekShown"])
    select(other)
    sv.sp("closeTab", id=grouped); time.sleep(0.4)
    t.ok("groups: its tab put away, the hidden peek goes", not peeked(probe()), probe()["peekFrom"])

    # Kept from the other page of a pair, beside (⌥⌘↩): beside the page it
    # came from, not the one in front. A split with room takes it in as a
    # third page (Browser.pair joins), right of the page it came from.
    left, right = pair_and_a_peek()
    sv.sp("focus", id=left); time.sleep(0.4)
    sv.cmd({"do": "ui", "peeklink": "beside"}); time.sleep(0.6)
    pairs = sv.sp("state")["splits"]
    def beside_right(p):
        row = p["tabs"]
        return right in row and row.index(right) + 1 < len(row) and row[row.index(right) + 1] not in (left, right)
    t.ok("kept beside: right of the page it came from", any(beside_right(p) for p in pairs), pairs)
finally:
    t.done(); sv.finish()
sys.exit(1 if t.failed else 0)
