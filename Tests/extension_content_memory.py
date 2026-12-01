#!/usr/bin/env python3
"""Content-script-only sites allocate buffers for live documents, not the
whole manifest. Build Search.app first, then run this hidden, isolated probe.
The fixture uses local pages and invented hosts; no installed extensions.
"""
import json
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import threading
import time

import split_view as sv

sv.use("extension-content-memory")
BUNDLE = "com.officecommun.search.contentmemory"
work = Path(tempfile.mkdtemp(prefix="search-content-memory-"))
A = sv.BASE
B = A.replace("127.0.0.1", "localhost")


class Page(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path.startswith('/redirect'):
            target = self.path.split('to=', 1)[1]
            from urllib.parse import unquote
            self.send_response(302)
            self.send_header('Location', unquote(target))
            self.send_header('Content-Length', '0')
            self.end_headers()
            return
        body = b"""<!doctype html><html><head><script>
window.memoryAtStart = document.documentElement.dataset.memoryStart || '';
document.documentElement.dataset.pageStart = window.memoryAtStart;
window.wasRestored = false;
addEventListener('pageshow', event => { window.wasRestored = event.persisted; });
</script></head><body>local memory fixture</body></html>"""
        self.send_response(200)
        self.send_header("Content-Type", "text/html")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        if self.path.startswith('/long?slowbody'):
            self.wfile.flush()
            time.sleep(32)
        self.wfile.write(body)

    def log_message(self, *_args):
        pass


def wait_for(check, seconds=10):
    end = time.monotonic() + seconds
    while time.monotonic() < end:
        value = check()
        if value:
            return value
        time.sleep(0.1)
    raise AssertionError("condition did not become true")


def footprint():
    pid, = sv.pids()
    result = subprocess.check_output(["footprint", "-f", "bytes", "--noCategories", "-p", pid], text=True)
    return int(re.search(r"phys_footprint:\s*(\d+)", result)[1]) / 1048576


def open_page(url):
    tab = sv.sp("open", url=url)["resultID"]
    wait_for(lambda: sv.ev(tab, "location.href") == url and sv.ev(tab, "document.readyState") == "complete")
    return tab


def ran(tab):
    return sv.ev(tab, "document.documentElement.dataset.memoryRuns || ''")


def main():
    global A, B
    t = sv.T()
    server = ThreadingHTTPServer(("127.0.0.1", 0), Page)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    A = f"http://127.0.0.1:{server.server_port}"
    B = A.replace("127.0.0.1", "localhost")
    app = work / "Search.app"
    shutil.copytree(sys.argv[1] if len(sys.argv) > 1 else sv.APP, app, symlinks=True)
    plist = app / "Contents/Info.plist"
    subprocess.run(["/usr/libexec/PlistBuddy", "-c", f"Set :CFBundleIdentifier {BUNDLE}", str(plist)], check=True)
    # A copy of a manually launched test app must use this suite's world.
    subprocess.run(["/usr/libexec/PlistBuddy", "-c", "Delete :LSEnvironment", str(plist)], capture_output=True)
    subprocess.run(["codesign", "-f", "-s", "-", "--deep", str(app)], check=True, capture_output=True)
    sv.APP = str(app)
    folder = work / "extension"
    folder.mkdir()
    matches = [f"https://site{i}.invalid/*" for i in range(256)] + [
        "http://127.0.0.1/long*", "http://localhost/long*",
    ]
    (folder / "manifest.json").write_text(json.dumps({
        "manifest_version": 3, "name": "Content memory", "version": "1",
        "host_permissions": ["https://backend.invalid/*"],
        "content_scripts": [{"matches": matches, "js": ["content.js"], "css": ["content.css"],
                             "run_at": "document_start", "all_frames": True}],
    }))
    (folder / "content.js").write_text("/*" + "x" * 524288 + "*/\n" + """
(() => {
globalThis.memoryRuns = (globalThis.memoryRuns || 0) + 1;
document.documentElement.dataset.memoryStart = 'yes';
const mark = () => {
    document.documentElement.dataset.memoryRuns = String(memoryRuns);
    document.documentElement.dataset.memoryExtension = chrome.runtime.id;
    if (window !== window.top) window.top.postMessage({memoryFrame: memoryRuns, memoryStart: document.documentElement.dataset.pageStart}, '*');
};
if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', mark);
else mark();
})();
""")
    (folder / "content.css").write_text("body { --memory-fixture: yes; }")
    (folder / "page.html").write_text('<!doctype html><title>permissions</title><script src="worker.js"></script>')
    (folder / "worker.js").write_text("""
const events = [];
chrome.permissions.onAdded.addListener(p => events.push(['added', p]));
chrome.permissions.onRemoved.addListener(p => events.push(['removed', p]));
window.readPermissions = () => Promise.all([
    chrome.permissions.getAll(),
    chrome.permissions.contains({origins: ['https://site123.invalid/*']}),
    chrome.permissions.request({origins: ['https://site123.invalid/*']})
]).then(([all, contains, requested]) => ({all, contains, requested, events}));
""")
    try:
        sv.setup()
        subprocess.run(["open", "-n", "-g", "-j", "--env", f"SEARCH_PROBE={sv.W}",
                        "--env", "SEARCH_MEASURE=1", sv.APP], check=True)
        wait_for(lambda: Path(sv.SOCK).exists())
        # Real views before installation make the old eager buffer copies measurable.
        neutral = [open_page(A + "/neutral") for _ in range(2)]
        before = footprint()
        sv.cmd({"do": "ext-folder", "path": str(folder), "yes": True})
        extension = wait_for(lambda: next((x for x in sv.cmd({"do": "extensions"})["extensions"] if x["loaded"]), None))
        eid = extension["id"]
        time.sleep(2)
        after = footprint()
        print(f"Main-process footprint: {before:.1f} -> {after:.1f} MiB", flush=True)
        t.ok("unvisited sites do not allocate hundreds of script copies", after - before < 96, after - before)
        for tab in neutral:
            sv.sp("close", id=tab)
        neutral = []

        def sites():
            return sv.cmd({"do": "ext-sites", "id": eid})["granted"]

        t.ok("explicit host permissions are ready before visiting", sites() == ["https://backend.invalid/*"], sites())
        api = sv.cmd({"do": "ext-page", "id": eid, "path": "page.html"})["id"]
        wait_for(lambda: sv.ev(api, "document.readyState === 'complete' && typeof chrome !== 'undefined'"
                                    " && !!chrome.runtime && typeof chrome.runtime.sendMessage === 'function'"))

        def snapshot():
            sv.ev(api, "window.snapshot = null; readPermissions().then(x => window.snapshot = x); void 0")
            return wait_for(lambda: sv.ev(api, "window.snapshot"))

        initial = snapshot()
        expected = ["https://backend.invalid/*", "https://site123.invalid/*"]
        t.ok("getAll, contains and request retain unvisited content permissions",
             initial["contains"] and initial["requested"]
             and "https://site123.invalid/*" in initial["all"]["origins"], initial)
        page = open_page(A + "/long")
        wait_for(lambda: ran(page) == "1")
        t.ok("document-start content runs once before the page's first script",
             ran(page) == "1" and sv.ev(page, "window.memoryAtStart") == "yes", ran(page))
        t.ok("script stays isolated and stylesheet applies", sv.ev(page,
             "typeof memoryRuns === 'undefined' && getComputedStyle(document.body).getPropertyValue('--memory-fixture').trim() === 'yes'"))
        other = open_page(B + "/long")
        time.sleep(0.5)
        t.ok("another tab's new site does not reinject the first document", ran(page) == "1", ran(page))
        sv.sp("close", id=other)
        sv.ev(page, "window.frameResult = 0; addEventListener('message', e => { if(e.data.memoryFrame) { window.frameResult=e.data.memoryFrame; window.frameStart=e.data.memoryStart; } });"
                    f"const f=document.createElement('iframe');f.src={json.dumps(B + '/long')};document.body.appendChild(f);void 0")
        wait_for(lambda: sv.ev(page, "window.frameResult") == 1)
        t.ok("a matching cross-origin subframe gets its script", sv.ev(page, "window.frameResult") == 1)
        # A live iframe replaces its origin rather than accumulating history.
        for index in range(6):
            target = (A if index % 2 == 0 else B) + "/long?cycle=" + str(index)
            sv.ev(page, f"document.querySelector('iframe').src={json.dumps(target)}; void 0")
            time.sleep(0.25)
        sv.ev(page, "document.querySelector('iframe').remove(); void 0")
        wait_for(lambda: not any("localhost" in x for x in sites()))
        t.ok("removing a cycled iframe releases its last host", not any("localhost" in x for x in sites()), sites())
        # Multiple same-turn requests for the same new host share one grant.
        sv.cmd({"do": "content-sites", "reset": True})
        sv.ev(page, "window.burstResults=[]; addEventListener('message', e => { if(e.data.memoryFrame) burstResults.push(e.data); });"
                    f"for(let n=0;n<8;n++){{const f=document.createElement('iframe');f.src={json.dumps(B + '/long?burst=')}+n;document.body.appendChild(f);}} void 0")
        wait_for(lambda: sv.ev(page, "window.burstResults.length") == 8)
        counts = sv.cmd({"do": "content-sites"})
        t.ok("eight new-site frames share one native permission write", counts["writes"] == 1, counts)
        t.ok("burst frames each inject once at document start", sv.ev(page,
             "burstResults.every(x => x.memoryFrame === 1 && x.memoryStart === 'yes')"), sv.ev(page, "burstResults"))
        sv.ev(page, "document.querySelectorAll('iframe').forEach(f=>f.remove()); void 0")
        wait_for(lambda: not any("localhost" in x for x in sites()))
        sv.cmd({"do": "content-sites", "reset": True})
        unchanged = open_page(A + "/long?unchanged")
        counts = sv.cmd({"do": "content-sites"})
        t.ok("same host in another tab performs no permission write", counts["writes"] == 0, counts)
        sv.sp("close", id=unchanged)
        from urllib.parse import quote
        for start, target in [(A, A + '/long?redirect=same'), (A, B + '/long?redirect=cross')]:
            redirected = sv.sp(
                "open", url=start + '/redirect?to=' + quote(target, safe=''))["resultID"]
            wait_for(lambda: sv.ev(redirected, "location.href") == target and ran(redirected) == "1")
            t.ok("redirected document starts with one injection: " + target,
                 sv.ev(redirected, "window.memoryAtStart") == "yes" and ran(redirected) == "1")
            sv.sp("close", id=redirected)
        sv.ev(page, "window.frameResult=0; window.frameStart=''; (() => {const f=document.createElement('iframe');"
                    f"f.src={json.dumps(A + '/redirect?to=' + quote(B + '/long?frame-redirect', safe=''))};document.body.appendChild(f);}})(); void 0")
        wait_for(lambda: sv.ev(page, "window.frameResult") == 1)
        t.ok("cross-origin iframe redirect preserves document-start timing", sv.ev(page, "window.frameStart") == "yes")
        same = open_page(A + "/long")
        sv.sp("close", id=page)
        t.ok("closing one tab keeps the other tab's site", any("127.0.0.1" in x for x in sites()), sites())
        sv.cmd({"do": "go", "id": same, "url": B + "/outside"})
        wait_for(lambda: sv.ev(same, "location.href") == B + "/outside")
        wait_for(lambda: not any("127.0.0.1" in x for x in sites()))
        t.ok("committing another origin releases the old content site", not any("127.0.0.1" in x for x in sites()))
        sv.ev(same, "history.back(); void 0")
        wait_for(lambda: sv.ev(same, "location.href") == A + "/long" and ran(same) != "")
        t.ok("Back restores content without running it twice", ran(same) == "1", ran(same))
        t.ok("Back test actually restored from BFCache", sv.ev(same, "window.wasRestored") is True)
        sv.sp("close", id=same)
        wait_for(lambda: sites() == expected)
        t.ok("closing the last document releases content-only grants", sites() == expected)
        final = snapshot()
        t.ok("buffer housekeeping is not a permission-change event", final["events"] == initial["events"], final["events"])

        # Independently requested access must outlive its automatic owner.
        retained = open_page(A + "/long?retain")
        sv.ev(api, "window.retained=null; chrome.permissions.request({origins:['http://127.0.0.1/long*']}).then(x=>window.retained=x); void 0")
        wait_for(lambda: sv.ev(api, "window.retained") is True)
        sv.sp("close", id=retained)
        t.ok("an explicit request adopts an already materialized grant", any("127.0.0.1" in x for x in sites()), sites())
        sv.cmd({"do":"ext-sites", "id":eid, "mode":"click"})
        wait_for(lambda: not any("127.0.0.1" in x for x in sites()))
        t.ok("user site restrictions revoke independent grants", not any("127.0.0.1" in x for x in sites()))
        sv.cmd({"do":"ext-sites", "id":eid, "mode":"all"})
        expected = ["https://backend.invalid/*"]

        sv.cmd({"do": "content-sites", "missingKey": True})
        missing = open_page(B + "/long?missing-key")
        wait_for(lambda: ran(missing) == "1")
        t.ok("a missing native key still grants before document start", sv.ev(missing, "window.memoryAtStart") == "yes")
        wait_for(lambda: sv.cmd({"do": "content-sites"})["pending"] == 0)
        sv.sp("close", id=missing)
        wait_for(lambda: sites() == expected)
        t.ok("synthetic keys leave no automatic grants after closure", sv.cmd({"do":"content-sites"})["automatic"] == 0)
        failed = open_page(A + "/long?before-failure")
        closed = ThreadingHTTPServer(("127.0.0.1",0),Page)
        port = closed.server_port
        closed.server_close()
        sv.ev(failed, f"(()=>{{const f=document.createElement('iframe');f.src='http://localhost:{port}/long';document.body.appendChild(f);}})();void 0")
        wait_for(lambda: any("localhost" in x for x in sites()))
        sv.cmd({"do":"go", "id":failed, "url":A+"/long?after-failure"})
        wait_for(lambda: sv.ev(failed,"location.href") == A+"/long?after-failure")
        wait_for(lambda: not any("localhost" in x for x in sites()))
        t.ok("a new document retires unconfirmed missing-key hosts", not any("localhost" in x for x in sites()))
        sv.sp("close", id=failed)
        slow = sv.sp("open", url=B + "/long?slowbody")["resultID"]
        wait_for(lambda: ran(slow) == "1", seconds=45)
        t.ok("missing-key grants survive a body delayed over 30 seconds", sv.ev(slow, "window.memoryAtStart") == "yes")
        sv.sp("close", id=slow)
        wait_for(lambda: sites() == expected)
        sv.cmd({"do": "content-sites", "missingKey": False})

        # The panel is the only live document for its host.
        def panel(js):
            return sv.cmd({"do":"sidepanel", "action":"eval", "js":js}).get("value")
        sv.cmd({"do":"sidepanel", "action":"site", "url": B + "/long?panel"})
        wait_for(lambda: panel("document.documentElement.dataset.memoryRuns") == "1")
        t.ok("website panel injects without a matching tab", panel("window.memoryAtStart") == "yes")
        panel("window.panelFrame=0; addEventListener('message',e=>{if(e.data.memoryFrame)window.panelFrame=e.data.memoryFrame;});"
              f"(()=>{{const f=document.createElement('iframe');f.src={json.dumps(A+'/long?panel-frame')};document.body.appendChild(f);}})();void 0")
        wait_for(lambda: panel("window.panelFrame") == 1)
        panel("document.querySelector('iframe').remove();void 0")
        wait_for(lambda: not any("127.0.0.1" in x for x in sites()))
        t.ok("panel frame removal prunes its host", not any("127.0.0.1" in x for x in sites()))
        panel(f"location.href={json.dumps(A+'/redirect?to='+quote(B+'/long?panel-redirect',safe=''))};void 0")
        wait_for(lambda: panel("location.href") == B + "/long?panel-redirect" and panel("document.documentElement.dataset.memoryRuns") == "1")
        t.ok("panel redirects preserve document-start injection", panel("window.memoryAtStart") == "yes")
        sv.cmd({"do":"sidepanel", "action":"close"})
        wait_for(lambda: sites() == expected)
        t.ok("closing the panel releases its automatic grant", sites() == expected)

        sv.cmd({"do":"meetpip", "action":"fixture"})
        def pip(js):
            return sv.cmd({"do":"meetpip", "action":"eval", "js":js}).get("value")
        wait_for(lambda: pip("document.readyState === 'complete' && document.body?.textContent === 'fixture'") is True)
        pip("window.pipFrame=0; addEventListener('message',e=>{if(e.data.memoryFrame){window.pipFrame=e.data.memoryFrame;window.pipStart=e.data.memoryStart;}});"
            f"(()=>{{const f=document.createElement('iframe');f.src={json.dumps(A+'/long?pip-frame')};document.body.appendChild(f);}})();void 0")
        wait_for(lambda: pip("window.pipFrame") == 1)
        t.ok("Meet PiP child receives document-start content", pip("window.pipStart") == "yes")
        sv.cmd({"do":"meetpip", "action":"close"})
        wait_for(lambda: sites() == expected)
        t.ok("closing Meet PiP drops its host and auxiliary owner", sv.cmd({"do":"content-sites"})["auxiliary"] == 0)

        sv.cmd({"do":"ext-sites", "id":eid, "mode":"click"})
        clicked = open_page(A + "/long?clicked")
        sv.cmd({"do":"ext-sites", "id":eid, "here":True})
        wait_for(lambda: any("127.0.0.1" in x for x in sites()))
        # Force a frame refresh while the click still belongs to this site.
        sv.ev(clicked, "const f=document.createElement('iframe');f.src='/outside';document.body.appendChild(f);void 0")
        time.sleep(.3)
        t.ok("frame refresh does not revoke a click grant", bool(sv.cmd({"do":"ext-sites","id":eid})["clicked"]))
        sv.cmd({"do":"go", "id":clicked, "url":B+"/outside"})
        wait_for(lambda: sv.ev(clicked,"location.href") == B+"/outside")
        wait_for(lambda: not sv.cmd({"do":"ext-sites","id":eid})["clicked"])
        t.ok("activeTab-style grants still expire on leaving the site", not any("127.0.0.1" in x for x in sites()))
        sv.sp("close",id=clicked)
        sv.cmd({"do":"ext-sites","id":eid,"mode":"all"})
        # Runs on changes deliberately replace independent permissions.
        expected = ["https://backend.invalid/*"]

        outside = open_page(A + "/outside")
        t.ok("nonmatching paths receive no script or stylesheet", ran(outside) == "" and sv.ev(outside,
             "getComputedStyle(document.body).getPropertyValue('--memory-fixture').trim()") == "")
        sv.sp("close", id=outside)
        sv.cmd({"do": "ext-enable", "id": eid, "on": False})
        late = open_page(A + "/long")
        t.ok("disabled extension does not inject", ran(late) == "")
        sv.cmd({"do": "ext-enable", "id": eid, "on": True})
        wait_for(lambda: ran(late) == "1")
        t.ok("enabling on an already open page injects once", ran(late) == "1")
        sv.sp("close", id=late)
        sv.cmd({"do":"ext-enable", "id":eid, "on":False})
        sv.cmd({"do":"sidepanel", "action":"site", "url":B+"/long?late-panel"})
        wait_for(lambda: panel("document.readyState") == "complete")
        t.ok("disabled extension stays out of the website panel", panel("document.documentElement.dataset.memoryRuns || ''") == "")
        sv.cmd({"do":"ext-enable", "id":eid, "on":True})
        wait_for(lambda: panel("document.documentElement.dataset.memoryRuns") == "1")
        t.ok("enabling on an existing panel injects once", panel("document.documentElement.dataset.memoryRuns") == "1")
        sv.cmd({"do":"ext-enable", "id":eid, "on":False})
        time.sleep(.3)
        off = sv.cmd({"do":"content-sites"})
        t.ok("disable retires the live panel ledger and any in-flight reads",
             off["owners"] == 0 and off["frames"] == 0 and off["automatic"] == 0, off)
        sv.cmd({"do":"sidepanel", "action":"close"})
        sv.cmd({"do":"ext-enable", "id":eid, "on":True})
        wait_for(lambda: any(x["id"] == eid and x["loaded"] for x in sv.cmd({"do":"extensions"})["extensions"]))
        wait_for(lambda: sites() == expected)
        private = sv.cmd({"do": "open", "url": A + "/long", "private": True})["id"]
        wait_for(lambda: sv.ev(private, "document.readyState") == "complete")
        t.ok("an unconsented private page grants no content site", ran(private) == ""
             and sites() == expected, sites())
        sv.cmd({"do": "ext-private", "id": eid, "on": True})
        t.ok("a private view created without extensions stays outside the host ledger",
             ran(private) == "" and sites() == expected, sites())
        sv.sp("close", id=private)
        private = sv.cmd({"do": "open", "url": A + "/long", "private": True})["id"]
        wait_for(lambda: ran(private) == "1")
        t.ok("a consented private document injects once", ran(private) == "1")
        sv.cmd({"do": "ext-private", "id": eid, "on": False})
        wait_for(lambda: sites() == expected)
        t.ok("revoking private access drops its content-only grant", sites() == expected)
        sv.sp("close", id=private)
        for tab in neutral:
            sv.sp("close", id=tab)
    finally:
        t.done()
        sv.finish()
        server.shutdown()
        shutil.rmtree(work, ignore_errors=True)
        for kind in ("WebKit", "Caches", "HTTPStorages"):
            shutil.rmtree(Path.home() / "Library" / kind / BUNDLE, ignore_errors=True)
    return int(bool(t.failed))


if __name__ == "__main__":
    raise SystemExit(main())
