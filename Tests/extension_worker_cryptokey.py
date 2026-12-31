#!/usr/bin/env python3
"""An MV3 background can save and recover non-extractable IndexedDB keys
without freezing its extension (idea 439).

Build first (`./build.sh`), then `python3 Tests/extension_worker_cryptokey.py`.
A copy of build/Search.app under a bundle id of its own uses WebKit's default
store without touching the installed app's data. Pass the path to a different
Search.app to check that build instead.

WebKit's extension service workers can deadlock wrapping or unwrapping keys
on the web process's main thread. Read the actual key from another extension
page as well as from a newly started background, and decrypt the old text.

With SEARCH_NORDPASS=1 (needs the network), the real NordPass from the Chrome
Web Store too: its background runs as a page (#2779).
"""
import json
import os
import secrets
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("ext-cryptokey")
work = Path(tempfile.mkdtemp(prefix="search-cryptokey-"))
BUNDLE = "com.officecommun.search.cryptokey." + secrets.token_hex(5)
NAME = "KeyStore"
NORDPASS = "eiaeiblijfjekdanodkjadfinkhbfgcd"

FILES = {
    "manifest.json": json.dumps({
        "manifest_version": 3, "name": NAME, "version": "1.0",
        "background": {"service_worker": "bg.js", "type": "module"}, "permissions": ["storage"],
        "content_scripts": [{"matches": ["http://127.0.0.1/*"], "js": ["content.js"]}],
    }),
    "bg.js": """
import { openWith, decrypt } from "./db.js";

const access = openWith(indexedDB);
const started = crypto.randomUUID();
if (typeof document !== "undefined") document.documentElement.dataset.backgroundStarted = started;
const handlers = {
  started: () => started,
  plain: () => access("readwrite", (store) => {
    store.put({ plain: [1, "two", new Uint8Array(3)] }, "plain");
    return "stored";
  }),
  async write() {
    const key = await crypto.subtle.generateKey({ name: "AES-GCM", length: 256 }, false, ["encrypt", "decrypt"]);
    const iv = crypto.getRandomValues(new Uint8Array(12));
    const cipher = await crypto.subtle.encrypt({ name: "AES-GCM", iv }, key, new TextEncoder().encode("before restart"));
    await access("readwrite", (store) => {
      store.put(key, "key");
      store.add({ iv, cipher, nested: new Map([["keys", new Set([key])]]) }, "cipher");
      store.openCursor(IDBKeyRange.only("key")).onsuccess = (event) => event.target.result.update({ key });
    });
    return "stored";
  },
  read: decrypt,
};
chrome.runtime.onMessage.addListener((m, s, reply) => {
  if (!Object.hasOwn(handlers, m)) return;
  Promise.resolve().then(handlers[m]).then(reply, e => reply({ error: e.name, message: e.message }));
  return true;
});
""",
    "content.js": """
indexedDB.databases().then((dbs) => {
  const ownDatabase = dbs.some((db) => db.name === "keys");
  let backgroundPage = false;
  try { backgroundPage = !!chrome.extension?.getBackgroundPage?.(); } catch (e) {}
  document.documentElement.dataset.contentAccess = JSON.stringify({ ownDatabase, backgroundPage });
});
""",
    "db.js": """
export const request = (r) => new Promise((ok, no) => {
  r.onsuccess = () => ok(r.result);
  r.onerror = () => no(r.error);
});
export const openWith = (factory) => async (mode, use) => {
  const open = factory.open("keys", 1);
  open.onupgradeneeded = () => open.result.createObjectStore("k");
  const db = await request(open);
  try {
    const transaction = db.transaction("k", mode);
    const result = use(transaction.objectStore("k"));
    await new Promise((ok, no) => {
      transaction.oncomplete = ok;
      transaction.onabort = () => no(transaction.error);
    });
    return result;
  } finally { db.close(); }
};
export async function decrypt() {
  const access = openWith(indexedDB);
  const [record, { iv, cipher, nested }, { plain }] = await access("readonly", (store) =>
    Promise.all(["key", "cipher", "plain"].map((k) => request(store.get(k)))));
  const keys = [record.key, ...nested.get("keys")];
  const recovered = [];
  for (const key of keys) {
    const result = { genuine: key instanceof CryptoKey, extractable: key.extractable, exportError: null };
    try { await crypto.subtle.exportKey("raw", key); } catch (e) { result.exportError = e.name; }
    const bytes = await crypto.subtle.decrypt({ name: "AES-GCM", iv }, key, cipher);
    recovered.push({ ...result, text: new TextDecoder().decode(bytes) });
  }
  return { recovered, plain: [plain[0], plain[1], plain[2].byteLength] };
}
""",
    "page.html": "<!doctype html><title>KeyStore</title>",
}


def probe_copy():
    app = work / "Search.app"
    shutil.copytree(sys.argv[1] if len(sys.argv) > 1 else sv.APP, app, symlinks=True)
    subprocess.run(["/usr/libexec/PlistBuddy", "-c", f"Set :CFBundleIdentifier {BUNDLE}", str(app / "Contents/Info.plist")], check=True)
    (app / "Contents/embedded.provisionprofile").unlink(missing_ok=True)
    subprocess.run(["codesign", "-f", "-s", "-", "--entitlements", str(Path(sv.ROOT, "Search.entitlements")), "--deep", str(app)],
                   check=True, capture_output=True)
    return str(app)


def nordpass(t):
    """The real one from the store (needs the network): its background is a
    page, and starts. Nobody signs in."""
    sv.cmd({"do": "ext-add", "id": NORDPASS, "yes": True})
    ext = None
    for _ in range(180):
        ext = next((x for x in sv.cmd({"do": "extensions"})["extensions"] if x["id"] == NORDPASS and x["loaded"]), None)
        if ext: break
        time.sleep(0.5)
    t.ok("NordPass installs from the Chrome Web Store and loads", ext is not None)
    if not ext: return
    time.sleep(8)
    found = list(Path(sv.SUPPORT).rglob(f"{NORDPASS}/manifest.json"))
    background = json.loads(found[0].read_text())["background"] if found else {}
    t.ok("its background is run as a page", "js/background.js" in background.get("scripts", []), background)
    # Its consent page, which its background opens after an install: the
    # popup waits on that one, drawing nothing to read.
    asked = None
    for _ in range(40):
        asked = next((x for x in sv.sp("state")["tabs"] if x["url"].startswith(f"chrome-extension://{NORDPASS}/app.html")), None)
        if asked: break
        time.sleep(0.5)
    t.ok("its background opens its first page", asked is not None)
    if not asked: return
    tab = asked["id"]
    page = sv.ev(tab, "(() => { const b = chrome.extension.getBackgroundPage && chrome.extension.getBackgroundPage(); return b ? typeof b.document : 'none'; })()")
    t.ok("its background is there, with a document", page == "object", page)


def main():
    t = sv.T()
    folder = work / "ext"
    folder.mkdir()
    for name, body in FILES.items(): (folder / name).write_text(body)
    sv.APP = probe_copy()
    try:
        sv.setup(sidebar=True)
        sv.launch()
        sv.cmd({"do": "ext-answer", "answer": "yes"})
        sv.cmd({"do": "ext-folder", "path": str(folder), "yes": True})
        ext = None
        for _ in range(60):
            ext = next((x for x in sv.cmd({"do": "extensions"})["extensions"] if x["name"] == NAME and x["loaded"]), None)
            if ext: break
            time.sleep(0.5)
        t.ok("the extension loads", ext is not None)
        if not ext: return t
        tab = sv.cmd({"do": "ext-page", "id": ext["id"], "path": "page.html"})["id"]
        time.sleep(1.5)

        def run(page, js):
            sv.ev(page, f"window.R = 'waiting'; Promise.resolve().then(() => {js})"
                  ".then(v => window.R = JSON.stringify(v ?? null), e => window.R = JSON.stringify(String(e))); 1")
            for _ in range(40):
                r = sv.ev(page, "window.R")
                if r != "waiting": return json.loads(r)
                time.sleep(0.25)
            return "waiting"

        def ask(what):
            return run(tab, f"chrome.runtime.sendMessage({json.dumps(what)})")

        started = ask("started")
        t.ok("the background answers", isinstance(started, str) and len(started) == 36, started)
        again = ask("plain")
        t.ok("plain values are stored", again == "stored", again)
        wrote = ask("write")
        t.ok("put, add and cursor.update commit CryptoKeys", wrote == "stored", wrote)
        t.ok("the page still runs script", sv.ev(tab, "document.title") == NAME)
        t.ok("and the background still answers", ask("started") == started)
        if wrote != "stored": return t

        key = {"genuine": True, "extractable": False, "exportError": "InvalidAccessError", "text": "before restart"}
        expected = {"recovered": [key, key], "plain": [1, "two", 3]}
        page_read = run(tab, "import('./db.js').then(({ decrypt }) => decrypt())")
        t.ok("the extension page can read and use the native keys from the same IndexedDB", page_read == expected, page_read)

        site = sv.cmd({"do": "open", "url": f"{sv.BASE}/website"})["id"]
        sv.cmd({"do": "wait", "id": site, "seconds": 10})
        databases = "indexedDB.databases().then((dbs) => dbs.some((db) => db.name === 'keys'))"
        t.ok("the key database is present at the extension origin", run(tab, databases) is True)
        t.ok("a website's IndexedDB does not see it", run(site, databases) is False)
        for _ in range(30):
            content_access = sv.ev(site, "document.documentElement.dataset.contentAccess")
            if content_access: break
            time.sleep(0.25)
        t.ok("the content script has neither the database nor a background window",
             content_access == '{"ownDatabase":false,"backgroundPage":false}', content_access)
        sv.cmd({"do": "close", "id": site})

        extra = sv.cmd({"do": "ext-page", "id": ext["id"], "path": "_generated_background_page.html"})["id"]
        sv.cmd({"do": "wait", "id": extra, "seconds": 10})
        outside = sv.ev(extra, """({
  hasEntry: !!document.querySelector('script[src="bg.js"], script[src="search-background-entry.js"]'),
  ran: !!document.documentElement.dataset.backgroundStarted,
})""")
        t.ok("opening the generated background URL does not run a second copy",
             outside == {"hasEntry": True, "ran": False}, outside)
        sv.cmd({"do": "close", "id": extra})

        revived = run(tab, "chrome.runtime.sendNativeMessage('search', {api: 'background.revive', args: []})")
        t.ok("Search reloads the extension background", revived == {"value": True}, revived)
        sv.cmd({"do": "close", "id": tab})
        # Reloads invalidate the context in the old tab. Open a new one to
        # make sure we get a new background, before quitting Search at all.
        time.sleep(3)
        tab = sv.cmd({"do": "ext-page", "id": ext["id"], "path": "page.html"})["id"]
        sv.cmd({"do": "wait", "id": tab, "seconds": 10})
        restarted = ask("started")
        t.ok("the background restarted in the same app process", isinstance(restarted, str) and len(restarted) == 36 and restarted != started, restarted)
        recovered = ask("read")
        t.ok("the restarted background decrypts with keys that are still non-extractable", recovered == expected, recovered)

        sv.cmd({"do": "close", "id": tab})
        sv.quit()
        sv.launch()
        for _ in range(60):
            if any(x["id"] == ext["id"] and x["loaded"] for x in sv.cmd({"do": "extensions"})["extensions"]): break
            time.sleep(0.25)
        tab = sv.cmd({"do": "ext-page", "id": ext["id"], "path": "page.html"})["id"]
        time.sleep(1)
        recovered = ask("read")
        t.ok("the keys also survive quitting and relaunching Search", recovered == expected, recovered)
        if os.environ.get("SEARCH_NORDPASS") == "1": nordpass(t)
    finally:
        sv.finish()
        for kind in ("WebKit", "Caches", "HTTPStorages"):
            shutil.rmtree(Path.home() / "Library" / kind / BUNDLE, ignore_errors=True)
        shutil.rmtree(work, ignore_errors=True)
    return t


if __name__ == "__main__":
    result = main()
    result.done()
    sys.exit(1 if result.failed else 0)
