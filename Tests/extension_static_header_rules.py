#!/usr/bin/env python3
"""An extension's own fetches the browser sends take the header rules its
manifest declares (rule_resources), as they take the ones it adds at run
time (#2022), in a hidden probe, network-free (a local server on 127.0.0.1).

Build first (`./build.sh`), then `python3 Tests/extension_static_header_rules.py`.

iCloud Hide My Email declares, in its manifest's rules.json, a rule that
sets Origin to www.icloud.com on its requests to iCloud. Chrome applies an
extension's rules to its own requests too. Search sends an extension's
credentialed fetch itself (ExtensionFetch) and applied only the rules the
extension added with updateDynamicRules or updateSessionRules, so the
extension's call to iCloud's validate went out with the extension's
Origin: iCloud answered 421 and expired every session cookie with it, and
the icloud.com tab, signed in a second before, was signed out.

The local site does the same: /validate answers 200 to a request carrying
the header the extension's rule sets, and otherwise 421 with the session
cookie expired. Checked:

- a cookie the site set in a tab survives the extension's validate;
- a manifest rule sets a header on the extension's fetch;
- an allow rule above it in the same ruleset cancels it, as in Chrome;
- a ruleset the manifest leaves off applies once updateEnabledRulesets
  turns it on, and not before;
- a dynamic rule still applies beside them.

Origin itself can't be the header here: nothing sent to an app on this
Mac may have its Origin changed (see ExtensionFetch.headerChanges), so
the rule sets Referer, as Hide My Email's rule does beside Origin. The
other headers are ones WebKit knows, so a dynamic rule setting one is
kept (WebKit refuses a rule for a header it has no name for).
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

sv.use("extension-static-header-rules")
NAME = "StaticHeaders"


class Site(BaseHTTPRequestHandler):
    def answer(self, status, body, cookie=None):
        data = body.encode()
        self.send_response(status)
        if cookie:
            self.send_header("Set-Cookie", cookie)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        if self.path.startswith("/login"):
            self.answer(200, "{}", "session=yes; Max-Age=1209600; Path=/; SameSite=Lax")
        elif self.path.startswith("/echo"):
            self.answer(200, json.dumps({k: self.headers.get(k) for k in ("accept-language", "cache-control", "pragma")}))
        else:
            self.answer(404, "{}")

    def do_POST(self):
        if self.path.startswith("/validate"):
            if self.headers.get("Referer") == "https://app.test/":
                self.answer(200, "{}")
            else:
                self.answer(421, "{}", "session=; Expires=Thu, 01 Jan 1970 00:00:00 GMT; Path=/")
        else:
            self.answer(404, "{}")

    def log_message(self, *a):
        pass


site = ThreadingHTTPServer(("127.0.0.1", 0), Site)
threading.Thread(target=site.serve_forever, daemon=True).start()
SITE = f"http://127.0.0.1:{site.server_port}"


def rule(id, filter, headers, priority=1, **condition):
    return {"id": id, "priority": priority,
            "action": {"type": "modifyHeaders",
                       "requestHeaders": [{"header": h, "operation": "set", "value": v} for h, v in headers.items()]},
            "condition": {"urlFilter": filter, "resourceTypes": ["xmlhttprequest"], **condition}}


MAIN = [
    # As Hide My Email's: its own requests to the site, not the site's.
    rule(1, "/validate", {"Referer": "https://app.test/"}, excludedInitiatorDomains=["example.com"]),
    rule(2, "/echo", {"Accept-Language": "static"}),
    {"id": 3, "priority": 2, "action": {"type": "allow"},
     "condition": {"urlFilter": "/echo?allowed", "resourceTypes": ["xmlhttprequest"]}},
]
OFF = [rule(1, "/echo", {"Cache-Control": "off"})]

FILES = {
    "manifest.json": json.dumps({
        "manifest_version": 3, "name": NAME, "version": "1.0",
        "background": {"service_worker": "sw.js"},
        "permissions": ["declarativeNetRequest"], "host_permissions": [SITE + "/*"],
        "declarative_net_request": {"rule_resources": [
            {"id": "main", "enabled": True, "path": "main.json"},
            {"id": "off", "enabled": False, "path": "off.json"},
        ]},
    }),
    "main.json": json.dumps(MAIN),
    "off.json": json.dumps(OFF),
    "sw.js": """
const site = %(site)r;
chrome.runtime.onMessage.addListener((m, s, reply) => {
  (async () => {
    if (m.echo) return await (await fetch(site + m.echo, { credentials: "include" })).json();
    if (m.validate) return (await fetch(site + "/validate", { method: "POST", credentials: "include" })).status;
    if (m.enable) { await chrome.declarativeNetRequest.updateEnabledRulesets({ enableRulesetIds: ["off"] }); return "on"; }
    if (m.dynamic) {
      await chrome.declarativeNetRequest.updateDynamicRules({ removeRuleIds: [50], addRules: [%(dynamic)s] });
      return "added";
    }
  })().then(reply, (e) => reply("ERR " + e));
  return true;
});
""" % {"site": SITE, "dynamic": json.dumps(rule(50, "/echo", {"Pragma": "dynamic"}))},
    "page.html": "<!doctype html><title>page</title>",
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


def ask(p, message):
    """The worker's answer to a message from the extension's page."""
    sv.ev(p, "window.__o = 'pending'; chrome.runtime.sendMessage(%s).then((r) => window.__o = JSON.stringify(r),"
             " (e) => window.__o = 'ERR ' + e); true" % json.dumps(message))
    for _ in range(80):
        v = sv.ev(p, "window.__o")
        if v != "pending":
            return json.loads(v) if v and not v.startswith("ERR") else v
        time.sleep(0.25)


def session_cookie():
    return any(c["name"] == "session" for c in sv.cmd({"do": "cookies"})["cookies"])


def main():
    t = sv.T()
    work = Path(tempfile.mkdtemp(prefix="search-static-headers-"))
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
        p = page(e["id"])

        sv.sp("open", url=SITE + "/login")
        time.sleep(1.5)
        t.ok("the site's tab is signed in", session_cookie())
        status = ask(p, {"validate": True})
        t.ok("its validate carries the manifest rule's header: 200", status == 200, status)
        t.ok("the tab's session cookie survives the extension's validate", session_cookie())

        got = ask(p, {"echo": "/echo"})
        t.ok("a manifest rule sets a header on the extension's fetch",
             isinstance(got, dict) and got.get("accept-language") == "static", got)
        t.ok("a ruleset left off isn't applied", isinstance(got, dict) and got.get("cache-control") != "off", got)
        got = ask(p, {"echo": "/echo?allowed"})
        t.ok("an allow rule above it cancels it", isinstance(got, dict) and got.get("accept-language") != "static", got)

        t.ok("updateEnabledRulesets turns the other ruleset on", ask(p, {"enable": True}) == "on")
        got = ask(p, {"echo": "/echo"})
        t.ok("then its rule applies, beside the first",
             isinstance(got, dict) and got.get("cache-control") == "off" and got.get("accept-language") == "static", got)

        t.ok("a dynamic rule is added", ask(p, {"dynamic": True}) == "added")
        got = ask(p, {"echo": "/echo"})
        t.ok("the dynamic rule still applies beside the manifest's",
             isinstance(got, dict) and got.get("pragma") == "dynamic" and got.get("accept-language") == "static", got)
        if t.failed:
            for entry in sv.cmd({"do": "ext-fetches"})["trace"][-12:]:
                print("    trace:", json.dumps(entry))
    finally:
        sv.finish()
        site.shutdown()
    return t


if __name__ == "__main__":
    t = main()
    t.done()
    sys.exit(1 if t.failed else 0)
