#!/usr/bin/env python3
"""Request blocking, left off: nothing of it runs.

The switch is in Settings › Extensions and is off unless turned on. Here an
extension of uBlock Origin's shape is installed and running, the switch is
never touched, and pages are loaded the ways a person loads them: a new tab,
a page with frames, another site, a link the page follows itself, a reload,
a private tab. Then:

- no tab was armed, no inspector was connected, no request was put to the
  extension (Search's own counts, ExtensionRequestBlocking.state);
- no page's Web Inspector is connected, which is what WebKit needs before it
  can hold a request at all;
- every request the listener would have cancelled reached the server, and
  its script ran;
- the listener heard each request once, from WebKit, as it does without
  this feature.

The control is the second half: the switch is turned on, and the same counts
move and the same script is blocked, so the first half was looking at the
right things. Off again, every tab is let go, its inspector closes, and the
counts stand still through the same round of loads. A relaunch with the
switch off starts with nothing chosen.

Build first (`SEARCH_SIGN_IDENTITY=- ./build.sh debug`), then
`python3 Tests/extension_blocking_off.py`. A hidden Search in a world of its
own, removed afterwards (see split_view.py), with hidden pages slowed and put
to sleep as the shipped browser's are (launch's `measure`).
"""
import sys
import tempfile
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import extension_blocking_lifecycle as on  # noqa: E402

sv = on.sv
sv.use("blocking-off")
QUIET = {"armed": 0, "inspectors": 0, "asked": 0, "live": 0, "on": False}


def counts():
    return {key: on.state()["state"][key] for key in QUIET}


def untouched(tab):
    told = on.state(tab)["state"]
    return told["bridge"] is False and told["inspectorConnected"] is False


def browse(test, tag, private=True):
    """One round of loads. Every script the listener would cancel must run
    and reach the server. Gives the tabs it used."""
    port = on.PORT
    on.Fixture.requests.clear()
    tab, ran = on.opened(f"framed-{tag}")
    on.until(lambda: on.reached("/allow-inner-same.js") and on.reached("/allow-inner-cross.js"))
    seen = [sorted(ran) == [f"/allow-framed-{tag}.js", f"/deny-framed-{tag}.js"]]
    sv.cmd({"do": "go", "id": tab, "url": f"{on.OTHER}/page-{tag}-typed"})
    seen.append(len(on.loaded(tab, f"page-{tag}-typed", f"localhost:{port}")) == 2)
    sv.ev(tab, f"location.href = '{sv.BASE}/page-{tag}-link'; 1")
    seen.append(len(on.loaded(tab, f"page-{tag}-link", f"127.0.0.1:{port}")) == 2)
    sv.ev(tab, "window.before = true; 1")
    # As ⌘R does (the bench's devmode, asked only to reload).
    sv.cmd({"do": "devmode", "id": tab, "reload": True})
    on.until(lambda: sv.ev(tab, "window.before !== true && document.readyState === 'complete'"))
    seen.append(len(on.loaded(tab, f"page-{tag}-link")) == 2)
    tabs = [tab]
    if private:
        shy = sv.sp("private", url=f"{sv.BASE}/page-{tag}-private")["activeID"]
        seen.append(len(on.loaded(shy, f"page-{tag}-private")) == 2)
        tabs.append(shy)
    denied = [f"/deny-framed-{tag}.js", "/deny-inner-same.js", "/deny-inner-cross.js",
              f"/deny-page-{tag}-typed.js", f"/deny-page-{tag}-link.js"] + ([f"/deny-page-{tag}-private.js"] if private else [])
    test.ok(f"{tag}: every script the listener would cancel runs", all(seen), seen)
    test.ok(f"{tag}: and every one of those requests reaches the server",
            all(on.reached(path) for path in denied) and len(on.reached(f"/deny-page-{tag}-link.js")) == 2,
            on.Fixture.requests)
    return tabs


def run(folder):
    test = sv.T()
    sv.srv.RequestHandlerClass = on.Fixture
    sv.setup()
    try:
        sv.launch(measure=True)
        ext, report, _ = on.install(folder)
        test.ok("the extension is running and the switch is off",
                counts() == QUIET and not on.state()["selected"], on.state())

        # Off, as it comes.
        tabs = browse(test, "off")
        test.ok("off: no tab armed, no inspector connected, no request put to the extension",
                counts() == QUIET, counts())
        test.ok("off: no page's Web Inspector is connected", all(untouched(tab) for tab in tabs),
                [on.state(tab)["state"] for tab in tabs])
        rows = report()
        once = ["/framed-off", "/deny-framed-off.js", "/allow-framed-off.js", "/inner-same", "/deny-inner-cross.js",
                "/page-off-typed", "/deny-page-off-typed.js"]
        heard = {path: sum(r["path"] == path for r in rows) for path in once}
        test.ok("off: the listener hears each request once, from WebKit", all(n == 1 for n in heard.values()), heard)
        test.ok("off: Settings has nothing to say", not on.state()["warning"], on.state())

        # The control: on, the same counts move and the same script is blocked.
        select = {"do": "ext-blocking", "id": ext}
        sv.cmd(dict(select, on=True))
        tab, ran = on.opened("page-control")
        told = on.state(tab)["state"]
        test.ok("on: the same page is armed, its inspector connected, its script blocked",
                ran == ["/allow-page-control.js"] and not on.reached("/deny-page-control.js")
                and told["bridge"] and told["inspectorConnected"] and told["armed"] == 1 and told["inspectors"] == 1
                and told["asked"] >= 3 and told["on"], (ran, told))

        # Off again: let go at once, and still from then on.
        sv.cmd(dict(select, on=False))
        after = counts()
        test.ok("off again: the tab is let go and its inspector closed",
                after["live"] == 0 and after["on"] is False and untouched(tab), (after, on.state(tab)))
        on.fetch(tab, "deny")
        test.ok("off again: its requests go without a reload", on.result(tab) == "loaded" and on.reached("/deny"))
        tabs = browse(test, "again")
        test.ok("off again: the counts stand still through another round", counts() == after, (after, counts()))
        test.ok("off again: no page's Web Inspector is connected", all(untouched(tab) for tab in tabs),
                [on.state(tab)["state"] for tab in tabs])

        # A launch with the switch off starts with nothing chosen.
        sv.quit()
        sv.launch(measure=True)
        on.until(lambda: any(e["loaded"] for e in sv.cmd({"do": "extensions"})["extensions"]))
        test.ok("relaunched: nothing chosen", counts() == QUIET and not on.state()["selected"], on.state())
        tabs = browse(test, "relaunched", private=False)
        test.ok("relaunched: no tab armed, no inspector connected, no request put to the extension",
                counts() == QUIET and all(untouched(tab) for tab in tabs), counts())
    finally:
        sv.finish()
    test.done()
    return bool(test.failed)


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="search-request-blocking-off-") as folder:
        raise SystemExit(run(Path(folder)))
