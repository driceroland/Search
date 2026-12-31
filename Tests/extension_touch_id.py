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
        "manifest_version": 3, "name": NAME, "version": "1.0", "permissions": ["storage", "offscreen"],
        "action": {"default_popup": "popup.html"},
        "host_permissions": ["https://*.example.com/*", "http://127.0.0.1/*"],
        "web_accessible_resources": [{"resources": ["page.html"], "matches": ["<all_urls>"]}],
        "content_scripts": [{"matches": ["http://127.0.0.1/*"], "js": ["content.js"]}],
    }),
    # A frame to click in, and one nobody can: no size, not shown, in a closed
    # shadow root, told to ask by a button outside it (as NordPass has one).
    "content.js": """
const frame = (hash, into) => {
  const f = document.createElement("iframe");
  f.src = chrome.runtime.getURL("page.html" + hash);
  f.allow = "publickey-credentials-create *; publickey-credentials-get *";
  into.append(f);
  return f;
};
frame("#shown", document.body).id = "shown";
const host = document.createElement("div");
frame("#hidden", host.attachShadow({ mode: "closed" })).style = "width:0;height:0;display:none";
const button = document.createElement("button");
button.id = "unlock"; button.textContent = "Unlock";
button.onclick = () => chrome.storage.local.set({ go: Date.now() });
document.body.append(host, button);
""",
    "page.html": "<!doctype html><title>Finger</title><script src='page.js'></script><button id=press>Press</button>",
    "popup.html": "<!doctype html><title>Popup</title><script src='page.js'></script><p style='width:200px;height:100px'>Popup",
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
  return { id: c.id, cross: client.crossOrigin, signed: await verified(un(made.key), der, data, c.response.clientDataJSON), rp: same(data.slice(0, 32), await party(rp)),
    type: client.type, challenge: client.challenge === b64(challenge), flags: data[32], user: [...new Uint8Array(c.response.userHandle)],
    classes: c instanceof PublicKeyCredential && c.response instanceof AuthenticatorAssertionResponse };
};
// Kept where the passkey was made, never on a security key.
window.inside = { allowCredentials: [{ type: "public-key", id: new Uint8Array(32), transports: ["internal"] }] };
// A security key's, as a test run makes one up: nothing is signed.
window.key = async (rp, transports, more = {}) => {
  const c = await navigator.credentials.get({ publicKey: { challenge: new Uint8Array(32).fill(7), ...(rp ? { rpId: rp } : {}),
    allowCredentials: [{ type: "public-key", id: new Uint8Array(16).fill(9), ...(transports ? { transports } : {}) }], ...more } });
  const client = JSON.parse(new TextDecoder().decode(c.response.clientDataJSON));
  return { type: client.type, origin: client.origin === location.origin, attachment: c.authenticatorAttachment, json: c.toJSON().authenticatorAttachment };
};
window.tried = (f) => f().catch(failed);
window.who = (...id) => ({ user: { id: new Uint8Array(id), name: "b", displayName: "b" } });
// What a page nobody runs a script in tried, kept for the test to read.
window.both = async (key) => {
  const { made } = await chrome.storage.local.get("made");
  const active = navigator.userActivation.isActive;
  const got = await tried(() => use(undefined, made)), created = await tried(() => make(undefined, who(9)));
  const keyed = await tried(() => window.key("login.example.com", ["usb"]));
  await chrome.storage.local.set({ [key]: { active, got, created, keyed } });
};
if (location.hash === "#shown") { both("loaded"); addEventListener("click", () => both("clicked")); }
if (location.hash === "#hidden") chrome.storage.onChanged.addListener((c) => { if (c.go && c.go.newValue) both("unlocked"); });
if (location.hash === "#offscreen") both("offscreen");
if (location.pathname === "/popup.html") both("popup").then(() => close());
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
    # No icon in the Dock while it runs.
    subprocess.run(["/usr/libexec/PlistBuddy", "-c", "Add :LSUIElement bool true", str(app / "Contents/Info.plist")], check=True)
    (app / "Contents/embedded.provisionprofile").unlink(missing_ok=True)
    subprocess.run(["codesign", "-f", "-s", "-", "--entitlements", str(Path(sv.ROOT, "Search.entitlements")), "--deep", str(app)],
                   check=True, capture_output=True)
    return str(app)


def window(profile):
    found = [i for i, w in enumerate(sv.cmd({"do": "windows"})["windows"], 1) if w["profile"] == profile]
    return {"window": found[0]} if found else {}


def start(page, js, press=True, at={}):
    """A request made, as after a click in that page unless told not to."""
    if press: sv.cmd({"do": "tap", "id": page, "selector": "#press", "touch": True, **at})
    sv.cmd({"do": "eval", "id": page, **at, "js":
            f"window.R = 'waiting'; Promise.resolve().then(() => {js})"
            ".then(v => window.R = JSON.stringify(v ?? null), e => window.R = JSON.stringify({ error: e.name, message: e.message })); 1"})


def result(page, at={}):
    for _ in range(80):
        r = sv.cmd({"do": "eval", "id": page, "js": "window.R", **at}).get("value")
        if r != "waiting": return json.loads(r)
        time.sleep(0.1)
    return "waiting"


def run(page, js, press=True, at={}):
    start(page, js, press, at)
    return result(page, at)


def until(read, tries=60):
    for _ in range(tries):
        value = read()
        if value: return value
        time.sleep(0.25)
    return None


def loaded(at={}):
    return until(lambda: next((x for x in sv.cmd({"do": "extensions", **at})["extensions"] if x["name"] == NAME and x["loaded"]), None))


def page_of(ext, at={}):
    tab = sv.cmd({"do": "ext-page", "id": ext["id"], "path": "page.html", **at})["id"]
    until(lambda: sv.cmd({"do": "eval", "id": tab, "js": "typeof window.both", **at}).get("value") == "function")
    return tab


def question(): return sv.cmd({"do": "ext-touchid"})["asking"]
def kept(ext, at={}): return sv.cmd({"do": "ext-touchid", "id": ext["id"], **at})["kept"]
def rest(): sv.cmd({"do": "ext-touchid", "rest": True})
def hold(on): sv.cmd({"do": "ext-touchid", "wait": on})


def refused(got): return isinstance(got, dict) and got.get("error") == "NotAllowedError"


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
        t.ok("after a no, not asked again until it is used again", refused(run(tab, "make()", press=False)) and kept(ext) == 0)

        own = run(tab, "make()")
        good = {"type": "webauthn.create", "origin": True, "cross": False, "challenge": True, "rp": True, "flags": 0x45, "inside": True,
                "named": True, "classes": True, "json": True, "format": "none", "statement": ""}
        t.ok("a passkey for the extension itself", {k: own.get(k) for k in good} == good, own)
        t.ok("none in the name of a site, even one it has access to", refused(run(tab, "make('login.example.com')")) and kept(ext) == 1)

        named = run(tab, "make(location.host, who(4))")
        t.ok("the same when it names its own id", {k: named.get(k) for k in good} == good, named)
        direct = run(tab, "make(undefined, { attestation: 'direct', ...who(5) })")
        t.ok("asked to attest, the new key signs for itself", {k: direct.get(k) for k in good} == {**good, "format": "packed", "statement": "alg,sig"}
             and direct.get("attests") is True, direct)

        used = {"signed": True, "rp": True, "type": "webauthn.get", "challenge": True, "flags": 0x05, "user": [1, 2, 3], "classes": True}
        got = run(tab, f"use(undefined, {json.dumps(own)})")
        t.ok("its own passkey signs, and the signature holds", {k: got.get(k) for k in used} == used, got)
        found = run(tab, f"navigator.credentials.get({{ publicKey: {{ challenge: new Uint8Array(32) }} }}).then((c) => c.id)")
        t.ok("the newest found without being named", found == direct["id"], found)

        for what, js, error in (
            ("a site it has no access to", "make('login.example.org')", "SecurityError"),
            ("a suffix anyone registers under", "make('com')", "SecurityError"),
            ("one passkey used for another site", f"use('login.example.com', {json.dumps(own)}, inside)", "NotAllowedError"),
            ("one it already has", f"make(undefined, {{ excludeCredentials: [{{ type: 'public-key', id: un('{own['id']}') }}] }})", "InvalidStateError"),
            ("only an algorithm it hasn't", "make(undefined, { pubKeyCredParams: [{ type: 'public-key', alg: -257 }] })", "NotSupportedError"),
            ("a security key", "make(undefined, { authenticatorSelection: { authenticatorAttachment: 'cross-platform' } })", "NotAllowedError"),
            ("no challenge", "navigator.credentials.get({ publicKey: {} })", "TypeError"),
            ("no challenge for a new one", "make(undefined, { challenge: undefined })", "TypeError"),
            ("an empty challenge", "make(undefined, { challenge: new Uint8Array() })", "TypeError"),
            ("a challenge that is no bytes", "make(undefined, { challenge: 32 })", "TypeError"),
            ("only a type there isn't", "make(undefined, { pubKeyCredParams: [{ type: 'other', alg: -7 }] })", "NotSupportedError"),
            ("a site in capitals", "make('Login.example.com')", "SecurityError"),
            ("a name that ends in a number", "make('login.example.1')", "SecurityError"),
            ("one given up before", "navigator.credentials.get({ signal: AbortSignal.abort(), publicKey: { challenge: new Uint8Array(32) } })", "AbortError"),
        ):
            got = run(tab, js)
            t.ok(f"refused: {what}", isinstance(got, dict) and got.get("error") == error, got)

        # A key Search doesn't hold is a security key's (#2924): the Mac asks.
        plugged = {"type": "webauthn.get", "origin": True, "attachment": "cross-platform", "json": "cross-platform"}
        for what, js in (("over USB", "key('login.example.com', ['usb', 'nfc'])"), ("that doesn't say where it is", "key('login.example.com')")):
            got = run(tab, js)
            t.ok(f"a security key {what} for a site it has access to", got == plugged, got)
        for what, js, error in (
            ("one for a site it has no access to", "key('example.org', ['usb'])", "SecurityError"),
            ("one for the extension's own id", "key(undefined, ['usb'])", "NotAllowedError"),
            ("one that is no security key's", "key('login.example.com', ['internal', 'hybrid'])", "NotAllowedError"),
        ):
            got = run(tab, js)
            t.ok(f"refused: {what}", isinstance(got, dict) and got.get("error") == error, got)
        rest()
        t.ok("refused: a security key with nothing pressed for a while", refused(run(tab, "key('login.example.com', ['usb'])", press=False)))

        # One passkey per user.
        first = run(tab, "make(undefined, who(6))")
        before = kept(ext)
        again = run(tab, "make(undefined, who(6))")
        t.ok("the same user twice: the new one takes the old one's place", again.get("id") not in (None, first["id"]) and kept(ext) == before, again)
        t.ok("and the old one is gone", refused(run(tab, f"use(undefined, {json.dumps(first)})")))
        t.ok("while the new one signs", run(tab, f"use(undefined, {json.dumps(again)})").get("signed") is True)
        run(tab, "make(undefined, who(7))")
        t.ok("another user has one beside it", kept(ext) == before + 1)

        # Only for an extension just used, from a page in sight.
        time.sleep(5.5)
        t.ok("nothing pressed for a while: refused", refused(run(tab, f"use(undefined, {json.dumps(own)})", press=False)))
        run(tab, f"chrome.storage.local.set({{ made: {json.dumps(again)} }})")
        stored = lambda key: until(lambda: run(tab, f"chrome.storage.local.get('{key}').then((r) => r.{key})", press=False), 25)
        run(tab, "chrome.offscreen.createDocument({ url: 'page.html#offscreen', reasons: ['DOM_PARSER'], justification: 'test' })")
        off = stored("offscreen")
        t.ok("an offscreen page is refused, just used or not", bool(off) and refused(off["got"]) and refused(off["created"]), off)
        rest()
        sv.cmd({"do": "ext-press", "id": ext["id"]})
        popup = stored("popup")
        t.ok("its popup may ask as its button opens it", bool(popup) and popup["got"].get("signed") is True and "id" in popup["created"], popup)
        t.ok("and for a security key", bool(popup) and popup["keyed"] == plugged, popup)
        rest()

        # A window of the extension's own, as NordPass opens from its icon in a
        # site's sign-in box: its button there unlocks.
        have = len(sv.cmd({"do": "windows"})["windows"])
        run(tab, f"chrome.windows.create({{ url: '{ext['base']}page.html?window', type: 'popup', width: 400, height: 550 }}).then(() => 1)")
        until(lambda: len(sv.cmd({"do": "windows"})["windows"]) > have)
        at = {"window": have + 1}
        own_window = until(lambda: next((x["id"] for x in sv.cmd({"do": "tabs", **at})["tabs"] if "?window" in x["url"]), None))
        until(lambda: sv.cmd({"do": "eval", "id": own_window, "js": "typeof window.both", **at}).get("value") == "function")
        rest()
        t.ok("a window of its own, nothing pressed: refused", refused(run(own_window, f"use(undefined, {json.dumps(again)})", press=False, at=at)))
        got = run(own_window, f"use(undefined, {json.dumps(again)})", at=at)
        t.ok("its button there pressed, its passkey signs", got.get("signed") is True and got.get("cross") is False, got)
        run(own_window, "setTimeout(() => close(), 50)", press=False, at=at)
        rest()

        # Framed by a website.
        before = kept(ext)
        web = sv.cmd({"do": "open", "url": f"http://127.0.0.1:{server.server_port}/"})["id"]
        framed = stored("loaded")
        t.ok("framed by a website, with no click: refused", bool(framed) and refused(framed["got"]) and refused(framed["created"]), framed)
        sv.cmd({"do": "tap", "id": web, "selector": "#shown", "touch": True})
        framed = stored("clicked")
        t.ok("clicked in the frame, its passkey signs", bool(framed) and framed["got"].get("signed") is True, framed)
        t.ok("and says it was framed", bool(framed) and framed["got"].get("cross") is True, framed)
        t.ok("but it makes none there, click or not", bool(framed) and refused(framed["created"]) and kept(ext) == before, framed)
        t.ok("nor asks for a security key there", bool(framed) and refused(framed["keyed"]), framed)
        sv.cmd({"do": "tap", "id": web, "selector": "#unlock", "touch": True})
        framed = stored("unlocked")
        t.ok("a click elsewhere on the page is none in the frame: refused",
             bool(framed) and framed["active"] is False and refused(framed["got"]) and refused(framed["created"]), framed)
        # The question up, and what may happen meanwhile.
        hold(True)
        start(tab, "make(undefined, who(8))")
        words = until(question)
        t.ok("the question names who asks", words == f"let \u201c{NAME}\u201d know it\u2019s you", words)
        t.ok("a second one meanwhile is refused", run(page_of(ext), "make()").get("message") == "A request is already pending.")
        hold(False)
        t.ok("answered, it is made", "id" in result(tab) and kept(ext) == before + 1)

        for what, js, error in (("past its timeout", "make(undefined, { timeout: 700, ...who(20) })", "NotAllowedError"),
                                ("given up", "{ const c = new AbortController(); setTimeout(() => c.abort(), 700); return navigator.credentials.get({ signal: c.signal, publicKey: { challenge: new Uint8Array(32) } }); }", "AbortError")):
            hold(True)
            start(tab, js)
            up = until(question)
            got = result(tab)
            t.ok(f"{what}, the question goes and the page is told", bool(up) and got.get("error") == error and until(lambda: not question()), got)
            hold(False)

        def meanwhile(what, act):
            asks = page_of(ext)
            count = kept(ext)
            hold(True)
            start(asks, "make(undefined, who(30))")
            up = until(question)
            act(asks)
            time.sleep(1)
            hold(False)
            time.sleep(1)
            t.ok(f"{what} while the question is up: nothing kept", bool(up) and kept(ext) == count and not question(), (up, kept(ext), count))

        meanwhile("its page left", lambda asks: sv.cmd({"do": "eval", "id": asks, "js": "location.href = 'page.html?left'; 1"}))
        meanwhile("its page closed", lambda asks: sv.cmd({"do": "close", "id": asks}))
        meanwhile("the extension reloaded", lambda _: sv.cmd({"do": "ext-reload", "id": ext["id"]}))
        ext = loaded()
        meanwhile("the extension turned off", lambda _: sv.cmd({"do": "ext-enable", "id": ext["id"], "on": False}))
        sv.cmd({"do": "ext-enable", "id": ext["id"], "on": True})
        ext = loaded()

        # Private tabs. Search never opens an extension's own page in one: what
        # may ask there is its popup over it, and its frame in the site.
        site_url = f"http://127.0.0.1:{server.server_port}/"
        def private(let_in):
            sv.cmd({"do": "ext-private", "id": ext["id"], "on": let_in})
            run(tab, "chrome.storage.local.remove(['popup', 'loaded', 'clicked'])", press=False)
            rest()
            sv.cmd({"do": "ext-press", "id": ext["id"]})
            return stored("popup")
        sv.sp("private", url=site_url)
        count, tab = kept(ext), page_of(ext)
        got = private(False)
        t.ok("over a private tab, one not let in is refused", bool(got) and refused(got["got"]) and refused(got["created"]), got)
        got = private(True)
        t.ok("let in, it uses its passkey there", bool(got) and got["got"].get("signed") is True, got)
        t.ok("but makes none", bool(got) and refused(got["created"]) and kept(ext) == count, got)
        shy = sv.cmd({"do": "open", "url": site_url, "private": True})["id"]
        stored("loaded")
        sv.cmd({"do": "tap", "id": shy, "selector": "#shown", "touch": True})
        got = stored("clicked")
        t.ok("nor framed in a private tab, where it may use one", bool(got) and got["got"].get("signed") is True and refused(got["created"]) and kept(ext) == count, got)
        sv.cmd({"do": "ext-private", "id": ext["id"], "on": False})

        sv.quit()
        sv.launch()
        ext = loaded()
        tab = page_of(ext)
        sv.cmd({"do": "ui", "confirm": True})
        got = run(tab, f"use(undefined, {json.dumps(own)})")
        t.ok("after a restart the passkey still signs", {k: got.get(k) for k in used} == used, got)

        # The same extension in another profile.
        sv.cmd({"do": "settings", "set": "profiles.extensions", "value": True, "find": "separate extensions"})
        sv.quit()
        sv.launch()
        sv.cmd({"do": "ui", "confirm": True})
        sv.cmd({"do": "ext-answer", "answer": "yes"})
        sv.cmd({"do": "profile", "action": "new", "name": "Work"})
        sv.cmd({"do": "profile", "action": "window", "name": "Work"})
        work_at = until(lambda: window("Work"))
        sv.cmd({"do": "ext-answer", "answer": "yes", **work_at})
        sv.cmd({"do": "ext-folder", "path": str(folder), "yes": True, **work_at})
        other = loaded(work_at)
        there = page_of(other, work_at)
        t.ok("another profile's copy of it has none of these", other["id"] == ext["id"] and kept(other, work_at) == 0
             and refused(run(there, f"use(undefined, {json.dumps(own)})", at=work_at)))
        count = kept(ext, window("Personal"))
        theirs = run(there, "make()", at=work_at)
        here = page_of(loaded(window("Personal")), window("Personal"))
        t.ok("nor does this one have that one's", "id" in theirs and kept(other, work_at) == 1 and kept(ext, window("Personal")) == count
             and refused(run(here, f"use(undefined, {json.dumps(theirs)})", at=window("Personal"))), theirs)
        t.ok("and the same user there replaced nothing here", run(here, f"use(undefined, {json.dumps(own)})", at=window("Personal")).get("signed") is True)

        ext = loaded()
        tab = page_of(ext)
        hold(True)
        start(tab, "make(undefined, who(50))")
        up = until(question)
        sv.cmd({"do": "ext-remove", "id": ext["id"]})
        time.sleep(1)
        hold(False)
        time.sleep(1.5)
        t.ok("removed while the question is up: nothing kept", bool(up) and kept(ext) == 0, up)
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
