#!/usr/bin/env python3
"""An extension's own pages make and use a passkey behind Touch ID, as a
password manager's fingerprint unlock does (NordPass).

Build first (`./build.sh`), then `python3 Tests/extension_touch_id.py`. A copy
of build/Search.app under a bundle id of its own, so the installed app's data
isn't touched. Pass the path to a different Search.app to check that instead.

The Mac's question is never put up in a test run: `ui confirm` answers it. The
keys are the Secure Enclave's all the same, and every signature is checked
with the public key the page was given. The question itself, and the popup
that has to stay up behind it, need a finger: try them by hand.
"""
import http.server
import json
import secrets
import shutil
import subprocess
import sys
import tempfile
import threading
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("ext-touchid")
work = Path(tempfile.mkdtemp(prefix="search-touchid-"))
BUNDLE = "com.officecommun.search.touchid." + secrets.token_hex(5)
NAME = "Finger"

FILES = {
    "manifest.json": json.dumps({
        "manifest_version": 3, "name": NAME, "version": "1.0", "permissions": ["storage"],
        "host_permissions": ["https://*.example.com/*", "http://127.0.0.1/*"],
        "web_accessible_resources": [{"resources": ["page.html"], "matches": ["<all_urls>"]}],
        "content_scripts": [{"matches": ["http://127.0.0.1/*"], "js": ["content.js"]}],
    }),
    "content.js": """
const frame = document.createElement("iframe");
frame.src = chrome.runtime.getURL("page.html#framed");
frame.allow = "publickey-credentials-create *; publickey-credentials-get *";
document.body.append(frame);
""",
    "page.html": "<!doctype html><title>Finger</title><script src='page.js'></script>",
    "page.js": """
const b64 = (b) => btoa(String.fromCharCode(...new Uint8Array(b))).replace(/\\+/g, "-").replace(/\\//g, "_").replace(/=+$/, "");
const un = (t) => Uint8Array.from(atob(t.replace(/-/g, "+").replace(/_/g, "/")), (c) => c.charCodeAt(0));
const failed = (e) => ({ error: e.name, message: e.message });
const same = (a, b) => b64(a) === b64(b);
const hash = (d) => crypto.subtle.digest("SHA-256", d);
// Whose passkey it is, as a server checks it: a site's name, and for the
// extension's own id its whole origin, as Chrome has it.
const party = (rp) => hash(new TextEncoder().encode(rp && rp !== location.host ? rp : location.origin));
const verified = async (spki, der, data, client) => {
  const part = (at) => { const n = der[at + 1], raw = der.slice(at + 2, at + 2 + n).slice(-32), out = new Uint8Array(32); out.set(raw, 32 - raw.length); return [out, at + 2 + n]; };
  const [r, next] = part(2), [s] = part(next);
  const key = await crypto.subtle.importKey("spki", spki, { name: "ECDSA", namedCurve: "P-256" }, false, ["verify"]);
  return crypto.subtle.verify({ name: "ECDSA", hash: "SHA-256" }, key, new Uint8Array([...r, ...s]), new Uint8Array([...data, ...new Uint8Array(await hash(client))]));
};
// An attestation object, read from its bytes, not by where Search puts them.
const cbor = (b) => {
  let at = 0;
  const read = () => {
    const kind = b[at] >> 5; let n = b[at++] & 31;
    if (n === 24) n = b[at++]; else if (n === 25) { n = b[at] << 8 | b[at + 1]; at += 2; }
    if (kind === 0) return n;
    if (kind === 1) return -1 - n;
    if (kind === 2 || kind === 3) { const v = b.slice(at, at += n); return kind === 2 ? v : new TextDecoder().decode(v); }
    if (kind === 5) { const o = {}; while (n--) { const k = read(); o[k] = read(); } return o; }
    throw new Error("cbor " + kind);
  };
  const value = read();
  if (at !== b.length) throw new Error("bytes left over");
  return value;
};
window.make = async (rp, more = {}) => {
  const challenge = crypto.getRandomValues(new Uint8Array(32));
  const c = await navigator.credentials.create({ publicKey: { challenge, rp: { name: "Finger", ...(rp ? { id: rp } : {}) },
    user: { id: new Uint8Array([1, 2, 3]), name: "a", displayName: "a" }, pubKeyCredParams: [{ type: "public-key", alg: -7 }, { type: "public-key", alg: -257 }], ...more } });
  const client = JSON.parse(new TextDecoder().decode(c.response.clientDataJSON));
  const data = new Uint8Array(c.response.getAuthenticatorData()), object = new Uint8Array(c.response.attestationObject);
  const attested = cbor(object), sig = attested.attStmt.sig;
  return { format: attested.fmt, statement: Object.keys(attested.attStmt).join(), attests: !!sig && attested.attStmt.alg === -7 && await verified(c.response.getPublicKey(), sig, data, c.response.clientDataJSON),
    id: c.id, key: b64(c.response.getPublicKey()), type: client.type, origin: client.origin === location.origin, cross: client.crossOrigin,
    challenge: client.challenge === b64(challenge), rp: same(data.slice(0, 32), await party(rp)),
    flags: data[32], inside: same(attested.authData, data), named: c.id === b64(c.rawId) && same(data.slice(55, 87), c.rawId),
    classes: c instanceof PublicKeyCredential && c.response instanceof AuthenticatorAttestationResponse, json: c.toJSON().response.publicKey === b64(c.response.getPublicKey()) };
};
window.use = async (rp, made, more = {}) => {
  const challenge = crypto.getRandomValues(new Uint8Array(32));
  const c = await navigator.credentials.get({ publicKey: { challenge, ...(rp ? { rpId: rp } : {}),
    allowCredentials: made ? [{ type: "public-key", id: un(made.id) }] : [], ...more } });
  const data = new Uint8Array(c.response.authenticatorData), der = new Uint8Array(c.response.signature);
  const client = JSON.parse(new TextDecoder().decode(c.response.clientDataJSON));
  return { id: c.id, signed: await verified(un(made.key), der, data, c.response.clientDataJSON), rp: same(data.slice(0, 32), await party(rp)),
    type: client.type, challenge: client.challenge === b64(challenge), flags: data[32], user: [...new Uint8Array(c.response.userHandle)],
    classes: c instanceof PublicKeyCredential && c.response instanceof AuthenticatorAssertionResponse };
};
window.tried = (f) => f().catch(failed);
if (location.hash === "#framed") tried(() => make("login.example.com")).then((r) => chrome.storage.local.set({ framed: r }));
""",
}


class Page(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        self.send_response(200)
        self.send_header("Content-Type", "text/html")
        self.end_headers()
        self.wfile.write(b"<!doctype html><title>Site</title><body>Site")

    def log_message(self, *_): pass


def probe_copy():
    app = work / "Search.app"
    shutil.copytree(sys.argv[1] if len(sys.argv) > 1 else sv.APP, app, symlinks=True)
    subprocess.run(["/usr/libexec/PlistBuddy", "-c", f"Set :CFBundleIdentifier {BUNDLE}", str(app / "Contents/Info.plist")], check=True)
    (app / "Contents/embedded.provisionprofile").unlink(missing_ok=True)
    subprocess.run(["codesign", "-f", "-s", "-", "--entitlements", str(Path(sv.ROOT, "Search.entitlements")), "--deep", str(app)],
                   check=True, capture_output=True)
    return str(app)


def run(page, js):
    sv.ev(page, f"window.R = 'waiting'; Promise.resolve().then(() => {js})"
          ".then(v => window.R = JSON.stringify(v ?? null), e => window.R = JSON.stringify({ error: e.name, message: e.message })); 1")
    for _ in range(40):
        r = sv.ev(page, "window.R")
        if r != "waiting": return json.loads(r)
        time.sleep(0.25)
    return "waiting"


def loaded():
    for _ in range(60):
        ext = next((x for x in sv.cmd({"do": "extensions"})["extensions"] if x["name"] == NAME and x["loaded"]), None)
        if ext: return ext
        time.sleep(0.5)
    return None


def page_of(ext):
    tab = sv.cmd({"do": "ext-page", "id": ext["id"], "path": "page.html"})["id"]
    for _ in range(40):
        if sv.ev(tab, "typeof window.make") == "function": break
        time.sleep(0.25)
    return tab


def main():
    t = sv.T()
    folder = work / "ext"
    folder.mkdir()
    for name, body in FILES.items(): (folder / name).write_text(body)
    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Page)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    sv.APP = probe_copy()
    try:
        sv.setup(sidebar=True)
        sv.launch()
        sv.cmd({"do": "ext-answer", "answer": "yes"})
        sv.cmd({"do": "ext-folder", "path": str(folder), "yes": True})
        ext = loaded()
        t.ok("the extension loads", ext is not None)
        if not ext: return t
        tab = page_of(ext)
        if run(tab, "PublicKeyCredential.isUserVerifyingPlatformAuthenticatorAvailable()") is not True:
            print("this Mac has no Secure Enclave, or no way to ask its owner: nothing more to check")
            return t
        t.ok("the page is told of an authenticator", True)

        sv.cmd({"do": "ui", "confirm": False})
        t.ok("a no from the Mac's owner is a refusal", run(tab, "make()").get("error") == "NotAllowedError")
        sv.cmd({"do": "ui", "confirm": True})

        own = run(tab, "make()")
        good = {"type": "webauthn.create", "origin": True, "cross": False, "challenge": True, "rp": True, "flags": 0x45, "inside": True,
                "named": True, "classes": True, "json": True, "format": "none", "statement": ""}
        t.ok("a passkey for the extension itself", {k: own.get(k) for k in good} == good, own)
        site = run(tab, "make('login.example.com')")
        t.ok("a passkey for a site it has access to", {k: site.get(k) for k in good} == good, site)

        named = run(tab, "make(location.host)")
        t.ok("the same when it names its own id", {k: named.get(k) for k in good} == good, named)
        direct = run(tab, "make(undefined, { attestation: 'direct' })")
        t.ok("asked to attest, the new key signs for itself", {k: direct.get(k) for k in good} == {**good, "format": "packed", "statement": "alg,sig"}
             and direct.get("attests") is True, direct)

        used = {"signed": True, "rp": True, "type": "webauthn.get", "challenge": True, "flags": 0x05, "user": [1, 2, 3], "classes": True}
        for what, rp, made in (("its own", "undefined", own), ("the site's", "'login.example.com'", site)):
            got = run(tab, f"use({rp}, {json.dumps(made)})")
            t.ok(f"{what} passkey signs, and the signature holds", {k: got.get(k) for k in used} == used, got)
        found = run(tab, f"navigator.credentials.get({{ publicKey: {{ challenge: new Uint8Array(32) }} }}).then((c) => c.id)")
        t.ok("the newest found without being named", found == direct["id"], found)

        for what, js, error in (
            ("a site it has no access to", "make('login.example.org')", "SecurityError"),
            ("a suffix anyone registers under", "make('com')", "SecurityError"),
            ("one passkey used for another site", f"use('login.example.com', {json.dumps(own)})", "NotAllowedError"),
            ("one it already has", f"make(undefined, {{ excludeCredentials: [{{ type: 'public-key', id: un('{own['id']}') }}] }})", "InvalidStateError"),
            ("only an algorithm it hasn't", "make(undefined, { pubKeyCredParams: [{ type: 'public-key', alg: -257 }] })", "NotSupportedError"),
            ("a security key", "make(undefined, { authenticatorSelection: { authenticatorAttachment: 'cross-platform' } })", "NotAllowedError"),
            ("one given up before", "navigator.credentials.get({ signal: AbortSignal.abort(), publicKey: { challenge: new Uint8Array(32) } })", "AbortError"),
        ):
            got = run(tab, js)
            t.ok(f"refused: {what}", isinstance(got, dict) and got.get("error") == error, got)

        sv.cmd({"do": "open", "url": f"http://127.0.0.1:{server.server_port}/"})
        framed = None
        for _ in range(40):
            framed = run(tab, "chrome.storage.local.get('framed').then((r) => r.framed)")
            if framed: break
            time.sleep(0.25)
        t.ok("its frame in a web page makes one too, and says it was framed",
             bool(framed) and {k: framed.get(k) for k in good} == {**good, "cross": True}, framed)

        sv.quit()
        sv.launch()
        ext = loaded()
        tab = page_of(ext)
        sv.cmd({"do": "ui", "confirm": True})
        got = run(tab, f"use(undefined, {json.dumps(own)})")
        t.ok("after a restart the passkey still signs", {k: got.get(k) for k in used} == used, got)

        sv.cmd({"do": "ext-remove", "id": ext["id"]})
        time.sleep(1.5)
        sv.cmd({"do": "ext-folder", "path": str(folder), "yes": True})
        tab = page_of(loaded())
        got = run(tab, f"use(undefined, {json.dumps(own)})")
        t.ok("removed with its extension", got.get("error") == "NotAllowedError", got)
        return t
    finally:
        server.shutdown()
        sv.finish()
        for kind in ("WebKit", "Caches", "HTTPStorages"):
            shutil.rmtree(Path.home() / "Library" / kind / BUNDLE, ignore_errors=True)
        shutil.rmtree(work, ignore_errors=True)


if __name__ == "__main__":
    result = main()
    result.done()
    sys.exit(1 if result.failed else 0)
