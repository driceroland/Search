#!/usr/bin/env python3
"""What the page in front says of itself (idea 949), in a hidden probe
whose window is staged off every screen and drawn as if seen.

Build first (`./build.sh`), then `python3 Tests/page_seen.py`.
A messaging site marks a message read when its page is seen:
document.visibilityState, the visibilitychange event, and requestAnimation
Frame. Tests/page_activity.py checks Search's side (the page's view in the
window, not hidden, holding the keys); this asks the page itself, once the
window is staged as Bench "foldframes" stages it, so WebKit draws it as on
a screen and nothing shows. Checked across the top and in the column: in
front it says visible and its frames run; another tab in front, it says
hidden and hears visibilitychange; back in front, visible again and told so.

Focus (document.hasFocus, focus and blur) needs a key window in an active
app, which a hidden probe never has: printed, not checked.
"""
import json
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("page-seen")

WATCH = """(function () {
  window.__seen = [];
  var note = function (what) { window.__seen.push(what + ':' + document.visibilityState + ':' + document.hasFocus()); };
  document.addEventListener('visibilitychange', function () { note('visibilitychange'); });
  window.addEventListener('focus', function () { note('focus'); });
  window.addEventListener('blur', function () { note('blur'); });
  return 1;
})()"""

ASK = "window.__frame = false; requestAnimationFrame(function () { window.__frame = true; }); 1"
STATE = """JSON.stringify({vis: document.visibilityState, hidden: document.hidden, focus: document.hasFocus(),
  frame: window.__frame, seen: window.__seen.slice()})"""


def state(page):
    sv.ev(page, ASK); time.sleep(0.5)
    return json.loads(sv.ev(page, STATE))


def run(t, name, sidebar):
    sv.setup(sidebar=sidebar); sv.launch()
    a = sv.page("message")
    b = sv.page("other")
    sv.sp("select", id=a); time.sleep(0.8)
    # Staged with the page in front: staging tells the pages in the window
    # then that they aren't covered. Off every screen, the window is
    # covered for any other.
    staged = sv.cmd({"do": "foldframes", "times": 2})
    t.ok(f"{name}: window staged", "error" not in staged, staged)
    sv.ev(a, WATCH)
    s = state(a)
    print(f"  {name}, in front: {s}")
    t.ok(f"{name}, in front: visible", s["vis"] == "visible" and s["hidden"] is False, s)
    t.ok(f"{name}, in front: its frames run", s["frame"], s)
    sv.sp("select", id=b); time.sleep(0.8)
    s = state(a)
    print(f"  {name}, behind: {s}")
    t.ok(f"{name}, behind: hidden", s["vis"] == "hidden", s)
    t.ok(f"{name}, behind: told so", any(e.startswith("visibilitychange:hidden") for e in s["seen"]), s)
    sv.sp("select", id=a); time.sleep(0.8)
    s = state(a)
    print(f"  {name}, back in front: {s}")
    t.ok(f"{name}, back in front: visible", s["vis"] == "visible", s)
    t.ok(f"{name}, back in front: told so", s["seen"][-1:] and s["seen"][-1].startswith("visibilitychange:visible"), s)
    a_state = sv.cmd({"do": "probe"}).get("pageActivity", {})
    print(f"  {name}, app: {json.dumps(a_state, sort_keys=True)}")
    sv.quit()


def main():
    t = sv.T()
    try:
        run(t, "top row", False)
        run(t, "column", True)
    finally:
        sv.finish()
    t.done()
    sys.exit(1 if t.failed else 0)


if __name__ == "__main__":
    main()
