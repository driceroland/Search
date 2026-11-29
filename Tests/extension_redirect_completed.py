#!/usr/bin/env python3
"""A sign-in in an extension's popup window hands back, as OneNote Web
Clipper's does (idea 1485). In a hidden probe.

Build first (`./build.sh`), then, one probe at a time,
`lockf -t 900 /private/tmp/claude-501/search-probe.lock python3 Tests/extension_redirect_completed.py`.
It runs a copy of build/Search.app under a bundle id of its own, hidden, in
a world of its own with split_view.py's harness; the copy, its WebKit
folders and the world are removed afterwards.

OneNote Web Clipper opens its sign-in with windows.create (a popup) and, in
that call's callback, adds a webRequest.onCompleted listener for that
window and onenote.com/webclipper/auth*. When it is heard, it closes the
tab; when the window's tab is gone (tabs.onRemoved), it asks
onenote.com/webclipper/userinfo for the account from its worker, with the
cookies the sign-in set. The sign-in comes back there through redirects,
and WebKit tells onCompleted of a redirected page by the address it started
from: the listener never heard, the window stayed on OneNote, the clipper
waited, and every clip asked to sign in again. A listener held to a window
or tab is now also told of the pages its tabs finish loading, where they
ended.

The stand-in site is http://onenote.test, a name only this script's proxy
knows (as in extension_worker_cookies.py). What is checked:

- the late listener hears the window's return, with that window and tab;
- the clipper closes the tab, and hears the window go;
- the worker's fetch for the account then carries the sign-in's cookie;
- a late listener for another window, or another address, hears nothing;
- a page reached without a redirect, which WebKit tells of too, is heard
  once.
"""
import json
import shutil
import socket
import subprocess
import sys
import tempfile
import threading
import time
from http.server import ThreadingHTTPServer, BaseHTTPRequestHandler
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("ext-redirect-completed")
BUNDLE = "com.officecommun.search.extredirectcompleted"
work = Path(tempfile.mkdtemp(prefix="search-extredirectcompleted-"))
NAMES = ("onenote.test",)  # known to the proxy alone
SITE_PORT = [0]
seen = []
seen_lock = threading.Lock()


class Site(BaseHTTPRequestHandler):
    """Sign-in, its return, and the account for whoever has the cookie."""
    protocol_version = "HTTP/1.1"

    def send(self, code, kind, body, headers=()):
        body = body.encode()
        self.send_response(code)
        self.send_header("Content-Type", kind)
        self.send_header("Content-Length", str(len(body)))
        for k, v in headers: self.send_header(k, v)
        self.end_headers()
        self.wfile.write(body)

    def handle_any(self):
        n = int(self.headers.get("Content-Length") or 0)
        if n: self.rfile.read(n)
        cookie = self.headers.get("Cookie") or ""
        path = self.path.split("?")[0]
        with seen_lock:
            seen.append({"method": self.command, "path": self.path, "cookie": cookie})
        if path == "/webclipper/signin":
            self.send(302, "text/plain", "", [("Location", "/webclipper/auth?ok=1")])
        elif path == "/webclipper/auth":
            self.send(200, "text/html", "<!doctype html><title>Notebooks</title><p>notebooks",
                      [("Set-Cookie", "session=1; Path=/; Max-Age=3600; SameSite=Lax")])
        elif path == "/webclipper/userinfo":
            body = {"accessToken": "t", "accessTokenExpiration": 3600, "authType": "Msa"} if "session=1" in cookie else {}
            self.send(200, "application/json", json.dumps(body))
        else:
            self.send(200, "text/html", f"<!doctype html><title>{path}</title>")

    do_GET = do_POST = handle_any

    def log_message(self, *a):
        pass


class Proxy(BaseHTTPRequestHandler):
    """A tunnel to wherever it is asked, NAMES being the site, on port 80."""
    protocol_version = "HTTP/1.1"

    def do_CONNECT(self):
        host, _, port = self.path.rpartition(":")
        try:
            up = socket.create_connection(("127.0.0.1", SITE_PORT[0]) if host in NAMES else (host, int(port or 80)), timeout=5)
        except OSError:
            self.send_error(502)
            return
        self.send_response(200, "Connection established")
        self.end_headers()
        self.wfile.flush()
        down = self.connection
        upward = threading.Thread(target=self.pipe, args=(down, up), daemon=True)
        upward.start()
        self.pipe(up, down)
        upward.join(timeout=2)
        for s in (up, down):
            try: s.close()
            except OSError: pass
        self.close_connection = True

    @staticmethod
    def pipe(a, b):
        try:
            while data := a.recv(65536): b.sendall(data)
        except OSError:
            pass
        finally:
            try: b.shutdown(socket.SHUT_WR)
            except OSError: pass

    def log_message(self, *a):
        pass


def serve(handler):
    server = ThreadingHTTPServer(("127.0.0.1", 0), handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    return server


# As OneNote Web Clipper's worker signs in (launchWebExtensionPopupAndWaitForClose),
# with two more late listeners that should hear nothing.
SW = r"""
async function signIn(base) {
  const out = { completed: [], others: [], removed: [] };
  const done = new Promise((resolve) => {
    chrome.windows.create({ url: base + "/webclipper/signin?x=1", type: "popup", width: 600, height: 500, focused: true }, (w) => {
      if (!w) return resolve("no window");
      out.window = w.id;
      let ok = false;
      const s = (d) => {
        ok = true;
        out.completed.push({ url: d.url, tabId: d.tabId, windowId: d.windowId, type: d.type, headers: Array.isArray(d.responseHeaders) });
        chrome.webRequest.onCompleted.removeListener(s);
        chrome.tabs.remove(d.tabId);
      };
      chrome.webRequest.onCompleted.addListener(s, { windowId: w.id, urls: [base + "/webclipper/auth*"] }, ["responseHeaders"]);
      const elsewhere = (d) => out.others.push("window " + d.url);
      const other = (d) => out.others.push("address " + d.url);
      chrome.webRequest.onCompleted.addListener(elsewhere, { windowId: w.id + 1000, urls: ["<all_urls>"] });
      chrome.webRequest.onCompleted.addListener(other, { windowId: w.id, urls: [base + "/elsewhere*"] });
      const a = (tabId, info) => {
        out.removed.push({ tabId, windowId: info.windowId });
        if (info.windowId === w.id) {
          chrome.tabs.onRemoved.removeListener(a);
          chrome.webRequest.onCompleted.removeListener(elsewhere);
          chrome.webRequest.onCompleted.removeListener(other);
          resolve(ok ? "signed in" : "closed");
        }
      };
      chrome.tabs.onRemoved.addListener(a);
      chrome.tabs.onUpdated.addListener(function seen() {});
    });
  });
  out.result = await Promise.race([done, new Promise((r) => setTimeout(() => r("timeout"), 12000))]);
  if (out.result === "timeout" && out.window) await chrome.windows.remove(out.window).catch(() => {});
  const r = await fetch(base + "/webclipper/userinfo?clipperId=x", { method: "POST",
    headers: { "Content-type": "application/x-www-form-urlencoded" }, body: "" });
  out.account = await r.json();
  return out;
}

async function direct(base) {
  const out = { completed: [] };
  const w = await chrome.windows.create({ url: "about:blank", type: "popup", width: 600, height: 500 });
  const s = (d) => out.completed.push(d.url);
  chrome.webRequest.onCompleted.addListener(s, { windowId: w.id, urls: [base + "/webclipper/auth*"] });
  await chrome.tabs.update(w.tabs[0].id, { url: base + "/webclipper/auth?direct=1" });
  await new Promise((r) => setTimeout(r, 4000));
  chrome.webRequest.onCompleted.removeListener(s);
  await chrome.windows.remove(w.id).catch(() => {});
  return out;
}

chrome.runtime.onMessage.addListener((m, sender, reply) => {
  (m.direct ? direct(m.base) : signIn(m.base)).then(reply, (e) => reply({ error: String(e) }));
  return true;
});
"""

FILES = {
    "manifest.json": json.dumps({
        "manifest_version": 3, "name": "Redirect Completed", "version": "1.0",
        "background": {"service_worker": "sw.js", "type": "module"},
        "permissions": ["tabs", "webRequest"],
        "host_permissions": ["<all_urls>"],
    }),
    "sw.js": SW,
    "page.html": "<!doctype html><p>page",
}


def probe_copy():
    app = work / "Search.app"
    shutil.copytree(Path(sv.ROOT, "build", "Search.app"), app, symlinks=True)
    subprocess.run(["/usr/libexec/PlistBuddy", "-c", f"Set :CFBundleIdentifier {BUNDLE}", str(app / "Contents/Info.plist")], check=True)
    (app / "Contents/embedded.provisionprofile").unlink(missing_ok=True)
    subprocess.run(["codesign", "-f", "-s", "-", "--entitlements", str(Path(sv.ROOT, "Search.entitlements")), "--deep", str(app)],
                   check=True, capture_output=True)
    return str(app)


def forget():
    """What the copy keeps outside its world, the site's cookies among it."""
    library = Path.home() / "Library"
    for kind in ("WebKit", "Caches", "HTTPStorages"):
        shutil.rmtree(library / kind / BUNDLE, ignore_errors=True)
    (library / "HTTPStorages" / f"{BUNDLE}.binarycookies").unlink(missing_ok=True)


def run(tid, js, within=30):
    """`js`, a promise, in the tab; its JSON, or "timeout"."""
    key = f"__r{int(time.time() * 1000)}"
    sv.ev(tid, f"window.{key}=null;Promise.resolve().then(()=>{js}).then(v=>window.{key}=JSON.stringify(v===undefined?null:v),"
               f"e=>window.{key}=JSON.stringify({{error:String(e)}}));1")
    end = time.time() + within
    while time.time() < end:
        value = sv.ev(tid, f"window.{key}")
        if value:
            return json.loads(value)
        time.sleep(0.25)
    return "timeout"


def main():
    t = sv.T()
    site, proxy = serve(Site), serve(Proxy)
    SITE_PORT[0] = site.server_port
    base = "http://onenote.test"
    folder = work / "ext"
    folder.mkdir()
    for name, body in FILES.items(): (folder / name).write_text(body)
    sv.APP = probe_copy()
    try:
        sv.setup()
        forget()
        value = {"mode": "http", "host": "127.0.0.1", "port": str(proxy.server_port), "username": ""}
        subprocess.run(["defaults", "write", sv.SUITE, "network.proxy", "-data", json.dumps(value).encode().hex()], check=True)
        sv.launch()
        sv.cmd({"do": "ext-folder", "path": str(folder), "yes": True})
        ext = None
        for _ in range(60):
            ext = next((x for x in sv.cmd({"do": "extensions"})["extensions"] if x["name"] == "Redirect Completed" and x["loaded"]), None)
            if ext: break
            time.sleep(0.25)
        t.ok("the extension loads", ext is not None)
        if not ext: return t
        tid = sv.cmd({"do": "ext-page", "id": ext["id"], "path": "page.html"})["id"]
        time.sleep(1.5)

        r = run(tid, f"chrome.runtime.sendMessage({json.dumps({'base': base})})")
        r = r if isinstance(r, dict) else {}
        heard = r.get("completed") or []
        t.ok("the late listener hears the window's return, with that window and tab",
             len(heard) == 1 and heard[0]["url"] == f"{base}/webclipper/auth?ok=1" and heard[0]["windowId"] == r.get("window")
             and heard[0]["type"] == "main_frame" and heard[0]["headers"], r)
        t.ok("the clipper closes the tab, and hears the window go", r.get("result") == "signed in", r)
        with seen_lock:
            asked = [s for s in seen if s["path"].startswith("/webclipper/userinfo")]
        t.ok("the worker's fetch for the account carries the sign-in's cookie",
             (r.get("account") or {}).get("accessToken") == "t" and asked and "session=1" in asked[-1]["cookie"], (r, asked))
        t.ok("a late listener for another window, or another address, hears nothing", r.get("others") == [], r)

        r = run(tid, f"chrome.runtime.sendMessage({json.dumps({'base': base, 'direct': True})})")
        t.ok("a page reached without a redirect is heard once",
             isinstance(r, dict) and r.get("completed") == [f"{base}/webclipper/auth?direct=1"], r)
    finally:
        sv.finish()
        site.shutdown()
        proxy.shutdown()
        forget()
        subprocess.run(["defaults", "delete", sv.SUITE, "network.proxy"], capture_output=True)
        subprocess.run(["/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister",
                        "-u", str(work / "Search.app")], capture_output=True)
        shutil.rmtree(work, ignore_errors=True)
    return t


if __name__ == "__main__":
    t = main()
    t.done()
    sys.exit(1 if t.failed else 0)
