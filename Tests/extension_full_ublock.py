#!/usr/bin/env python3
"""Request blocking with the real uBlock Origin, unchanged.

Give it a built, unpacked full uBlock Origin for Chromium (in a checkout of
https://github.com/gorhill/uBlock, `make chromium`, then
dist/build/uBlock0.chromium). Its own filters are written through its own
dashboard, and what counts is what the test's server received: a request
uBlock Origin blocks must never arrive.

Build Search first (`SEARCH_SIGN_IDENTITY=- ./build.sh debug`), then
`python3 Tests/extension_full_ublock.py PATH`. SEARCH_TEST_HTTPS=1 adds two
requests to https://example.com/, which needs a network. A hidden Search in
a world of its own, removed afterwards (see split_view.py), with hidden pages
slowed and put to sleep as the shipped browser's are (launch's `measure`).

Tests/extension_blocking_off.py is the switch left off, and
Tests/extension_blocking_lifecycle.py each way it can fail, both with a
listener the test controls.
"""
import json
import os
import shutil
import sys
import tempfile
import time
from pathlib import Path
from urllib.parse import quote

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("full-ublock")
PORT = sv.srv.server_port
# The same server by another name: another site, so another WebKit process.
OTHER = f"http://localhost:{PORT}"
BLOCKED = "/search-full-ublock-blocked.js"
ALLOWED = "/search-full-ublock-allowed.js"
REWRITTEN = "/search-full-ublock-rewrite.js"


class Fixture(sv.H):
    requests = []

    def do_GET(self):
        self.requests.append(self.path)
        path = self.path.partition("?")[0]
        kind = "text/html"
        if path in (BLOCKED, ALLOWED):
            body, kind = b"window.loadedScripts = (window.loadedScripts || 0) + 1;", "text/javascript"
        elif path == REWRITTEN:
            body, kind = b"window.queryRewriteLoaded = true;", "text/javascript"
        elif path == "/coverage":
            body = (f'<!doctype html><title>Coverage</title><link rel="stylesheet" href="/typed-style.css">'
                    f'<img src="/typed-pixel.gif"><iframe src="/child"></iframe><iframe src="{OTHER}/cross"></iframe>'
                    f'<script src="/replaced.js" onload="window.replaced=\'ran\'" onerror="window.replaced=\'blocked\'"></script>'
                    f'<script>fetch("/denied-fetch").then(() => window.fetched=true, () => window.fetched=false)</script>').encode()
        elif path in ("/child", "/cross"):
            body = f'<!doctype html><script src="{path}-in-frame.js"></script>'.encode()
        elif path.endswith(".js"):
            body, kind = b"window.unexpected = true;", "text/javascript"
        elif path.endswith(".css"):
            body, kind = b"body { outline: 0 }", "text/css"
        elif path.endswith(".gif"):
            body, kind = b"GIF89a\x01\x00\x01\x00\x00\x00\x00;", "image/gif"
        elif path.startswith("/fixture-"):
            body = (f'<!doctype html><title>Full uBlock fixture</title><p class="probe-hide">Hide me</p>'
                    f'<script src="{BLOCKED}"></script><script src="{ALLOWED}"></script>'
                    f'<script src="{REWRITTEN}?search_tracking=1&keep=2"></script>').encode()
        else:
            return super().do_GET()
        self.send_response(200)
        self.send_header("Content-Type", kind)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(body)


def until(check, timeout=30):
    deadline = time.monotonic() + timeout
    last = None
    while time.monotonic() < deadline:
        try:
            if result := check():
                return result
        except RuntimeError as error:
            last = error
        time.sleep(0.2)
    raise RuntimeError(f"nothing after {timeout}s") from last


def rendered(tab):
    return json.loads(until(lambda: sv.ev(tab, """document.readyState === 'complete' && document.title === 'Full uBlock fixture' &&
        JSON.stringify({ scripts: window.loadedScripts || 0, hidden: getComputedStyle(document.querySelector('.probe-hide')).display === 'none' })""")))


def fixture(name, private=False):
    """A fixture page in a new tab: what it shows, and what the server got."""
    Fixture.requests.clear()
    url = f"{sv.BASE}/fixture-{name}"
    tab = sv.sp("private", url=url)["activeID"] if private else sv.cmd({"do": "open", "url": url})["id"]
    return rendered(tab), Fixture.requests.copy(), tab


def filters(page, lines):
    """Written and applied through uBlock Origin's own dashboard."""
    until(lambda: sv.ev(page, "document.readyState === 'complete' && !!globalThis.vAPI?.messaging"))
    # A background page just installed may still be starting when the
    # dashboard opens. Only the read is tried again.
    for attempt in range(3):
        sv.ev(page, """vAPI.messaging.send('dashboard', {what: 'getLists'})
            .then(lists => window.readyForFilters = !!lists?.userFiltersPath); 1""")
        try:
            until(lambda: sv.ev(page, "!!window.readyForFilters"), 30)
            break
        except RuntimeError:
            if attempt == 2:
                raise
            sv.ev(page, "window.reloading = true; location.reload(); 1")
            until(lambda: sv.ev(page, "!window.reloading && document.readyState === 'complete' && !!globalThis.vAPI?.messaging"))
    sv.ev(page, f"""(async () => {{
        window.stage = 'write';
        await vAPI.messaging.send('dashboard', {{what: 'writeUserFilters', content: {json.dumps(chr(10).join(lines) + chr(10))}, enabled: true}});
        window.stage = 'reload';
        await vAPI.messaging.send('dashboard', {{what: 'reloadAllFilters'}});
        window.stage = 'read';
        window.filtersApplied = (await vAPI.messaging.send('dashboard', {{what: 'readUserFilters'}}))?.content;
    }})().catch(error => window.stage = String(error)); 1""")
    try:
        until(lambda: lines[0] in (sv.ev(page, "window.filtersApplied || ''") or ""), 60)
    except RuntimeError:
        print("    uBlock Origin's filters stopped at", sv.ev(page, "window.stage"))
        raise


def main(folder):
    test = sv.T()
    sv.srv.RequestHandlerClass = Fixture
    try:
        sv.setup()
        sv.launch(measure=True)
        before, requests, _ = fixture("before")
        test.ok("without uBlock Origin both scripts reach the server and run",
                before["scripts"] == 2 and BLOCKED in requests, (before, requests))
        sv.cmd({"do": "ext-folder", "path": str(folder), "yes": True})
        extension = until(lambda: next((item for item in sv.cmd({"do": "extensions"})["extensions"]
                                        if item["loaded"] and item["name"].startswith("uBlock Origin")), None))
        page = sv.cmd({"do": "ext-page", "id": extension["id"], "path": "1p-filters.html"})["id"]
        filters(page, [
            f"{BLOCKED}|$script",
            f"{REWRITTEN}$removeparam=search_tracking",
            "127.0.0.1,localhost##.probe-hide",
            "/denied-fetch|$xmlhttprequest", "/in-frame.js|$script",
            "/typed-style.css|$stylesheet", "/typed-pixel.gif|$image",
            "||example.com/blocked-by-search$xmlhttprequest",
            "/replaced.js|$script,redirect=noop.js", "/burst-*$xmlhttprequest",
            "/whole-page-blocked|$document",
        ])
        _, requests, _ = fixture("unselected")
        test.ok("installed, it still blocks nothing until the switch is turned on", BLOCKED in requests, requests)
        select = {"do": "ext-blocking", "id": extension["id"]}
        test.ok("the switch takes the installed copy", sv.cmd(dict(select, on=True))["selected"] == extension["id"])

        after, requests, tab = fixture("after")
        test.ok("its cosmetic filter hides the element", after["hidden"], after)
        test.ok("the script it blocks never reaches the server", BLOCKED not in requests, requests)
        test.ok("the script it allows loads and runs", ALLOWED in requests and after["scripts"] == 1, (after, requests))
        test.ok("the parameter it removes never reaches the server",
                f"{REWRITTEN}?keep=2" in requests and not any("search_tracking" in path for path in requests), requests)

        # Another site is another WebKit process: its first requests too.
        Fixture.requests.clear()
        sv.cmd({"do": "go", "id": tab, "url": f"{OTHER}/fixture-elsewhere"})
        until(lambda: sv.ev(tab, f"location.host === 'localhost:{PORT}'"))
        elsewhere = rendered(tab)
        test.ok("after going to another site the blocked script is still blocked",
                elsewhere["scripts"] == 1 and BLOCKED not in Fixture.requests and ALLOWED in Fixture.requests,
                (elsewhere, Fixture.requests))

        # A whole page it blocks: it cancels the request and sends the tab to
        # a page of its own, for which Search swaps the tab. The request held
        # in the tab that closes must go with it, not out.
        Fixture.requests.clear()
        sv.cmd({"do": "go", "id": tab, "url": f"{sv.BASE}/whole-page-blocked"})
        shown = until(lambda: [t for t in sv.cmd({"do": "tabs"})["tabs"] if "document-blocked.html" in t["url"]])
        time.sleep(2.5)
        test.ok("a page it blocks outright never reaches the server, and its own page says so",
                len(shown) == 1 and "/whole-page-blocked" not in Fixture.requests, (shown, Fixture.requests))

        Fixture.requests.clear()
        coverage = sv.cmd({"do": "open", "url": f"{sv.BASE}/coverage"})["id"]
        until(lambda: sv.ev(coverage, "document.readyState === 'complete' && typeof window.fetched === 'boolean' && !!window.replaced"))
        until(lambda: "/child-in-frame.js" in Fixture.requests and "/cross-in-frame.js" in Fixture.requests)
        requests = Fixture.requests.copy()
        test.ok("a blocked fetch fails without reaching the server",
                sv.ev(coverage, "window.fetched") is False and "/denied-fetch" not in requests, requests)
        test.ok("filters by type see a stylesheet and an image as what they are",
                "/typed-style.css" not in requests and "/typed-pixel.gif" not in requests, requests)
        test.ok("a script it replaces with its own stand-in is blocked, the stand-in not served",
                "/replaced.js" not in requests and sv.ev(coverage, "window.replaced") == "blocked"
                and not sv.ev(coverage, "!!window.unexpected"), requests)
        test.ok("known limit: a frame's own requests are not checked",
                "/child-in-frame.js" in requests and "/cross-in-frame.js" in requests, requests)

        start = time.monotonic()
        sv.ev(coverage, """Promise.allSettled(Array.from({length: 100}, (_, i) => fetch('/burst-' + i)))
            .then(results => window.burst = results.filter(r => r.status === 'rejected').length); 1""")
        until(lambda: sv.ev(coverage, "typeof window.burst === 'number'"))
        leaked = [path for path in Fixture.requests if path.startswith("/burst-")]
        test.ok("100 fetches at once are all blocked, none reaching the server",
                sv.ev(coverage, "window.burst") == 100 and not leaked, leaked[:5])
        print(f"    100 blocked fetches took {time.monotonic() - start:.3f}s")
        test.ok("nothing went unchecked", not sv.cmd(select)["warning"], sv.cmd(select))

        # The script blocked above, reached through a 302 from an address
        # no filter matches. WebKit holds a request only as it starts, so
        # the second hop is not asked about.
        first_hop = "/go?to=" + quote(BLOCKED, safe="")
        sv.ev(coverage, f"""const redirected = document.createElement('script');
            redirected.src = {json.dumps(first_hop)};
            redirected.onerror = () => window.redirect = 'blocked';
            redirected.onload = () => window.redirect = 'allowed';
            document.head.append(redirected); 1""")
        outcome = until(lambda: sv.ev(coverage, "window.redirect || ''"))
        test.ok("known limit: the later hop of a redirect is not checked",
                outcome == "allowed" and first_hop in Fixture.requests and BLOCKED in Fixture.requests,
                (outcome, Fixture.requests))

        if os.environ.get("SEARCH_TEST_HTTPS"):
            secure = sv.cmd({"do": "open", "url": "https://example.com/"})["id"]
            until(lambda: sv.ev(secure, "location.origin === 'https://example.com' && document.readyState === 'complete'"))
            sv.ev(secure, """Promise.allSettled([fetch('/'), fetch('/blocked-by-search')])
                .then(r => window.outcomes = r.map(v => v.status).join(',')); 1""")
            result = until(lambda: sv.ev(secure, "window.outcomes || ''"))
            test.ok("on an HTTPS page the allowed fetch goes and the blocked one fails", result == "fulfilled,rejected", result)

        site_access = sv.cmd({"do": "ext-sites", "id": extension["id"], "mode": "some", "hosts": ["example.com"], "url": sv.BASE})
        asked = sv.cmd(select)["state"]["asked"]
        restricted, requests, _ = fixture("restricted")
        test.ok("it is not asked about a site it isn't allowed to run on", site_access["reaches"] is False
                and restricted["scripts"] == 2 and BLOCKED in requests and sv.cmd(select)["state"]["asked"] == asked,
                (site_access, restricted, requests, sv.cmd(select)["state"]["asked"] - asked))
        sv.cmd({"do": "ext-sites", "id": extension["id"], "mode": "all"})
        private, requests, _ = fixture("private", private=True)
        test.ok("a private tab is left alone", private["scripts"] == 2 and BLOCKED in requests, (private, requests))

        sv.quit()
        Fixture.requests.clear()
        sv.launch(link=f"{sv.BASE}/fixture-startup", measure=True)
        until(lambda: ALLOWED in Fixture.requests and any(path.startswith(REWRITTEN) for path in Fixture.requests))
        test.ok("the first page of the next launch is already checked",
                BLOCKED not in Fixture.requests and f"{REWRITTEN}?keep=2" in Fixture.requests, (Fixture.requests, sv.cmd(select)))

        # That tab put to sleep and woken. Asleep it has no view, so no
        # inspector either; the page it wakes to is checked like any load.
        started = next(t["id"] for t in sv.cmd({"do": "tabs"})["tabs"] if t["url"].endswith("/fixture-startup"))
        beside = sv.cmd({"do": "open", "url": f"{sv.BASE}/fixture-beside"})["id"]
        rendered(beside)
        sv.cmd({"do": "select", "id": beside})
        time.sleep(0.5)
        live = sv.cmd(select)["state"]["live"]
        slept = sv.cmd({"do": "sleep", "id": started, "hand": True})
        time.sleep(1)
        let_go = sv.cmd(select)["state"]["live"] == live - 1
        Fixture.requests.clear()
        sv.cmd({"do": "select", "id": started})
        woken = rendered(started)
        test.ok("put to sleep, a tab's inspector goes with its view; woken, its page is checked again",
                slept.get("asleep") is True and let_go and woken["scripts"] == 1
                and BLOCKED not in Fixture.requests and ALLOWED in Fixture.requests, (slept, let_go, woken, Fixture.requests))

        sv.cmd({"do": "ext-enable", "id": extension["id"], "on": False})
        disabled, requests, _ = fixture("disabled")
        test.ok("switching uBlock Origin off sends both scripts again", disabled["scripts"] == 2 and BLOCKED in requests,
                (disabled, requests))
    finally:
        sv.finish()
    test.done()
    return bool(test.failed)


if __name__ == "__main__":
    if len(sys.argv) != 2 or not (Path(sys.argv[1]) / "manifest.json").is_file():
        sys.exit("Give the path to a built, unpacked full uBlock Origin for Chromium (dist/build/uBlock0.chromium).")
    # The hidden app has no file picker to be given a checkout under
    # Documents with. It gets a copy that is thrown away.
    with tempfile.TemporaryDirectory(prefix="search-ublock-test-") as directory:
        folder = Path(directory) / "uBlock"
        shutil.copytree(Path(sys.argv[1]).resolve(), folder, symlinks=True)
        sys.exit(main(folder))
