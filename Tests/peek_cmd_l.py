#!/usr/bin/env python3
"""⌘L over a peek raises the field above the peek, with the peek's address.

With Split View on and the field not set to the middle of the window, the
field was drawn by the page's pane, under the peek panel: the address was
there, and could be typed into, but it could not be seen. Build first
(`./build.sh`), then `python3 Tests/peek_cmd_l.py`. It uses the split suite's
harness: started hidden, no window made or shown, everything removed
afterwards.
"""
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("peek-cmd-l")
t = sv.T()
OTHER = sv.BASE.replace("127.0.0.1", "localhost")


def tap(id, href, blank=True):
    """A link as a hand clicks it: a new window from a pin's page goes to
    the peek only for a real click (see createWebViewWith)."""
    target = "a.target = '_blank';" if blank else ""
    sv.ev(id, f"document.getElementById('go')?.remove(); var a = document.createElement('a'); a.id = 'go'; a.href = '{href}'; {target} a.textContent = 'go'; a.style = 'position:fixed;left:0;top:0;width:200px;height:120px;display:block;font-size:40px'; document.body.appendChild(a); true")
    sv.cmd({"do": "tap", "id": id, "selector": "#go"})
    time.sleep(1.2)


def command_l():
    sv.cmd({"do": "keyeq", "chars": "l", "code": 37})
    time.sleep(0.6)


try:
    sv.setup(sidebar=True, **{"pins.peek": True, "pins.list": True})
    sv.launch()
    a = sv.page("home")
    sv.cmd({"do": "pin", "id": a})
    sv.sp("select", id=a)
    time.sleep(0.5)

    tap(a, f"{OTHER}/blank")
    peek = sv.cmd({"do": "probe"})["peek"]
    t.ok("a target=_blank link from a pin opens a peek", peek.endswith("/blank"), peek)

    command_l()
    p = sv.cmd({"do": "probe"})
    t.ok("⌘L raises the field over the peek", p["field"], p)
    t.ok("…with the peek's address", p["fieldText"] == peek, (p["fieldText"], peek))
    t.ok("…in the address field itself", p["responderIsAddress"], p["responder"])

    frame = p.get("fieldFrame")
    if not frame:
        t.ok("the field says where it is", False, p)
    else:
        x, y, w, h = frame
        hit = sv.cmd({"do": "hit", "x": x + w / 2, "y": y + h / 2})
        t.ok("…above the peek panel, not under it", hit["view"] != "PageView", (hit["view"], frame))

    # Escape puts the field away first, one step at a time: the peek stays.
    sv.cmd({"do": "keyeq", "chars": "\u001b", "code": 53})
    time.sleep(0.5)
    p = sv.cmd({"do": "probe"})
    t.ok("Escape puts the field away first", not p["field"], p)
    t.ok("…and leaves the peek up", p["peekShown"], p)
    t.ok("…with its address", p["peek"] == peek, p["peek"])

    command_l()
    p = sv.cmd({"do": "probe"})
    t.ok("⌘L raises the field again", p["field"] and p["fieldText"] == peek, p)

    # Return takes the peek to the address, and the pin stays on its page.
    sv.cmd({"do": "field", "text": f"{sv.BASE}/next", "go": True})
    time.sleep(1)
    p = sv.cmd({"do": "probe"})
    t.ok("Return takes the peek there", p["peek"].endswith("/next"), p["peek"])
    t.ok("…and the pin stays on its page", sv.url(sv.sp("state"), a).endswith("/home"), sv.url(sv.sp("state"), a))
finally:
    sv.finish()
t.done()
sys.exit(1 if t.failed else 0)
