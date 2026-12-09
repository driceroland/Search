#!/usr/bin/env python3
"""What an extension keeps to stay signed in survives its worker restarting
and Search relaunching (idea 1690), in a hidden probe, network-free (a
local server on 127.0.0.1 only).

Build first (`./build.sh debug`), then, holding the probe lock,
`python3 Tests/extension_state_survives.py`.

Extensions reported signed out several times a day (NordPass asking for the
email again, ChatGPT's side panel saying "Log in"). A local extension keeps
what such extensions keep, from its worker and from its page:

- chrome.storage.local, chrome.storage.session;
- an IndexedDB record, plain, and one holding a CryptoKey (the worker's is
  refused by Search's shim, idea 439: this background uses the worker's
  activate event and can't run as a document; the page's key is stored);
- a cookie a fetch with credentials got from a site it has access to.

Each is read back after WebKit unloads the idle worker and starts it again,
after Search restarts the extension itself (Extensions.revive: WebKit
emptied chrome.storage.session there, Chrome never does, idea 1322), and
after a quit and relaunch. Printed as a table; the checks are what Chrome keeps
(session storage goes at a relaunch, as in Chrome).
"""
import json
import sys
import tempfile
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("extension-state-survives")
NAME = "StateKeep"
IDLE = 45  # WebKit unloads a worker idle for 30 s with no open port.


class Site(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path.startswith("/set"):
            body = b"set"
            self.send_response(200)
            self.send_header("Set-Cookie", "kept=yes; Max-Age=1209600; Path=/; SameSite=Lax")
        else:
            body = json.dumps({"cookie": self.headers.get("Cookie") or ""}).encode()
            self.send_response(200)
        self.send_header("Content-Type", "text/plain")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *a):
        pass


site = ThreadingHTTPServer(("127.0.0.1", 0), Site)
threading.Thread(target=site.serve_forever, daemon=True).start()
SITE = f"http://127.0.0.1:{site.server_port}"

COMMON = """
const openDB = () => new Promise((ok, no) => { const r = indexedDB.open("keep", 1);
  r.onupgradeneeded = () => r.result.createObjectStore("k"); r.onsuccess = () => ok(r.result); r.onerror = () => no(r.error); });
const idbPut = async (key, value) => { const db = await openDB(); const t = db.transaction("k", "readwrite"); t.objectStore("k").put(value, key);
  await new Promise((ok, no) => { t.oncomplete = ok; t.onerror = () => no(t.error); t.onabort = () => no(t.error); }); return "stored"; };
const idbGet = async (key) => { const db = await openDB(); const t = db.transaction("k", "readonly"); const r = t.objectStore("k").get(key);
  return await new Promise((ok, no) => { r.onsuccess = () => ok(r.result); r.onerror = () => no(r.error); }); };
const describe = (v) => v === undefined ? null : (v && v.key instanceof CryptoKey) ? "CryptoKey " + v.key.algorithm.name : JSON.stringify(v);
const write = async (where) => {
  const out = {};
  await chrome.storage.local.set({ ["local_" + where]: where });
  await chrome.storage.session.set({ ["session_" + where]: where });
  out.idb = await idbPut("plain_" + where, { where });
  try { const key = await crypto.subtle.generateKey({ name: "AES-GCM", length: 256 }, false, ["encrypt", "decrypt"]);
    out.key = await idbPut("key_" + where, { key }); } catch (e) { out.key = e.name; }
  out.cookie = await (await fetch(%(site)r + "/set?" + where, { credentials: "include" })).text();
  return out;
};
const read = async (where) => {
  const local = (await chrome.storage.local.get("local_" + where))["local_" + where] || null;
  const session = (await chrome.storage.session.get("session_" + where))["session_" + where] || null;
  let plain = null, key = null;
  try { plain = describe(await idbGet("plain_" + where)); } catch (e) { plain = e.name; }
  try { key = describe(await idbGet("key_" + where)); } catch (e) { key = e.name; }
  const cookie = (await (await fetch(%(site)r + "/echo", { credentials: "include" })).json()).cookie;
  return { local, session, plain, key, cookie };
};
""" % {"site": SITE}

FILES = {
    "manifest.json": json.dumps({"manifest_version": 3, "name": NAME, "version": "1.0",
                                 "background": {"service_worker": "sw.js"},
                                 "permissions": ["storage"], "host_permissions": [SITE + "/*"]}),
    "sw.js": COMMON + """
// Use a worker lifecycle event, so Search keeps this background a worker.
self.addEventListener("activate", (event) => event.waitUntil(self.clients.claim()));
const born = Date.now();
chrome.runtime.onMessage.addListener((m, s, reply) => {
  if (m === "born") { reply(born); return; }
  if (m === "write") { write("worker").then(reply, (e) => reply("ERR " + e)); return true; }
  if (m === "read") { read("worker").then(reply, (e) => reply("ERR " + e)); return true; }
});
""",
    "page.html": "<!doctype html><title>page</title><script src='page.js'></script>",
    "page.js": COMMON,
}


def extension():
    return next((e for e in sv.cmd({"do": "extensions"})["extensions"] if e["name"] == NAME), None)


def page(id):
    for _ in range(40):
        e = extension()
        if e and e["loaded"]:
            break
        time.sleep(0.5)
    p = sv.cmd({"do": "ext-page", "id": id, "path": "page.html"})["id"]
    sv.cmd({"do": "wait", "id": p, "seconds": 10})
    time.sleep(0.5)
    return p


def run(p, body):
    sv.ev(p, "window.__o = 'pending'; (async () => { try { window.__o = JSON.stringify(await (async () => { %s })()); }"
             " catch (e) { window.__o = 'ERR ' + e; } })(); true" % body)
    for _ in range(80):
        v = sv.ev(p, "window.__o")
        if v != "pending":
            return json.loads(v) if v and not v.startswith("ERR") else v
        time.sleep(0.25)


def snapshot(id):
    p = page(id)
    got = {"born": run(p, "return await chrome.runtime.sendMessage('born');"),
           "worker": run(p, "return await chrome.runtime.sendMessage('read');"),
           "page": run(p, "return await read('page');")}
    sv.cmd({"do": "close", "id": p})
    return got


def show(label, s):
    print(f"  {label}: worker born {s['born']}")
    for side in ("worker", "page"):
        print(f"    {side:6} {json.dumps(s[side])}")


def main():
    t = sv.T()
    work = Path(tempfile.mkdtemp(prefix="search-state-survives-"))
    for name, text in FILES.items():
        (work / name).write_text(text)
    try:
        sv.setup()
        sv.launch()
        sv.cmd({"do": "ext-answer", "answer": "yes"})
        sv.cmd({"do": "ext-folder", "path": str(work), "yes": True})
        for _ in range(40):
            if extension():
                break
            time.sleep(0.5)
        e = extension()
        t.ok("the extension installed", e is not None, e)
        if not e:
            return t
        id = e["id"]
        p = page(id)
        wrote = {"worker": run(p, "return await chrome.runtime.sendMessage('write');"),
                 "page": run(p, "return await write('page');")}
        sv.cmd({"do": "close", "id": p})
        print("  written:", json.dumps(wrote))
        t.ok("a background that needs worker APIs still refuses keys without hanging",
             isinstance(wrote["worker"], dict) and wrote["worker"].get("key") == "DataCloneError", wrote["worker"])
        first = snapshot(id)
        show("at once", first)
        want = {"local": "%s", "session": "%s", "plain": '{"where":"%s"}', "cookie": "kept=yes"}

        def check(label, s, session=True):
            for side in ("worker", "page"):
                got = s[side] if isinstance(s[side], dict) else {}
                for k, v in want.items():
                    if k == "session" and not session:
                        t.ok(f"{label}: {side} session storage emptied, as in Chrome", got.get(k) is None, got.get(k))
                        continue
                    t.ok(f"{label}: {side} {k}", got.get(k) == (v % side if "%s" in v else v), got.get(k))
            t.ok(f"{label}: the page's CryptoKey record", s["page"].get("key") == "CryptoKey AES-GCM" if isinstance(s["page"], dict) else False, s["page"])

        check("at once", first)

        time.sleep(IDLE)
        idle = snapshot(id)
        show(f"after {IDLE} s idle", idle)
        t.ok("the idle worker was unloaded and started again", idle["born"] != first["born"], (first["born"], idle["born"]))
        check("after an idle unload", idle)

        p = page(id)
        said = run(p, "return await chrome.runtime.sendNativeMessage('search', {api: 'background.revive', args: []});")
        sv.cmd({"do": "close", "id": p})
        t.ok("Search restarted the extension", said == {"value": True}, said)
        time.sleep(3)
        revived = snapshot(id)
        show("after Search restarted it", revived)
        # chrome.storage.session too, as in Chrome (idea 1322).
        check("after Search restarted it", revived)

        sv.quit()
        time.sleep(1)
        sv.launch()
        time.sleep(4)
        relaunched = snapshot(id)
        show("after a relaunch", relaunched)
        check("after a relaunch", relaunched, session=False)
    finally:
        sv.finish()
        site.shutdown()
    return t


if __name__ == "__main__":
    t = main()
    t.done()
    sys.exit(1 if t.failed else 0)
