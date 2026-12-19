#!/usr/bin/env python3
"""Request blocking, switched on, with a listener the test controls.

The extension here only has uBlock Origin's shape (name, Manifest V2, a
background page, webRequestBlocking). Its listener cancels, stalls, answers
late or asks for a redirect by the path of the request, so each way the
bridge can fail is reached on purpose. Tests/extension_full_ublock.py runs
the real extension; Tests/extension_blocking_off.py is the switch left off.

Build first (`SEARCH_SIGN_IDENTITY=- ./build.sh debug`), then
`python3 Tests/extension_blocking_lifecycle.py`. A hidden Search in a world
of its own, removed afterwards (see split_view.py), with hidden pages slowed
and put to sleep as the shipped browser's are (launch's `measure`): the
inspector this leans on is one of them.
"""
import hashlib
import json
import os
import signal
import sys
import tempfile
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("blocking-lifecycle")
PORT = sv.srv.server_port
# The same server by another name: another site, so another WebKit process.
OTHER = f"http://localhost:{PORT}"
MANIFEST = {
    "manifest_version": 2, "name": "uBlock Origin", "version": "1.0",
    "background": {"page": "background.html", "persistent": True},
    "permissions": ["tabs", "webRequest", "webRequestBlocking", "<all_urls>"],
}
BACKGROUND = """
const seen = [];
// Kept, so a promise left waiting isn't collected: WebKit would then answer
// for it with an error, and the wait this is here to cause would be over.
const stalled = [];
let release;
chrome.runtime.onMessage.addListener((request, sender, reply) => {
    if (request === 'report') reply(seen);
    if (request === 'release') { release({cancel: true}); reply(true); }
});
chrome.webRequest.onBeforeRequest.addListener(d => {
    const url = new URL(d.url), path = url.pathname;
    seen.push({path, host: url.host, user: url.username + url.password, id: d.tabId, type: d.type, frame: d.frameId, parent: d.parentFrameId});
    if (path.startsWith('/stall')) return new Promise(resolve => stalled.push(resolve));
    if (path === '/late') return new Promise(resolve => { release = resolve; });
    if (path === '/late-deny') return new Promise(resolve => setTimeout(() => resolve({cancel: true}), 300));
    if (path === '/throws') throw new Error('listener failed');
    // As uBlock Origin blocks a whole page: the tab sent to a page of its own.
    if (path === '/swap') { chrome.tabs.update(d.tabId, {url: chrome.runtime.getURL('/blocked.html')}); return {cancel: true}; }
    if (path === '/strip' || path === '/apart-strip') { url.searchParams.delete('track'); return {redirectUrl: url.href}; }
    if (path === '/elsewhere') return {redirectUrl: d.url.replace(url.host, 'localhost:' + url.port) + '-sent'};
    if (path === '/standin.js') return {redirectUrl: chrome.runtime.getURL('/web_accessible_resources/noop.js')};
    if (path.includes('deny')) return {cancel: true};
}, {urls: ['<all_urls>']}, ['blocking']);
"""


class Fixture(sv.H):
    """Every request the server gets, as host + path. /page-NAME is a page
    that asks for a script the listener cancels and one it allows, from its
    head; /framed-NAME is the same with a frame of its own site and one of
    another, each asking for both scripts again; /bulk-NAME is 100 KB of
    text; /preloads is a page that applies two stylesheets once their
    preloads have loaded, one of them the listener's to cancel; /apart-NAME
    is /page-NAME sent with the header that has WebKit move it to a browsing
    context, and a process, of its own once its answer arrives. What is
    posted is kept as its length and a digest."""
    requests = []
    posted = {}

    def do_GET(self):
        self.requests.append(self.headers.get("Host", "") + self.path)
        path = self.path.partition("?")[0]
        apart = path.startswith("/apart-")
        if path.startswith("/page-") or path.startswith("/framed-") or path.startswith("/inner-") or apart:
            frames = ""
            if path.startswith("/framed-"):
                frames = f"<iframe src='/inner-same'></iframe><iframe src='{OTHER}/inner-cross'></iframe>"
            name = path.strip("/")
            body = (f"<!doctype html><title>{name}</title><head><script src='/deny-{name}.js'></script>"
                    f"<script src='/allow-{name}.js'></script></head><p>{name}</p>{frames}").encode()
            kind = "text/html"
        elif path.endswith(".js"):
            body = b"window.ran = (window.ran || []).concat(new URL(document.currentScript.src).pathname);"
            kind = "text/javascript"
        elif path.startswith("/bulk-"):
            body = b"x" * 100_000
            kind = "text/plain"
        elif path == "/preloads":
            body = b"""<!doctype html><title>preloads</title><script>window.said = [];</script>
                <link rel="preload" as="style" href="/sheet.css" onload="said.push('load'); this.rel = 'stylesheet'"
                      onerror="said.push('error')">
                <link rel="preload" as="style" href="/deny-sheet.css" onload="said.push('load'); this.rel = 'stylesheet'"
                      onerror="said.push('error')"><p id="p">text</p>"""
            kind = "text/html"
        elif path.endswith(".css"):
            body = b"#p { background-color: rgb(4, 5, 6); }" if "deny" in path else b"#p { color: rgb(1, 2, 3); }"
            kind = "text/css"
        else:
            return super().do_GET()
        self.send_response(200)
        self.send_header("Content-Type", kind)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        if apart:
            self.send_header("Cross-Origin-Opener-Policy", "same-origin")
        self.end_headers()
        self.wfile.write(body)

    def do_POST(self):
        # A beacon, an upload, or a form sent to a page of the /apart kind.
        self.requests.append(self.headers.get("Host", "") + self.path)
        body = self.rfile.read(int(self.headers.get("Content-Length") or 0))
        self.posted[self.path] = f"{len(body)} {hashlib.sha256(body).hexdigest()}"
        if self.path.startswith("/apart-"):
            page = b"<!doctype html><title>posted</title><script src='/deny-posted.js'></script><script src='/allow-posted.js'></script>"
            self.send_response(200)
            self.send_header("Content-Type", "text/html")
            self.send_header("Content-Length", str(len(page)))
            self.send_header("Cross-Origin-Opener-Policy", "same-origin")
            self.end_headers()
            self.wfile.write(page)
            return
        self.send_response(204)
        self.send_header("Content-Length", "0")
        self.end_headers()


def until(check, timeout=30):
    deadline = time.monotonic() + timeout
    last = None
    while time.monotonic() < deadline:
        try:
            if result := check():
                return result
        except RuntimeError as error:
            last = error
        time.sleep(0.1)
    raise RuntimeError(f"nothing after {timeout}s") from last


def eventually(check, timeout=5):
    """`until`, for something that may not come: False then."""
    try:
        return until(check, timeout)
    except RuntimeError:
        return False


def reached(path):
    return [r for r in Fixture.requests if r.partition("/")[2] == path.lstrip("/")]


def install(folder):
    """The fixture extension, loaded. Its id, and a function that reads what
    its listener has heard."""
    for name, data in {"manifest.json": json.dumps(MANIFEST), "background.js": BACKGROUND,
                       "background.html": '<script src="background.js"></script>',
                       "report.html": "<title>Report</title>", "blocked.html": "<title>Blocked</title>"}.items():
        (folder / name).write_text(data)
    sv.cmd({"do": "ext-folder", "path": str(folder), "yes": True})
    ext = until(lambda: next((e for e in sv.cmd({"do": "extensions"})["extensions"] if e["loaded"]), None))
    page = sv.cmd({"do": "ext-page", "id": ext["id"], "path": "report.html"})["id"]
    until(lambda: sv.ev(page, "document.title === 'Report'"))

    def report():
        sv.ev(page, "window.report = null; chrome.runtime.sendMessage('report', rows => window.report = rows); 1")
        return json.loads(until(lambda: sv.ev(page, "window.report && JSON.stringify(window.report)")))

    def release():
        sv.ev(page, "chrome.runtime.sendMessage('release'); 1")

    return ext["id"], report, release


def loaded(tab, name, host=None):
    """Waits for the tab to show /NAME, then gives the scripts that ran."""
    where = f" && location.host === '{host}'" if host else ""
    until(lambda: sv.ev(tab, f"document.readyState === 'complete' && location.pathname === '/{name}'{where}"), 20)
    return json.loads(sv.ev(tab, "JSON.stringify(window.ran || [])"))


def opened(name):
    """A regular tab on /NAME, whatever tab is in front (a private one opens
    its neighbours private)."""
    tab = sv.cmd({"do": "open", "url": f"{sv.BASE}/{name}"})["id"]
    return tab, loaded(tab, name)


def fetch(tab, path):
    sv.ev(tab, f"""window.result = null; fetch('/{path}').then(() => window.result = 'loaded',
        () => window.result = 'denied'); 1""")


def result(tab, timeout=15):
    return until(lambda: sv.ev(tab, "window.result"), timeout)


def timed(tab, path, limit=30):
    """Milliseconds a fetch of /PATH took, by the page's own clock: below
    zero for one that failed. None for one still out after `limit` seconds."""
    sv.ev(tab, f"""window.took = null; (() => {{ const began = performance.now();
        fetch('/{path}').then(() => window.took = performance.now() - began,
                             () => window.took = began - performance.now()); }})(); 1""")
    deadline = time.monotonic() + limit
    while time.monotonic() < deadline:
        took = sv.ev(tab, "window.took")
        if took is not None:
            return took
        time.sleep(0.05)
    return None


def signalled(process, how):
    """A WebKit process of the Search under test, signalled. Never 0 or
    below, which would be this test's own process group."""
    if not isinstance(process, int) or process <= 1:
        raise RuntimeError(f"no process to signal: {process!r}")
    os.kill(process, how)


def state(tab=None, **more):
    return sv.cmd({"do": "ext-blocking", **({"tab": tab} if tab else {}), **more})


def run(folder):
    test = sv.T()
    sv.srv.RequestHandlerClass = Fixture
    sv.setup()
    try:
        sv.launch(measure=True)
        ext, report, release = install(folder)
        select = {"do": "ext-blocking", "id": ext}
        test.ok("the switch takes the installed copy", sv.cmd(dict(select, on=True))["selected"] == ext)

        # Two tabs on one address, told apart, sharing one inspector process.
        first, ran = opened("page-same")
        second, _ = opened("page-same")
        first_pid = state(first)["state"]["inspectorProcess"]
        second_pid = state(second)["state"]["inspectorProcess"]
        test.ok("armed regular tabs share one inspector process",
                isinstance(first_pid, int) and first_pid > 0 and first_pid == second_pid, (first_pid, second_pid))
        test.ok("a script the listener cancels neither runs nor reaches the server",
                ran == ["/allow-page-same.js"] and not reached("/deny-page-same.js"), (ran, Fixture.requests))
        fetch(first, "first")
        fetch(second, "second")
        test.ok("both tabs finish what the listener allows", result(first) == result(second) == "loaded")
        rows = report()
        ids = {r["id"] for r in rows if r["path"] in ("/first", "/second")}
        test.ok("two tabs on the same address are asked under their own WebKit ids", len(ids) == 2, rows)
        test.ok("the listener hears each allowed request once",
                sum(r["path"] in ("/first", "/second") for r in rows) == 2, rows)
        test.ok("it is asked as the main frame", all(r["frame"] == 0 and r["parent"] == -1
                for r in rows if r["path"] in ("/first", "/second", "/page-same")), rows)
        fetch(second, "deny")
        test.ok("a cancelled fetch fails without reaching the server", result(second) == "denied" and not reached("/deny"))

        # What the listener may change, and what it may not.
        fetch(second, "strip?track=1&keep=2")
        test.ok("a parameter the listener takes off never reaches the server",
                result(second) == "loaded" and reached("/strip?keep=2") and not any("track" in r for r in Fixture.requests),
                Fixture.requests)
        fetch(second, "elsewhere")
        test.ok("a request is never replayed at another address", result(second) == "loaded"
                and reached("/elsewhere") and not any("-sent" in r for r in Fixture.requests), Fixture.requests)
        sv.ev(second, """window.standin = null; const s = document.createElement('script'); s.src = '/standin.js';
            s.onload = () => window.standin = 'ran'; s.onerror = () => window.standin = 'blocked'; document.head.append(s); 1""")
        test.ok("a request answered with the extension's own stand-in is blocked",
                until(lambda: sv.ev(second, "window.standin")) == "blocked" and not reached("/standin.js"), Fixture.requests)

        # A request is held with its body, and sent with it.
        sv.ev(second, """window.sent = null; (async () => {
            const body = new Uint8Array(1 << 20).map((_, i) => i % 251);
            const digest = [...new Uint8Array(await crypto.subtle.digest('SHA-256', body))]
                .map(byte => byte.toString(16).padStart(2, '0')).join('');
            await fetch('/strip?track=1&upload=1', {method: 'POST', body});
            window.sent = body.length + ' ' + digest;
        })().catch(error => window.sent = 'failed: ' + error); 1""")
        sent = until(lambda: sv.ev(second, "window.sent"), 30)
        test.ok("a megabyte posted arrives whole, and a POST is sent to the address it was made for",
                sent.startswith("1048576 ") and Fixture.posted.get("/strip?track=1&upload=1") == sent, (sent, Fixture.posted))

        sv.ev(second, """window.named = null; const n = document.createElement('script');
            n.src = 'http://u:p@' + location.host + '/deny-named.js'; n.onload = () => window.named = 'ran';
            n.onerror = () => window.named = 'blocked'; document.head.append(n);
            new Image().src = 'http://u:p@' + location.host + '/strip?track=9&keep=2'; 1""")
        test.ok("a request with a name and password in its address is asked about without them, and can be refused",
                until(lambda: sv.ev(second, "window.named")) == "blocked" and not reached("/deny-named.js")
                and [r["user"] for r in report() if r["path"] == "/deny-named.js"] == [""], report()[-3:])
        test.ok("and is sent as it is or not at all, never rewritten",
                bool(eventually(lambda: reached("/strip?track=9&keep=2"))), Fixture.requests[-4:])

        # WebKit refuses every preload on a page whose requests it may hold;
        # the page is given a few lines that make up for it (`mend`).
        styled = sv.cmd({"do": "open", "url": f"{sv.BASE}/preloads"})["id"]
        until(lambda: sv.ev(styled, "document.readyState === 'complete' && location.pathname === '/preloads'"), 20)
        look = "JSON.stringify([getComputedStyle(p).color, getComputedStyle(p).backgroundColor, window.said])"
        eventually(lambda: json.loads(sv.ev(styled, look))[0] == "rgb(1, 2, 3)")
        time.sleep(0.5)
        color, ground, said = json.loads(sv.ev(styled, look))
        test.ok("a stylesheet a page applies once its preload has loaded is applied",
                color == "rgb(1, 2, 3)" and said.count("load") >= 3, (color, said))
        test.ok("and one the listener cancels is not, nor asked for of the server",
                ground != "rgb(4, 5, 6)" and "error" in said and not reached("/deny-sheet.css"), (ground, said))
        sv.cmd({"do": "close", "id": styled})

        # Only the main frame's requests are asked about.
        asked = state()["state"]["asked"]
        framed, ran = opened("framed-scope")
        until(lambda: reached("/allow-inner-same.js") and reached("/allow-inner-cross.js"))
        time.sleep(0.5)
        test.ok("the main frame's cancelled script is blocked on a page with frames",
                ran == ["/allow-framed-scope.js"] and not reached("/deny-framed-scope.js"), (ran, Fixture.requests))
        test.ok("a frame's own requests are sent as they would be with the switch off",
                all(reached(p) for p in ("/inner-same", "/inner-cross", "/deny-inner-same.js", "/deny-inner-cross.js")),
                Fixture.requests)
        counts = state(framed, counts=True)["counts"]
        test.ok("they are passed on without being asked about",
                state()["state"]["asked"] - asked == 3 and counts.get("passed", 0) >= 6 and counts.get("held") == 0,
                (state()["state"]["asked"] - asked, counts))
        rows = [r for r in report() if "inner" in r["path"]]
        test.ok("the listener still hears a frame's requests from WebKit, once each",
                sorted(r["path"] for r in rows) == sorted(["/inner-same", "/inner-cross", "/deny-inner-same.js",
                "/allow-inner-same.js", "/deny-inner-cross.js", "/allow-inner-cross.js"])
                and all(r["frame"] != 0 for r in rows), rows)

        # Another site is another WebKit process: its first requests too.
        Fixture.requests.clear()
        sv.cmd({"do": "go", "id": first, "url": f"{OTHER}/page-typed"})
        ran = loaded(first, "page-typed", f"localhost:{PORT}")
        test.ok("after going to another site, the page's first script is already blocked",
                ran == ["/allow-page-typed.js"] and not reached("/deny-page-typed.js"), (ran, Fixture.requests))
        sv.ev(first, f"location.href = '{sv.BASE}/page-link'; 1")
        ran = loaded(first, "page-link", f"127.0.0.1:{PORT}")
        test.ok("and after a page sends itself to another site",
                ran == ["/allow-page-link.js"] and not reached("/deny-page-link.js"), (ran, Fixture.requests))
        rows = [r for r in report() if r["type"] == "main_frame" and r["path"] in ("/page-typed", "/page-link")]
        test.ok("the listener is asked about both of those pages themselves", len(rows) == 2, rows)
        # A page on another site refused outright: WebKit drops the process
        # it had ready for it, the cancel's answer with it.
        missed = state()["state"]["missed"]
        sv.cmd({"do": "go", "id": first, "url": f"{OTHER}/deny-whole-page"})
        eventually(lambda: any(r["path"] == "/deny-whole-page" for r in report()))
        time.sleep(1.5)
        test.ok("a page on another site that the listener refuses is not asked for, and that counts as no miss",
                not reached("/deny-whole-page") and state()["state"]["missed"] == missed
                and [r["type"] for r in report() if r["path"] == "/deny-whole-page"] == ["main_frame"], state())
        sv.cmd({"do": "go", "id": first, "url": f"{sv.BASE}/page-onward"})
        ran = loaded(first, "page-onward", f"127.0.0.1:{PORT}")
        test.ok("and the tab's next page is checked as before",
                ran == ["/allow-page-onward.js"] and not reached("/deny-page-onward.js"), ran)
        test.ok("one inspector for the tab through all of it",
                state(first)["state"]["bridge"] and state()["state"]["live"] == 3, state(first))
        test.ok("nothing has gone unchecked so far", not state()["warning"], state())

        # What a page sends as it is left for another site. By then WebKit
        # no longer passes on what that page says, and a request held there
        # would never be sent: the page is let go first, once what it
        # already holds has its answers. (Not covered, and a limit: what a
        # page asks for in the very instant it starts to leave, which WebKit
        # ends while it is held.)
        leaving, _ = opened("page-leaving")
        Fixture.requests.clear()
        missed = state()["state"]["missed"]
        sv.ev(leaving, f"""addEventListener('pagehide', () => navigator.sendBeacon('/allow-last-word', 'x'));
            fetch('/deny-on-the-way', {{keepalive: true}}).catch(() => {{}}); fetch('/allow-on-the-way', {{keepalive: true}});
            setTimeout(() => {{ location.href = '{OTHER}/page-left'; }}, 100); 1""")
        ran = loaded(leaving, "page-left", f"localhost:{PORT}")
        sent = eventually(lambda: reached("/allow-last-word") and reached("/allow-on-the-way"))
        test.ok("a beacon a page sends as it is left for another site is sent", bool(sent), Fixture.requests)
        test.ok("what it asked for shortly before stays as answered: a cancelled request is not sent, and nothing is missed",
                not reached("/deny-on-the-way") and state()["state"]["missed"] == missed, Fixture.requests)
        test.ok("and the page it left for is checked from its first script",
                ran == ["/allow-page-left.js"] and not reached("/deny-page-left.js"), ran)
        sv.ev(leaving, "navigator.sendBeacon('/deny-beacon', 'x'); navigator.sendBeacon('/allow-beacon', 'x'); 1")
        test.ok("a beacon from a page that stays is checked like any request",
                bool(eventually(lambda: reached("/allow-beacon"))) and not reached("/deny-beacon"), Fixture.requests)
        sv.cmd({"do": "close", "id": leaving})

        # Left alone for a while. WebKit puts the process of a page nobody
        # can see to sleep, the inspector's page is one, and the first request
        # after that waited fifteen seconds for it to wake.
        time.sleep(8)
        took = timed(first, "allow-after-idle")
        test.ok("after sitting idle, a request is answered without a wait", took is not None and 0 <= took < 1000, took)
        took = timed(first, "deny-after-idle")
        test.ok("and one the listener cancels is cancelled as fast", took is not None and -1000 < took < 0
                and not reached("/deny-after-idle"), took)
        time.sleep(8)
        began = time.monotonic()
        sv.cmd({"do": "go", "id": first, "url": f"{OTHER}/page-rested"})
        ran = loaded(first, "page-rested", f"localhost:{PORT}")
        test.ok("nor does going to another site wait, and its first script is blocked",
                ran == ["/allow-page-rested.js"] and time.monotonic() - began < 5 and not reached("/deny-page-rested.js"),
                (ran, time.monotonic() - began))
        test.ok("still nothing unchecked", not state()["warning"], state())

        # WebKit keeps for an inspector what a page is sent, and is made to
        # let go past a limit, brought down here: the page's network tools
        # go off and on again once it has started no request for a while.
        # No request goes unasked for it, and none the listener cancels gets
        # out.
        state(keeps=300_000)
        bulky, _ = opened("page-bulky")
        Fixture.requests.clear()
        sv.ev(bulky, """window.bulk = null; (async () => {
            let loaded = 0, denied = 0;
            for (let burst = 0; burst < 6; burst++) {
                const all = [0, 1, 2, 3].map(i => fetch('/bulk-' + burst + '-' + i).then(r => r.text()).then(() => loaded++, () => {}));
                all.push(fetch('/deny-bulk-' + burst).then(() => {}, () => denied++));
                await Promise.all(all);
                await new Promise(rest => setTimeout(rest, 400));
            }
            return [loaded, denied];
        })().then(done => window.bulk = JSON.stringify(done)); 1""")
        said = json.loads(until(lambda: sv.ev(bulky, "window.bulk"), 60))
        counts = {}
        deadline = time.monotonic() + 10
        while time.monotonic() < deadline and counts.get("emptied", 0) < 3:
            counts = state(bulky, counts=True).get("counts") or {}
            time.sleep(0.2)
        heard = [r for r in report() if r["path"].startswith(("/bulk-", "/deny-bulk-"))]
        test.ok("what WebKit keeps of a page's responses is let go at a quiet moment",
                said == [24, 6] and counts.get("emptied", 0) >= 3, (said, counts))
        test.ok("and no request went unasked or got out for it",
                counts.get("slipped") == 0 and len(heard) == 30 and not any("/deny-bulk-" in r for r in Fixture.requests)
                and not state()["warning"], (counts, len(heard), state()["warning"]))
        took = timed(bulky, "deny-after-bulk")
        test.ok("the tab is checked as before afterwards", took is not None and -1000 < took < 0
                and not reached("/deny-after-bulk"), took)
        state(keeps=32 * 1024 * 1024)
        sv.cmd({"do": "close", "id": bulky})

        # A listener that fails, and one that stops answering.
        fetch(second, "throws")
        test.ok("a listener that throws lets the request through, and Settings says so",
                result(second) == "loaded" and reached("/throws") and bool(state()["warning"]), state())
        fetch(second, "stall-once")
        began = time.monotonic()
        test.ok("a request the listener doesn't answer is sent after about a second",
                result(second) == "loaded" and 0.8 < time.monotonic() - began < 3 and reached("/stall-once"),
                time.monotonic() - began)
        test.ok("one slow answer doesn't let the tab go", state(second)["state"]["bridge"])
        fetch(second, "deny-after-one")
        test.ok("the next request is still checked", result(second) == "denied")
        state(rests=3)
        sv.ev(second, """window.result = null; Promise.allSettled(['a', 'b', 'c'].map(n => fetch('/stall-' + n)))
            .then(all => window.result = all.map(r => r.status).join()); 1""")
        test.ok("three unanswered in a row are all sent", result(second) == "fulfilled,fulfilled,fulfilled")
        asked = state()["state"]["asked"]
        took = timed(second, "deny-resting")
        test.ok("the extension is then left unasked for a while, and requests go without waiting",
                took is not None and 0 <= took < 600 and reached("/deny-resting") and state()["state"]["asked"] == asked
                and state(second)["state"]["bridge"], (took, state(second)))
        time.sleep(3.2)
        took = timed(second, "deny-rested")
        test.ok("after that it is asked again, and what it cancels is cancelled",
                took is not None and -1000 < took < 0 and not reached("/deny-rested"), took)
        state(rests=30)
        sv.cmd({"do": "go", "id": second, "url": f"{sv.BASE}/page-again"})
        ran = loaded(second, "page-again")
        test.ok("and the tab's next load is checked", ran == ["/allow-page-again.js"] and state(second)["state"]["bridge"], ran)

        # The switch, a permission and the extension itself, each taken away
        # while a request waits.
        fetch(second, "stall-off")
        until(lambda: any(r["path"] == "/stall-off" for r in report()))
        began = time.monotonic()
        sv.cmd(dict(select, on=False))
        test.ok("turning the switch off sends a waiting request at once",
                result(second) == "loaded" and time.monotonic() - began < 0.8, time.monotonic() - began)
        test.ok("and lets every tab go, its inspector with it",
                state()["state"]["live"] == 0 and not state(second)["state"]["inspectorConnected"]
                and not state(first)["state"]["inspectorConnected"], (state(first), state(second)))
        fetch(second, "deny")
        test.ok("an open tab's requests go again without a reload", result(second) == "loaded")
        sv.cmd(dict(select, on=True))
        third, _ = opened("page-third")
        sv.ev(third, """window.took = null; (() => { const began = performance.now();
            fetch('/late').then(() => window.took = performance.now() - began, () => window.took = -1); })(); 1""")
        until(lambda: any(r["path"] == "/late" for r in report()))
        sv.cmd({"do": "ext-sites", "id": ext, "mode": "some", "hosts": ["example.com"]})
        release()
        took = until(lambda: sv.ev(third, "window.took"), 10)
        # Ahead of the deadline, which would have sent it as well.
        test.ok("an answer that comes after the site was taken away is not applied", 0 < took < 950 and reached("/late"), took)
        fetch(third, "deny-unseen")
        test.ok("nor is the extension asked about a site it may not see",
                result(third) == "loaded" and not any(r["path"] == "/deny-unseen" for r in report()), report()[-2:])
        sv.cmd({"do": "ext-sites", "id": ext, "mode": "all"})
        fetch(third, "deny")
        test.ok("given the site back, it is asked again", result(third) == "denied")

        # A page the listener blocks by sending its tab to a page of its own,
        # as uBlock Origin does: Search swaps the tab for one that can show an
        # extension's page, and the request held in the old one goes with it.
        Fixture.requests.clear()
        fourth, _ = opened("page-fourth")
        sv.cmd({"do": "go", "id": fourth, "url": f"{sv.BASE}/swap"})
        shown = until(lambda: [t for t in sv.cmd({"do": "tabs"})["tabs"] if t["url"].endswith("/blocked.html")])
        time.sleep(2.5)
        test.ok("a page blocked by sending its tab elsewhere never reaches the server",
                len(shown) == 1 and not reached("/swap"), (shown, Fixture.requests))
        # The same from a site the tab was on before, where WebKit has a
        # process waiting and the page is quickest to go: one time in five
        # the refused request got out, the swap ahead of the cancel.
        for i in range(10):
            back, _ = opened(f"page-was{i}")
            sv.cmd({"do": "go", "id": back, "url": f"{OTHER}/page-away{i}"})
            loaded(back, f"page-away{i}", f"localhost:{PORT}")
            sv.cmd({"do": "go", "id": back, "url": f"{sv.BASE}/swap?{i}"})
            sent = until(lambda: [t for t in sv.cmd({"do": "tabs"})["tabs"]
                                  if t["url"].endswith("/blocked.html") and t["id"] != shown[0]["id"]])
            time.sleep(0.8)
            sv.cmd({"do": "close", "id": sent[0]["id"]})
        test.ok("nor does it, ten times over, from a site the tab was on before",
                not any("/swap" in r for r in Fixture.requests), [r for r in Fixture.requests if "/swap" in r])
        fifth, _ = opened("page-fifth")
        fetch(fifth, "late")
        until(lambda: sum(r["path"] == "/late" for r in report()) == 2)
        sv.cmd({"do": "close", "id": fifth})
        time.sleep(2.5)
        test.ok("a request held in a tab that closes is not sent after it", not reached("/late"), Fixture.requests)
        test.ok("and the closed tabs are let go", state()["state"]["live"] == 1, state())
        select_again = sv.cmd(dict(select, on=False)), sv.cmd(dict(select, on=True))
        test.ok("the line under the switch is cleared by turning it", not select_again[1]["warning"], select_again[1])

        # Re-arm `third` after the toggle so it acts as a live sibling tab.
        sv.cmd({"do": "go", "id": third, "url": f"{sv.BASE}/page-third"})
        loaded(third, "page-third")

        # What an armed tab's inspector holds is not Web Inspector: it runs in
        # the profile's single shared inspector process instead of one per tab.
        sixth, _ = opened("page-sixth")
        shared_pid = state(third)["state"]["inspectorProcess"]
        test.ok("an armed tab's inspector has not loaded Web Inspector and shares the profile's process",
                state(sixth, counts=True)["counts"].get("whole") is False
                and state(sixth)["state"]["inspectorProcess"] == shared_pid, (state(sixth, counts=True), shared_pid))
        # The inspector closed under an armed tab, as WebKit closes one.
        # WebKit then holds nothing for it.
        state(sixth, inspector="close")
        took = timed(sixth, "deny-inspector-closed")
        test.ok("its inspector closed under it, a tab's requests go unchecked and without a wait",
                took is not None and 0 <= took < 1000 and reached("/deny-inspector-closed"), took)
        sv.cmd({"do": "go", "id": sixth, "url": f"{sv.BASE}/page-reopened"})
        ran = loaded(sixth, "page-reopened")
        test.ok("its next load is checked again, and Settings says what went by",
                ran == ["/allow-page-reopened.js"] and state(sixth)["state"]["bridge"]
                and state(sixth)["state"]["inspectorProcess"] == shared_pid
                and "Request blocking stopped" in state()["warning"], (ran, state(sixth)))

        # Web Inspector opened on an armed tab, from View › Web Inspector. A
        # page has one inspector: the one out of sight gives way, what comes
        # up is Web Inspector whole in its own default process pool, the tab
        # is left alone while it is open, and sibling armed tabs stay untouched.
        before = state()["state"]["missed"]
        sv.cmd({"do": "select", "id": sixth})
        state(sixth, inspector="toggle")
        whole = until(lambda: (s := state(sixth, counts=True))["state"]["inspectorVisible"] and s["counts"].get("whole"), 15)
        now = state(sixth)["state"]
        sibling_during_wi = timed(third, "deny-while-inspecting")
        test.ok("Web Inspector opened on an armed tab uses its own process, leaves sibling tabs armed",
                whole is True and not now["bridge"] and now["inspectorConnected"] and now["inspectorVisible"]
                and now["inspectorProcess"] != shared_pid
                and state(third)["state"]["bridge"] and state(third)["state"]["inspectorProcess"] == shared_pid
                and sibling_during_wi is not None and -1000 < sibling_during_wi < 0
                and not reached("/deny-while-inspecting"), (now, state(third), sibling_during_wi))
        sv.cmd({"do": "go", "id": sixth, "url": f"{sv.BASE}/page-inspected"})
        ran = loaded(sixth, "page-inspected")
        test.ok("with Web Inspector open a tab is not asked about, and nothing is said of it",
                sorted(ran) == ["/allow-page-inspected.js", "/deny-page-inspected.js"]
                and not state(sixth)["state"]["bridge"] and state()["state"]["missed"] == before, (ran, state(sixth)))
        state(sixth, inspector="toggle")
        until(lambda: not state(sixth)["state"]["inspectorConnected"], 10)
        sv.cmd({"do": "go", "id": sixth, "url": f"{sv.BASE}/page-uninspected"})
        ran = loaded(sixth, "page-uninspected")
        after = state(sixth, counts=True)
        test.ok("closed, the tab rejoins the shared process on its next load (even within 60s)",
                ran == ["/allow-page-uninspected.js"] and after["state"]["bridge"]
                and after["counts"].get("whole") is False
                and after["state"]["inspectorProcess"] == shared_pid, (ran, after, shared_pid))
        # Asked of WebKit itself, not through Search, as nothing here does:
        # the page out of sight finds itself in a window, and gives way then.
        state(sixth, inspector="show")
        whole = until(lambda: state(sixth, counts=True)["counts"].get("whole"), 15)
        now = state(sixth)["state"]
        test.ok("Web Inspector asked of WebKit itself takes its own process and leaves siblings armed",
                whole is True and not now["bridge"] and now["inspectorVisible"]
                and now["inspectorProcess"] != shared_pid
                and state(third)["state"]["bridge"] and state(third)["state"]["inspectorProcess"] == shared_pid,
                (now, state(third)))
        state(sixth, inspector="toggle")
        until(lambda: not state(sixth)["state"]["inspectorConnected"], 10)

        # Shared inspector process killed: held requests fail open immediately
        # and every affected tab automatically re-arms on a fresh shared process
        # without reloading.
        seventh, _ = opened("page-seventh")
        seventh_mate, _ = opened("page-seventh-mate")
        dead_pid = state(seventh)["state"]["inspectorProcess"]
        recovered_before = state()["state"]["recovered"]
        before = state()["state"]["missed"]
        sv.ev(seventh, """window.took = null; (() => { const began = performance.now();
            fetch('/stall-orphan').then(() => window.took = performance.now() - began, () => window.took = -1); })(); 1""")
        until(lambda: any(r["path"] == "/stall-orphan" for r in report()))
        signalled(dead_pid, signal.SIGKILL)
        took = until(lambda: sv.ev(seventh, "window.took"), 10)
        test.ok("a request held when the shared inspector process dies is sent, ahead of its deadline",
                0 < took < 950 and reached("/stall-orphan"), took)
        until(lambda: state(seventh)["state"]["bridge"] and state(seventh_mate)["state"]["bridge"], 15)
        healed_pid = state(seventh)["state"]["inspectorProcess"]
        test.ok("every affected tab auto-heals onto a new shared inspector process without reload",
                healed_pid > 0 and healed_pid != dead_pid
                and state(seventh_mate)["state"]["inspectorProcess"] == healed_pid
                and state()["state"]["recovered"] >= recovered_before + 2
                and state()["state"]["missed"] > before,
                (healed_pid, dead_pid, state(seventh), state(seventh_mate)))
        heal_seventh = timed(seventh, "deny-after-kill-heal")
        heal_mate = timed(seventh_mate, "deny-mate-after-kill-heal")
        test.ok("both auto-healed tabs block requests without a reload",
                heal_seventh is not None and -1000 < heal_seventh < 0 and not reached("/deny-after-kill-heal")
                and heal_mate is not None and -1000 < heal_mate < 0 and not reached("/deny-mate-after-kill-heal"),
                (heal_seventh, heal_mate))
        sv.cmd({"do": "close", "id": seventh_mate})

        # Shared inspector process frozen (`SIGSTOP`): O(1) heartbeat detects
        # the stall within seconds, fails open held requests, and auto-heals
        # onto a healthy shared process even before SIGCONT.
        eighth, _ = opened("page-eighth")
        frozen_pid = state(eighth)["state"]["inspectorProcess"]
        before = state()["state"]["missed"]
        recovered_before = state()["state"]["recovered"]
        signalled(frozen_pid, signal.SIGSTOP)
        try:
            took = timed(eighth, "deny-stalled", limit=20)
            test.ok("a frozen shared inspector process lets held requests go within seconds",
                    took is not None and 0 <= took < 9000 and reached("/deny-stalled"), (took, state(eighth)))
            until(lambda: state(eighth)["state"]["bridge"], 15)
            fresh_pid = state(eighth)["state"]["inspectorProcess"]
            post_freeze = timed(eighth, "deny-after-freeze-heal")
            test.ok("and auto-heals onto a brand-new shared process even while the old one stays frozen",
                    fresh_pid > 0 and fresh_pid != frozen_pid
                    and state()["state"]["missed"] > before
                    and state()["state"]["recovered"] > recovered_before
                    and post_freeze is not None and -1000 < post_freeze < 0
                    and not reached("/deny-after-freeze-heal"),
                    (fresh_pid, frozen_pid, post_freeze, state(eighth)))
        finally:
            signalled(frozen_pid, signal.SIGCONT)

        # Noisy-tab contention: a flood beyond per-tab capacity trips the per-tab
        # cap on the noisy tab while a sibling sharing the same inspector process
        # continues blocking and answering quickly without leaked held requests.
        noisy, _ = opened("page-noisy")
        quiet_mate, _ = opened("page-quiet-mate")
        sv.ev(noisy, """window.burstDone = null;
            Promise.allSettled(Array.from({length: 300}, (_, i) => fetch('/allow-burst-' + i)))
                .then(r => window.burstDone = r.length); 1""")
        sib_deny = timed(quiet_mate, "deny-sibling-during-burst")
        sib_allow = timed(quiet_mate, "allow-sibling-during-burst")
        burst_done = until(lambda: sv.ev(noisy, "window.burstDone"), 30)
        test.ok("per-tab contention caps protect sibling tabs sharing the inspector process",
                burst_done == 300
                and sib_deny is not None and -1000 < sib_deny < 0 and not reached("/deny-sibling-during-burst")
                and sib_allow is not None and 0 <= sib_allow < 2000 and reached("/allow-sibling-during-burst")
                and state(quiet_mate, counts=True)["counts"].get("held") == 0,
                (burst_done, sib_deny, sib_allow, state(quiet_mate, counts=True)))
        sv.cmd({"do": "close", "id": noisy})
        sv.cmd({"do": "close", "id": quiet_mate})

        # Circuit breaker: more than three crash waves within a minute stops
        # auto-rearming and fails open until the switch is turned off and on.
        sv.cmd(dict(select, on=False))
        sv.cmd(dict(select, on=True))
        sv.cmd({"do": "go", "id": eighth, "url": f"{sv.BASE}/page-breaker"})
        loaded(eighth, "page-breaker")
        for _ in range(3):
            until(lambda: state(eighth)["state"]["bridge"], 15)
            prev_pid = state(eighth)["state"]["inspectorProcess"]
            signalled(prev_pid, signal.SIGKILL)
            until(lambda p=prev_pid: (s := state(eighth)["state"])["bridge"] and s.get("inspectorProcess", 0) not in (0, p), 15)
        cur_pid = state(eighth)["state"]["inspectorProcess"]
        signalled(cur_pid, signal.SIGKILL)
        breaker_tripped = until(lambda: "repeated crashes" in state()["state"]["lastMissed"] and not state(eighth)["state"]["bridge"], 10)
        took = timed(eighth, "deny-circuit-broken")
        test.ok("circuit breaker stops auto-healing after repeated crash waves and fails open",
                breaker_tripped and took is not None and 0 <= took < 1000 and reached("/deny-circuit-broken"),
                (breaker_tripped, took, state(eighth)))
        sv.cmd(dict(select, on=False))
        sv.cmd(dict(select, on=True))
        sv.cmd({"do": "go", "id": third, "url": f"{sv.BASE}/page-third"})
        loaded(third, "page-third")
        sv.cmd({"do": "go", "id": eighth, "url": f"{OTHER}/page-unstuck"})
        ran = loaded(eighth, "page-unstuck", host=f"localhost:{PORT}")
        test.ok("toggling the switch resets the circuit breaker and checks the next load",
                ran == ["/allow-page-unstuck.js"] and state(eighth)["state"]["bridge"], (ran, state(eighth)))

        # Back and forward. WebKit keeps a page it left, to show it again as
        # it was, and that page has the rule from before it left: put there
        # a second time WebKit refuses it, which once let the tab go.
        ninth, _ = opened("page-ninth")
        sv.cmd({"do": "go", "id": ninth, "url": f"{OTHER}/page-onward"})
        loaded(ninth, "page-onward", f"localhost:{PORT}")
        before = state()["state"]["missed"]
        sv.ev(ninth, "history.back(); 1")
        until(lambda: sv.ev(ninth, "location.pathname === '/page-ninth' && document.readyState === 'complete'"))
        back = timed(ninth, "deny-after-back")
        sv.ev(ninth, "history.forward(); 1")
        until(lambda: sv.ev(ninth, "location.pathname === '/page-onward' && document.readyState === 'complete'"))
        forward = timed(ninth, "deny-after-forward")
        test.ok("a page gone back to, and one gone forward to, is checked as before",
                back is not None and -1000 < back < 0 and forward is not None and -1000 < forward < 0
                and not reached("/deny-after-back") and not reached("/deny-after-forward")
                and state(ninth)["state"]["bridge"] and state()["state"]["missed"] == before, (back, forward, state(ninth)))

        # A page's process gone. Search loads the page again in a new one:
        # at once for the tab in front, when it is next shown for one behind,
        # and on reload if navigated while still behind.
        # WebKit keeps the old inspector until that process is there and
        # hears nothing through it, so the new page is armed as its first
        # navigation waits to be let go.
        for place in ("front", "behind", "reloaded"):
            name = f"page-ended-{place}"
            ended, _ = opened(name)
            if place == "front":
                sv.cmd({"do": "select", "id": ended})
            else:
                opened("page-cover")
            process = next(t["process"] for t in sv.cmd({"do": "tabs"})["tabs"] if t["id"] == ended)
            before = state()["state"]["missed"]
            Fixture.requests.clear()
            signalled(process, signal.SIGKILL)
            if place != "front":
                time.sleep(1)
                waited = not reached(f"/{name}")
                if place == "behind":
                    sv.cmd({"do": "select", "id": ended})
                else:
                    sv.cmd({"do": "go", "id": ended, "url": f"{sv.BASE}/{name}"})
            again = eventually(lambda: reached(f"/{name}"), 20)
            ran = loaded(ended, name) if again else None
            took = timed(ended, "deny-after-end") if again else None
            test.ok(f"a page loaded again after its process ended is checked from its first script (the tab {place})",
                    ran == [f"/allow-{name}.js"] and not reached(f"/deny-{name}.js") and took is not None and -1000 < took < 0
                    and not reached("/deny-after-end") and (place == "front" or waited)
                    and state(ended)["state"]["bridge"] and state()["state"]["missed"] == before,
                    (ran, took, Fixture.requests, state(ended)))
            rows = [r for r in report() if r["path"] == f"/{name}"]
            test.ok("and the listener was asked about that page itself, both times", len(rows) == 2, rows)

        # A page whose answer asks for a browsing context of its own, as many
        # large sites' do. WebKit then moves the load to a new process, which
        # takes over the request the old one sent. Held there, WebKit sent it
        # afresh, the answer asked for the same again, and so on without end:
        # the page never loaded, and a form was posted over and over.
        before = state()["state"]["missed"]
        Fixture.requests.clear()
        apart = sv.cmd({"do": "open", "url": f"{sv.BASE}/apart-first"})["id"]
        ran = eventually(lambda: loaded(apart, "apart-first"), 15)
        time.sleep(1)
        test.ok("a page WebKit moves to a process of its own as its answer arrives loads, is asked for once, and is checked",
                ran == ["/allow-apart-first.js"] and len(reached("/apart-first")) == 1 and not reached("/deny-apart-first.js")
                and state(apart)["state"]["bridge"] and state()["state"]["missed"] == before, (ran, Fixture.requests, state(apart)))
        took = timed(apart, "deny-apart")
        test.ok("and what it asks for afterwards is checked", took is not None and -1000 < took < 0 and not reached("/deny-apart"), took)
        Fixture.requests.clear()
        sv.cmd({"do": "go", "id": apart, "url": f"{sv.BASE}/page-plain"})
        loaded(apart, "page-plain")
        sv.ev(apart, """(() => { const form = document.createElement('form'); form.method = 'POST'; form.action = '/apart-posted';
            const field = document.createElement('input'); field.name = 'a'; field.value = 'b'; form.append(field);
            document.body.append(form); form.submit(); })(); 1""")
        posted = eventually(lambda: sv.ev(apart, "document.title === 'posted' && document.readyState === 'complete'"), 15)
        time.sleep(1)
        test.ok("a form posted to such a page is posted once, and the page it gets is checked",
                bool(posted) and len(reached("/apart-posted")) == 1 and bool(reached("/allow-posted.js")) and not reached("/deny-posted.js")
                and state()["state"]["missed"] == before, (posted, Fixture.requests, state(apart)))

        # A held cross-site navigation replaced before its cancel arrives is
        # not treated as already sent in the next provisional page.
        sv.cmd({"do": "go", "id": apart, "url": f"{sv.BASE}/page-plain"})
        loaded(apart, "page-plain")
        Fixture.requests.clear()
        seen_before = len([r for r in report() if r["path"] == "/late-deny"])
        sv.cmd({"do": "go", "id": apart, "url": f"{OTHER}/late-deny"})
        until(lambda: len([r for r in report() if r["path"] == "/late-deny"]) > seen_before)
        sv.cmd({"do": "go", "id": apart, "url": f"{OTHER}/late-deny"})
        until(lambda: len([r for r in report() if r["path"] == "/late-deny"]) >= seen_before + 2, 10)
        time.sleep(0.6)
        test.ok("a held cross-site navigation replaced before its cancel verdict arrives still blocks the replacement",
                not reached("/late-deny") and len([r for r in report() if r["path"] == "/late-deny"]) == seen_before + 2,
                (Fixture.requests, [r for r in report() if r["path"] == "/late-deny"]))

        # A cross-site COOP page whose tracking parameter was stripped, and a
        # repeated navigation to a stripped cross-site address within the grace window.
        sv.cmd({"do": "go", "id": apart, "url": f"{sv.BASE}/page-plain"})
        loaded(apart, "page-plain")
        Fixture.requests.clear()
        sv.cmd({"do": "go", "id": apart, "url": f"{OTHER}/apart-strip?track=1&keep=2"})
        ran = eventually(lambda: loaded(apart, "apart-strip"), 15)
        time.sleep(0.5)
        test.ok("a cross-site COOP page with a stripped parameter loads once, stripped and checked",
                ran == ["/allow-apart-strip.js"] and len(reached("/apart-strip?keep=2")) == 1
                and not reached("/apart-strip?track=1&keep=2") and not reached("/deny-apart-strip.js")
                and state(apart)["state"]["bridge"], (ran, Fixture.requests, state(apart)))

        sv.cmd({"do": "go", "id": apart, "url": f"{sv.BASE}/page-plain"})
        loaded(apart, "page-plain")
        Fixture.requests.clear()
        sv.cmd({"do": "go", "id": apart, "url": f"{OTHER}/strip?track=1&keep=2"})
        eventually(lambda: reached("/strip?keep=2"), 5)
        sv.cmd({"do": "go", "id": apart, "url": f"{OTHER}/strip?track=1&keep=2"})
        until(lambda: sv.ev(apart, "document.readyState === 'complete' && location.pathname === '/strip'"), 15)
        time.sleep(0.5)
        test.ok("a repeated cross-site navigation to a stripped URL does not leak the tracking parameter",
                not reached("/strip?track=1&keep=2") and len(reached("/strip?keep=2")) >= 1, Fixture.requests)

        # A private tab is left alone.
        Fixture.requests.clear()
        private = sv.sp("private", url=f"{sv.BASE}/page-private")["activeID"]
        ran = loaded(private, "page-private")
        test.ok("a private tab is not asked about", sorted(ran) == ["/allow-page-private.js", "/deny-page-private.js"]
                and not state(private)["state"]["bridge"] and not state(private)["state"]["inspectorConnected"],
                (ran, state(private)))

        fetch(third, "stall-remove")
        until(lambda: any(r["path"] == "/stall-remove" for r in report()))
        began = time.monotonic()
        sv.cmd({"do": "ext-remove", "id": ext})
        test.ok("removing the extension sends a waiting request and clears the switch",
                result(third) == "loaded" and time.monotonic() - began < 0.8 and not state()["selected"]
                and not state()["state"]["on"] and state()["state"]["live"] == 0, state())
    finally:
        sv.finish()
    test.done()
    return bool(test.failed)


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="search-request-blocking-") as folder:
        raise SystemExit(run(Path(folder)))
