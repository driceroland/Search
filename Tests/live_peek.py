#!/usr/bin/env python3
"""A peek goes with its tab's page to the window it's picked in (Browser.
handOverPeek, takePeek), in a hidden probe with two windows, Same tabs in
every window and its line Move the page to the window you're using on.

Build first (`./build.sh debug`), then `python3 Tests/live_peek.py`. Same
harness as live_pins.py: started hidden, in a world of its own, driven
through ./bench's socket, everything removed afterwards. Run twice, with
Peek stays with its tab off (as it is unless turned on) and on.

- a peek over a pin in window 1, the pin picked in window 2: the peek is
  there, over the pin, the same page (nothing loaded again), and gone from
  window 1; Bring here takes it back the same way;
- a peek over an open tab every window lists goes the same way;
- on, a peek hidden behind another tab in window 1 comes too, shown over
  its tab in window 2, and an alert it was holding back is asked there;
- the window holding the page closed, the page goes on in the other and
  its peek closes, as a peek over another window's tab would be over a
  page that isn't its own.
"""
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("live-peek")


def state(n):
    return sv.cmd({"do": "split", "action": "state", "window": n})


def pin(n):
    return next((x for x in state(n)["tabs"] if x.get("pinned")), None)


def tab(n, path):
    want = f"{sv.BASE}/{path}"
    return next((x for x in state(n)["tabs"] if x["url"] == want), None)


def probe(n):
    return sv.cmd({"do": "probe", "window": n})


def over(n, found):
    """The tab the window's peek is over, by its short id."""
    return bool(found) and probe(n).get("peekFrom", "").lower().startswith(found["id"].lower())


def peek_js(n, js):
    try:
        return sv.cmd({"do": "peek", "js": js, "window": n}).get("value")
    except RuntimeError:
        return None


def loaded(n, path):
    """The window's peek on `path` and done loading, so a value given to
    it now stays (a peek just opened is on about:blank for a moment)."""
    return peek_js(n, "location.pathname + ' ' + document.readyState") == f"{path} complete"


def settled(cond, within=6):
    end = time.time() + within
    while time.time() < end:
        if cond():
            return True
        time.sleep(0.3)
    return cond()


def run(t, stays):
    word = "on" if stays else "off"
    sv.setup(spaces=True, **{"links.peek.stays": stays}); sv.launch()
    try:
        a = sv.page("a"); b = sv.page("b")
        sv.cmd({"do": "pin", "id": a}); time.sleep(0.8)
        sv.cmd({"do": "windows", "action": "new"}); time.sleep(1.5)
        sv.cmd({"do": "settings", "set": "tabs.mirror", "value": True})
        sv.cmd({"do": "settings", "set": "tabs.livePages", "value": True}); time.sleep(1)
        t.ok(f"{word}: window 2 has the pin", settled(lambda: pin(2) is not None), state(2)["tabs"])

        # A peek over the pin in 1, picked in 2.
        sv.sp("select", id=pin(1)["id"]); time.sleep(1)
        sv.cmd({"do": "peek", "url": f"{sv.BASE}/peeked", "window": 1})
        t.ok(f"{word}: a peek over the pin in 1", settled(lambda: loaded(1, "/peeked")), probe(1).get("peek"))
        sv.cmd({"do": "peek", "js": "window.held = 'kept'", "window": 1})
        sv.sp("select", id=pin(2)["id"], window=2)
        t.ok(f"{word}: picked in 2: the peek is there", settled(lambda: (peek_js(2, "location.pathname") or "") == "/peeked"), probe(2).get("peek"))
        t.ok(f"{word}: …nothing loaded again", peek_js(2, "window.held || null") == "kept", peek_js(2, "window.held || null"))
        t.ok(f"{word}: …over the pin", over(2, pin(2)), (probe(2).get("peekFrom"), pin(2)))
        t.ok(f"{word}: …in front", probe(2).get("peekShown") is True, probe(2).get("peekShown"))
        t.ok(f"{word}: …gone from 1", peek_js(1, "1") is None, probe(1).get("peekFrom"))

        sv.sp("select", id=pin(1)["id"])
        t.ok(f"{word}: Bring here: the peek back in 1", settled(lambda: peek_js(1, "window.held || null") == "kept"), probe(1).get("peek"))
        t.ok(f"{word}: …over the pin", over(1, pin(1)), (probe(1).get("peekFrom"), pin(1)))
        t.ok(f"{word}: …gone from 2", peek_js(2, "1") is None, probe(2).get("peekFrom"))
        sv.cmd({"do": "peek", "url": "close", "window": 1}); time.sleep(0.5)

        # Over an open tab every window lists: the same.
        sv.sp("select", id=tab(1, "b")["id"]); time.sleep(1)
        sv.cmd({"do": "peek", "url": f"{sv.BASE}/peeked-b", "window": 1})
        t.ok(f"{word}: a peek over b in 1", settled(lambda: loaded(1, "/peeked-b")), probe(1).get("peek"))
        sv.cmd({"do": "peek", "js": "window.held = 'b'", "window": 1})
        sv.sp("select", id=tab(2, "b")["id"], window=2)
        t.ok(f"{word}: b picked in 2: its peek there, as it was",
             settled(lambda: peek_js(2, "window.held || null") == "b"), probe(2).get("peek"))
        t.ok(f"{word}: …over b", over(2, tab(2, "b")), (probe(2).get("peekFrom"), tab(2, "b")))
        sv.cmd({"do": "peek", "url": "close", "window": 2}); time.sleep(0.5)

        if stays:
            # Hidden behind another tab in 1: picked in 2, shown there.
            sv.sp("select", id=pin(1)["id"]); time.sleep(1)
            sv.cmd({"do": "peek", "url": f"{sv.BASE}/hidden", "window": 1})
            settled(lambda: loaded(1, "/hidden"))
            sv.sp("select", id=tab(1, "b")["id"]); time.sleep(1)
            t.ok("on: hidden behind b in 1", probe(1).get("peekShown") is False and peek_js(1, "1") == 1, probe(1))
            asked = len(probe(1)["dialogs"])
            peek_js(1, "setTimeout(function () { alert('from the peek') }, 100); 0")
            t.ok("on: …its alert held", settled(lambda: state(1)["held"].get("peek") == 1), state(1)["held"])
            sv.sp("select", id=pin(2)["id"], window=2)
            t.ok("on: the pin picked in 2: its peek shown there",
                 settled(lambda: probe(2).get("peekShown") is True and (peek_js(2, "location.pathname") or "") == "/hidden"), probe(2))
            t.ok("on: …its alert asked there", len(probe(2)["dialogs"]) == asked + 1, probe(2)["dialogs"])
            t.ok("on: …gone from 1", peek_js(1, "1") is None and "peek" not in state(1)["held"], (probe(1).get("peekFrom"), state(1)["held"]))
            sv.cmd({"do": "peek", "url": "close", "window": 2}); time.sleep(0.5)

        # The window holding the page and its peek closed: the page goes on
        # in 1, and the peek closes with the window.
        sv.sp("select", id=pin(2)["id"], window=2); time.sleep(1)
        sv.cmd({"do": "peek", "url": f"{sv.BASE}/closing", "window": 2})
        settled(lambda: loaded(2, "/closing"))
        view = pin(2)["web"]
        sv.cmd({"do": "windows", "action": "close", "n": 2}); time.sleep(2)
        sv.sp("select", id=pin(1)["id"])
        t.ok(f"{word}: window 2 closed: the pin's page in 1", settled(lambda: (pin(1) or {}).get("web") == view), (view, pin(1)))
        t.ok(f"{word}: …and no peek", peek_js(1, "1") is None, probe(1).get("peek"))
    finally:
        sv.finish()


def main():
    t = sv.T()
    try:
        run(t, False)
        run(t, True)
    finally:
        t.done()
    sys.exit(1 if t.failed else 0)


if __name__ == "__main__":
    main()
