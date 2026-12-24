#!/usr/bin/env python3
"""`set URL of tab …` on real pages (Scripting.swift, #2668), in a hidden
probe.

Build first (`./build.sh`), then `python3 Tests/script_sets_url.py`. It uses
the split suite's harness: started hidden in a world of its own, no window
shown or brought forward, everything removed afterwards. The script's set
goes through the bench's `applescript`, as key-value coding on the tab a
script sees, as AppleScript's set command does; never osascript, which would
ask the Search someone is using.

Checked, on a tab showing a page:

- with Settings › Developer › Let scripts change a tab's address off (the
  control), the set is refused and the tab and its history stay as they were;
- on, an http address loads in the tab, the page before it is in its history,
  and Back brings that page back, which is what a focus app restoring a tab
  wants;
- javascript:, file:, data:, Search's own pages, ftp: and an https address
  with no host are refused, and the tab and its history stay as they were;
- about:blank loads.

Private tabs and windows and small windows are refused before anything is
loaded, which ScriptSetsAddressTests checks.
"""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("script-sets-url")
t = sv.T()


def tabs(): return sv.cmd({"do": "applescript"})["windows"][0]["tabs"]
def at(name): return f"{sv.BASE}/{name}"


try:
    sv.setup()
    sv.launch()
    sv.page("one")
    n = tabs().index(at("one")) + 1

    def set_url(text, **f): return sv.cmd({"do": "applescript", "set": text, "tab": n, **f})
    def back(): return sv.cmd({"do": "applescript", "back": True, "tab": n})

    before = set_url(at("two"))
    t.ok("off: refused", before["refused"] and "Turn on" in before["refused"], before)
    t.ok("off: the tab stays where it was", before["url"] == at("one"), before)
    held = (before["back"], before["current"])

    sv.cmd({"do": "settings", "set": "scripting.setURL", "value": True})
    went = set_url(at("two"))
    t.ok("on: not refused", went["refused"] is None, went)
    t.ok("on: the tab is on the page it was sent to", went["url"] == at("two"), went)
    t.ok("on: the page before it is in its history", went["back"][-1:] == [at("one")], went)
    t.ok("on: the history was as it was before the set", went["back"][:-1] == held[0], (held, went))
    again = back()
    t.ok("Back brings the page before back", again["url"] == at("one"), again)

    now = set_url(at("two"))
    for text in ["javascript:document.title='x'", "file:///etc/hosts", "data:text/html,hi", "search://settings",
                 "ftp://127.0.0.1/", "https://"]:
        r = set_url(text, wait=0.8)
        t.ok(f"{text}: refused", r["refused"] == "Only an http or https address, or about:blank.", r)
        t.ok(f"{text}: the tab and its history stay as they were",
             (r["url"], r["back"], r["current"]) == (now["url"], now["back"], now["current"]), (now, r))

    blank = set_url("about:blank")
    t.ok("about:blank loads", blank["refused"] is None and blank["url"] == "about:blank", blank)
finally:
    sv.quit()
t.done(); sv.finish()
