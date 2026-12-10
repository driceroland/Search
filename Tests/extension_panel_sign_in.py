#!/usr/bin/env python3
"""Exercise extension sign-in and session restore with a local OAuth provider.

Build first (`./build.sh debug`), then `python3 Tests/extension_panel_sign_in.py`.
Use `--delay 36` to exercise a flow that outlives the ordinary background idle
timer. A separate, disposable app bundle uses WebKit's default storage.
"""
import argparse
import base64
import hashlib
import json
import secrets
import shutil
import subprocess
import sys
import tempfile
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qs, urlencode, urlsplit

import split_view as sv

NAME = "Extension Sign-in Fixture"
ACCESS = "fixture-access-token"
REFRESH = "fixture-refresh-token"


class Provider(BaseHTTPRequestHandler):
    def send(self, status, body="", **headers):
        self.send_response(status)
        for name, value in headers.items():
            self.send_header(name.replace("_", "-"), value)
        data = body.encode()
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def token_reply(self, status, body=""):
        self.send(status, body, Content_Type="application/json", Access_Control_Allow_Origin="*",
                  Access_Control_Allow_Headers="Content-Type", Access_Control_Allow_Methods="POST")

    def do_OPTIONS(self):
        if self.path == "/token":
            self.token_reply(204)
        else:
            # Like a host written for an extension with host permissions,
            # the account API does not grant any web page cross-origin access.
            self.send(204)

    def do_GET(self):
        url = urlsplit(self.path)
        if url.path == "/authorize":
            query = parse_qs(url.query)
            callback = f"https://{self.server.extension}.chromiumapp.org/"
            if query.get("redirect_uri") != [callback] or query.get("code_challenge_method") != ["S256"]:
                self.send(400)
                return
            self.server.challenge = query["code_challenge"][0]
            self.server.authorizations += 1
            time.sleep(self.server.delay)
            self.send(302, Location=callback + "?" + urlencode({"code": "fixture-code", "state": query["state"][0]}))
        elif url.path == "/cookie":
            self.send(200, "Cookie set", Set_Cookie="site-session=fixture; Path=/; SameSite=Lax")
        elif url.path == "/cookie-check":
            self.send(200, "Cookie check")
        elif url.path == "/panel":
            mode = "restore" if "restore" in url.query else "sign-in"
            source = f"chrome-extension://{self.server.extension}/panel.html?{mode}"
            self.send(200, f"""<!doctype html><meta charset="utf-8"><title>Extension panel fixture</title>
<style>body {{ margin: 0; }} iframe {{ border: 0; width: 440px; height: 340px; }}</style>
<script>
window.states = [];
window.addEventListener("message", (event) => {{
  if (event.source === document.querySelector("iframe")?.contentWindow && event.data?.fixtureState)
    window.states.push(event.data.fixtureState);
}});
</script>
<iframe title="Extension panel" src="{source}"></iframe>""", Content_Type="text/html")
        else:
            self.send(404)

    def do_POST(self):
        if self.path == "/redirect":
            self.server.redirect_requests += 1
            self.send(307, Location=f"http://localhost:{self.server.server_port}/account")
            return
        if self.path == "/credentialed":
            self.server.credentialed_requests += 1
            self.send(403)
            return
        if self.path == "/account":
            # localhost is the website hosting the panel. Only 127.0.0.1
            # is granted to the extension, even though both reach this server.
            if self.headers.get("Host", "").startswith("localhost:"):
                self.server.ungranted_requests += 1
            elif self.headers.get("Authorization") == f"Bearer {ACCESS}" and not self.headers.get("Cookie"):
                self.server.account_reads += 1
                self.send(200, json.dumps({"name": "Fixture Account"}), Content_Type="application/json",
                          Set_Cookie="panel-session=unexpected; Path=/; SameSite=Lax")
                return
            self.send(403)
            return
        if self.path != "/token":
            self.send(404)
            return
        body = json.loads(self.rfile.read(int(self.headers.get("Content-Length", "0"))))
        if body.get("grant_type") == "authorization_code":
            check = hashlib.sha256(body.get("code_verifier", "").encode()).digest()
            challenge = base64.urlsafe_b64encode(check).rstrip(b"=").decode()
            if body.get("code") != "fixture-code" or challenge != self.server.challenge:
                self.token_reply(400)
                return
            self.server.exchanges += 1
        elif body.get("grant_type") == "refresh_token" and body.get("refresh_token") == REFRESH:
            self.server.refreshes += 1
        else:
            self.token_reply(400)
            return
        self.token_reply(200, json.dumps({"access_token": ACCESS, "refresh_token": REFRESH}))

    def log_message(self, *_):
        pass


VAULT = """
const encoder = new TextEncoder();
const bytes = (value) => Uint8Array.from(atob(value), (c) => c.charCodeAt(0));
const base64 = (value) => btoa(String.fromCharCode(...new Uint8Array(value)));
const base64url = (value) => base64(value).replaceAll("+", "-").replaceAll("/", "_").replace(/=+$/, "");
const request = (r) => new Promise((ok, no) => {
  r.onsuccess = () => ok(r.result);
  r.onerror = () => no(r.error);
});
async function keyDatabase() {
  const open = indexedDB.open("session-vault", 1);
  open.onupgradeneeded = () => open.result.createObjectStore("keys");
  return request(open);
}
async function save(refresh) {
  const key = await crypto.subtle.generateKey({ name: "AES-GCM", length: 256 }, false, ["encrypt", "decrypt"]);
  const iv = crypto.getRandomValues(new Uint8Array(12));
  const data = await crypto.subtle.encrypt({ name: "AES-GCM", iv }, key, encoder.encode(refresh));
  const db = await keyDatabase();
  try {
    const write = db.transaction("keys", "readwrite");
    write.objectStore("keys").put(key, "refresh");
    await new Promise((ok, no) => {
      write.oncomplete = ok;
      write.onabort = () => no(write.error);
    });
  } finally { db.close(); }
  await chrome.storage.local.set({ sealed: { iv: base64(iv), data: base64(data) } });
}
async function decryptRefresh() {
  const { sealed } = await chrome.storage.local.get("sealed");
  if (!sealed) throw new Error("No stored session");
  const db = await keyDatabase();
  let key;
  try { key = await request(db.transaction("keys").objectStore("keys").get("refresh")); }
  finally { db.close(); }
  let exportDenied = false;
  try { await crypto.subtle.exportKey("raw", key); } catch (e) { exportDenied = e.name === "InvalidAccessError"; }
  if (!(key instanceof CryptoKey) || key.extractable || !exportDenied) throw new Error("Key can be exported");
  const clear = await crypto.subtle.decrypt({ name: "AES-GCM", iv: bytes(sealed.iv) }, key, bytes(sealed.data));
  return new TextDecoder().decode(clear);
}
"""

BACKGROUND = VAULT + """
const site = __SITE__;
async function token(args) {
  const response = await fetch(site + "/token", {
    method: "POST", credentials: "omit", body: JSON.stringify(args),
    headers: { "Content-Type": "application/json" },
  });
  if (!response.ok) throw new Error("Code exchange failed");
  return response.json();
}
async function signIn() {
  const verifier = base64url(crypto.getRandomValues(new Uint8Array(32)));
  const challenge = base64url(await crypto.subtle.digest("SHA-256", encoder.encode(verifier)));
  const state = crypto.randomUUID();
  const query = new URLSearchParams({ redirect_uri: chrome.identity.getRedirectURL(), state,
    code_challenge: challenge, code_challenge_method: "S256" });
  const redirect = await chrome.identity.launchWebAuthFlow({ url: site + "/authorize?" + query, interactive: true });
  const result = new URL(redirect).searchParams;
  if (result.get("state") !== state) throw new Error("Unexpected OAuth state");
  const tokens = await token({ grant_type: "authorization_code", code: result.get("code"), code_verifier: verifier });
  await save(tokens.refresh_token);
  return tokens.access_token;
}
async function restore() {
  const tokens = await token({ grant_type: "refresh_token", refresh_token: await decryptRefresh() });
  return tokens.access_token;
}
chrome.runtime.onMessage.addListener((message, sender, reply) => {
  if (sender.id !== chrome.runtime.id || !sender.url?.startsWith(chrome.runtime.getURL("/")) ||
      !["sign-in", "restore"].includes(message)) return;
  (message === "sign-in" ? signIn() : restore()).then((access) => reply({ access }), (e) => reply({ error: e.name }));
  return true;
});
"""

PANEL = """<!doctype html><meta charset="utf-8"><title>Extension sign-in</title>
<style>
  body { background: #edf0f4; margin: 0; color: #233047; font: 15px system-ui; }
  main { background: white; border: 1px solid #dce1e8; border-radius: 14px; margin: 20px; padding: 24px; }
  header { color: #516680; font-size: 12px; font-weight: 650; letter-spacing: .06em; text-transform: uppercase; }
  h1 { font-size: 24px; margin: 18px 0 8px; }
  p { color: #526074; line-height: 1.5; margin: 0 0 16px; }
  #status { border-top: 1px solid #e7ebf0; padding-top: 14px; margin: 0; }
  .error { color: #ac2530; }
  .success { color: #20604b; }
</style>
<main><header>Extension sign-in fixture</header><h1 id="title">Sign in</h1>
<p>Local OAuth provider and an embedded extension panel.</p>
<p id="status" role="status">Connecting to the provider…</p></main>
<script src="panel.js"></script>
"""

PANEL_SCRIPT = """
const api = __SITE__ + "/account";
const website = __WEBSITE__;
function report(state, title, status, style) {
  document.querySelector("#title").textContent = title;
  const element = document.querySelector("#status");
  element.textContent = status;
  element.className = style;
  parent.postMessage({ fixtureState: state }, website);
}
const account = (url, token, withCredentials = false) => new Promise((resolve) => {
  const xhr = new XMLHttpRequest();
  xhr.open("POST", url);
  xhr.responseType = "json";
  xhr.timeout = 5000;
  xhr.withCredentials = withCredentials;
  xhr.setRequestHeader("Authorization", "Bearer " + token);
  xhr.onloadend = () => resolve({ status: xhr.status, user: xhr.response,
                                  setCookie: xhr.getResponseHeader("set-cookie") });
  xhr.send();
});
(async () => {
  const mode = location.search === "?restore" ? "restore" : "sign-in";
  const reply = await chrome.runtime.sendMessage(mode);
  if (!reply?.access) {
    report("authorization-failed", "Sign-in did not complete", "The extension could not finish authorization or save a session.", "error");
    return;
  }
  const user = await account(api, reply.access);
  if (user.status !== 200 || user.setCookie !== null) {
    report("account-failed", "Could not load the account", "The session was saved, but the embedded panel could not reach the API.", "error");
    return;
  }
  const denied = await account(website + "/account", reply.access);
  const redirect = await account(__SITE__ + "/redirect", reply.access);
  const credentialed = await account(__SITE__ + "/credentialed", reply.access, true);
  const passed = [denied, redirect, credentialed].every((result) => result.status === 0);
  if (!passed) {
    report("permission-failed", "Permission check failed", "An unsupported request reached the API.", "error");
    return;
  }
  report("signed-in", "Signed in", user.user.name + " · Session ready", "success");
})().catch(() => report("unexpected-error", "Sign-in did not complete", "The extension did not receive a usable reply.", "error"));
"""


def write_fixture(folder, site, website):
    folder.mkdir()
    (folder / "manifest.json").write_text(json.dumps({
        "manifest_version": 3, "name": NAME, "version": "1.0",
        "background": {"service_worker": "background.js", "type": "module"},
        "permissions": ["identity", "storage"],
        "host_permissions": ["http://127.0.0.1/*"],
        "web_accessible_resources": [{"resources": ["panel.html"], "matches": ["http://localhost/*"]}],
    }))
    (folder / "background.js").write_text(BACKGROUND.replace("__SITE__", json.dumps(site)))
    (folder / "panel.html").write_text(PANEL)
    (folder / "panel.js").write_text(PANEL_SCRIPT.replace("__SITE__", json.dumps(site))
                                                .replace("__WEBSITE__", json.dumps(website)))


def wait_for(read, seconds):
    until = time.monotonic() + seconds
    while time.monotonic() < until:
        if result := read():
            return result
        time.sleep(0.25)


def panel_result(tab, timeout=15):
    return wait_for(lambda: sv.ev(tab, "window.states?.at(-1) || null"), timeout)


def check(folder, server, site, website):
    t = sv.T()
    sv.cmd({"do": "ext-folder", "path": str(folder), "yes": True})
    ext = wait_for(lambda: next((e for e in sv.cmd({"do": "extensions"})["extensions"]
                                 if e["name"] == NAME and e["loaded"]), None), 25)
    t.ok("the MV3 extension loads", ext is not None)
    if not ext:
        return t
    server.extension = ext["id"]
    cookie = sv.cmd({"do": "open", "url": site + "/cookie"})["id"]
    sv.cmd({"do": "wait", "id": cookie, "seconds": 10})
    t.ok("the API host starts with a site cookie", "site-session=fixture" in sv.ev(cookie, "document.cookie"))
    sv.cmd({"do": "close", "id": cookie})
    panel = sv.cmd({"do": "open", "url": website + "/panel"})["id"]
    t.ok("the extension starts interactive authorization", wait_for(lambda: server.authorizations == 1, 15))
    t.ok("the extension exchanges the code with a valid PKCE verifier",
         wait_for(lambda: server.exchanges == 1, server.delay + 12))
    result = panel_result(panel)
    t.ok("the embedded panel leaves sign-in", result == "signed-in", result)
    t.ok("the granted API received the authorized request without the site cookie", server.account_reads == 1)
    t.ok("an ungranted host did not receive the authenticated request", server.ungranted_requests == 0)
    t.ok("the native request stopped at a redirect to an ungranted host", server.redirect_requests == 1 and
         server.ungranted_requests == 0)
    t.ok("explicit credentials leave the XHR on WebKit's CORS path", server.credentialed_requests == 0)
    if result != "signed-in":
        return t

    cookie_check = sv.cmd({"do": "open", "url": site + "/cookie-check"})["id"]
    sv.cmd({"do": "wait", "id": cookie_check, "seconds": 10})
    cookies = sv.ev(cookie_check, "document.cookie")
    t.ok("the API response did not write a cookie into the browser's store",
         "site-session=fixture" in cookies and "panel-session=" not in cookies)
    sv.cmd({"do": "close", "id": cookie_check})
    sv.cmd({"do": "close", "id": panel})

    key = "extensions.credentialedFetch"
    subprocess.run(["defaults", "write", sv.SUITE, key, "-bool", "false"], check=True)
    try:
        time.sleep(0.5)  # Let the running app observe the test suite's defaults change.
        disabled = sv.cmd({"do": "open", "url": website + "/panel?restore"})["id"]
        result = panel_result(disabled)
        t.ok("turning off the native transport leaves the embedded request on WebKit",
             result == "account-failed" and server.refreshes == 1 and server.account_reads == 1, result)
        sv.cmd({"do": "close", "id": disabled})
    finally:
        subprocess.run(["defaults", "delete", sv.SUITE, key], check=True)

    sv.quit()
    sv.launch()
    assert wait_for(lambda: any(e["id"] == server.extension and e["loaded"]
                                for e in sv.cmd({"do": "extensions"})["extensions"]), 20)
    reopened = sv.cmd({"do": "open", "url": website + "/panel?restore"})["id"]
    result = panel_result(reopened, 20)
    t.ok("the reopened background decrypts the refresh record with a key that cannot be exported", server.refreshes == 2)
    t.ok("the reopened panel signs in without another authorization", result == "signed-in" and
         server.account_reads == 2 and server.authorizations == 1, result)
    t.ok("the ungranted host still received no authenticated request", server.ungranted_requests == 0)
    return t


def main(provider=None, check_flow=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--app", type=Path, default=Path(sv.APP))
    parser.add_argument("--delay", type=float, default=0)
    args = parser.parse_args()
    provider = provider or Provider
    check_flow = check_flow or check
    with tempfile.TemporaryDirectory(prefix="search-panel-sign-in-") as tmp, ThreadingHTTPServer(("127.0.0.1", 0), provider) as server:
        name = "panel-sign-in-" + secrets.token_hex(5)
        sv.use(name)
        site = f"http://127.0.0.1:{server.server_port}"
        website = f"http://localhost:{server.server_port}"
        server.delay = args.delay
        server.authorizations = server.exchanges = server.refreshes = server.account_reads = 0
        server.ungranted_requests = server.redirect_requests = server.credentialed_requests = 0
        folder = Path(tmp, "extension")
        write_fixture(folder, site, website)
        app = Path(tmp, "Search.app")
        bundle = "com.officecommun.search." + name
        shutil.copytree(args.app, app, symlinks=True)
        subprocess.run(["/usr/libexec/PlistBuddy", "-c", f"Set :CFBundleIdentifier {bundle}", str(app / "Contents/Info.plist")], check=True)
        (app / "Contents/embedded.provisionprofile").unlink(missing_ok=True)
        subprocess.run(["codesign", "-f", "-s", "-", "--entitlements", str(sv.ROOT / "Search.entitlements"), "--deep", str(app)],
                       check=True, capture_output=True)
        sv.APP = str(app)
        threading.Thread(target=server.serve_forever, daemon=True).start()
        try:
            sv.setup()
            sv.launch()
            result = check_flow(folder, server, site, website)
        finally:
            sv.finish()
            server.shutdown()
            for kind in ("WebKit", "Caches", "HTTPStorages"):
                shutil.rmtree(Path.home() / "Library" / kind / bundle, ignore_errors=True)
    result.done()
    return bool(result.failed)


if __name__ == "__main__":
    sys.exit(main())
