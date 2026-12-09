#!/usr/bin/env python3
"""Reload through the built app's key-event queue and its toolbar button's
accessibility action, using numbered local pages in a hidden probe."""
from collections import Counter
import threading
import time

import split_view as sv


class Pages(sv.H):
    counts = Counter()
    holding = threading.Event()
    release = threading.Event()

    def do_GET(self):
        if self.path == "/hold":
            self.holding.set()
            self.release.wait(30)
            self.send_response(204)
            self.end_headers()
            return
        name = self.path.strip("/")
        self.counts[name] += 1
        title = f"{name} {self.counts[name]}"
        body = f"<title>{title}</title><h1>{title}</h1>"
        if name == "slow":
            body += "<img src='/hold'>"
        data = body.encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/html")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)


def until(description, condition):
    deadline = time.monotonic() + 12
    while not condition():
        if time.monotonic() >= deadline:
            raise AssertionError(description)
        time.sleep(0.05)


def reload(origin=False):
    sv.cmd({"do": "press", "chars": "r", "code": 15, "mods": ["cmd", "opt"] if origin else ["cmd"]})


def main():
    sv.use("reload-picked")
    sv.srv.RequestHandlerClass = Pages
    sv.setup(sidebar=True, **{"tabs.groups": True, "privacy.httpsFirst": False})
    try:
        sv.launch()
        ids = {name: sv.page(name) for name in "abcd"}
        counts = {name: 1 for name in ids}

        def check(label, selected, targets, action=reload, active=ids["d"]):
            def check_selection():
                state = sv.sp("state")
                assert state["activeID"] == active, (label, state["activeID"])
                assert set(state["selected"]) == {ids[n] for n in selected}, (label, state["selected"])

            check_selection()
            action()
            for name in targets:
                counts[name] += 1
            expected = {tab: f"{name} {counts[name]}" for name, tab in ids.items()}

            def titles_match():
                titles = {t["id"]: t["title"] for t in sv.sp("state")["tabs"]}
                return all(titles.get(tab) == title for tab, title in expected.items())

            until(f"{label}: expected page titles {expected}", titles_match)
            if "peek" in targets:
                until("Peek should show its second load", lambda:
                      sv.cmd({"do": "peek", "js": "document.title"})["value"] == "peek 2")
            assert {n: Pages.counts[n] for n in counts} == counts, (label, Pages.counts, counts)
            check_selection()
            print(f"  {label}: {counts}")

        sv.sp("shiftPick", id=ids["b"])
        check("Shift range", "bcd", "bcd")
        sv.sp("pick", ids=[ids["a"], ids["c"]])  # ⌘-click d again to take it out
        sv.sp("keys", id=ids["d"])

        def active_has_keys():
            return next(t["hasKeys"] for t in sv.sp("state")["tabs"] if t["id"] == ids["d"])

        assert active_has_keys()
        check("Nonadjacent, active deselected", "ac", "ac")
        assert active_has_keys()
        check("Toolbar Reload", "ac", "ac", lambda: sv.sp("pressReload"))
        assert active_has_keys()
        check("From Origin", "ac", "d", lambda: reload(origin=True))
        sv.cmd({"do": "peek", "url": sv.BASE + "/peek"})
        until("Peek opened", lambda: sv.cmd({"do": "peek", "js": "document.title"})["value"] == "peek 1")
        counts["peek"] = 1
        check("Peek in front", "ac", ["peek"])
        sv.cmd({"do": "peek", "url": "close"})
        sv.sp("pick", ids=[ids["b"]])
        check("One explicit tab", "b", "b")
        sv.sp("pick", ids=[])
        check("No selection", "", "d")

        sv.cmd({"do": "group", "new": True, "id": ids["b"], "name": "Fold me"})
        sv.sp("pick", ids=[ids["b"]])
        sv.cmd({"do": "group", "fold": True, "name": "Fold me"})
        assert ids["b"] not in sv.sp("state")["shownIDs"]
        check("Only selected tab folded away", "b", "d")

        blank = next(t["id"] for t in sv.sp("state")["tabs"] if t["blank"])
        sv.sp("select", id=blank)
        sv.sp("pick", ids=[ids["a"], ids["c"]])
        check("Toolbar Reload from a blank tab", "ac", "ac", lambda: sv.sp("pressReload"), active=blank)

        sv.sp("select", id=ids["d"])
        sv.sp("pick", ids=[ids["a"], ids["c"]])
        sv.ev(ids["d"], "location.assign('/slow'); true")
        assert Pages.holding.wait(10), "active page didn't start its pending subresource"

        def loading():
            return next(t["loading"] for t in sv.cmd({"do": "tabs"})["tabs"] if t["id"] == ids["d"])

        assert loading()
        sv.sp("pressReload", stop=True)
        until("Stop should cancel the active load while /hold is still pending", lambda: not loading())
        assert {n: Pages.counts[n] for n in counts} == counts
        state = sv.sp("state")
        assert state["activeID"] == ids["d"] and set(state["selected"]) == {ids["a"], ids["c"]}
        print("  Toolbar Stop: active load stopped, no page reloaded")
    finally:
        Pages.release.set()
        sv.finish()
    print("Selected reload checks passed")


if __name__ == "__main__":
    main()
