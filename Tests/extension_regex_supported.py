#!/usr/bin/env python3
"""isRegexSupported answers for a pattern as the rule will be carried, split
where it has to be — in a hidden probe.

Build first (`./build.sh`), then `python3 Tests/extension_regex_supported.py`.
Same harness as extension_dnr_shapes.py: a copy of build/Search.app under a
bundle id of its own, in a world of its own, started hidden; the copy, its
WebKit folders and the world are removed afterwards.

uBlock Origin Lite asks isRegexSupported of every regex rule and adds only
those it is told are supported. WebKit refuses `|`, so a pattern with a
choice was refused there and never added, though `spread` would have split
it into rules WebKit takes: about half of uBOL's regex rules were lost. A
local extension doing what uBOL does checks:

- a pattern with a choice, `(one|two)`, and one with `(?:pop|under)`, are
  supported, are added, and block the scripts they name;
- a script beside them that neither names still runs;
- a pattern WebKit can't take even split (`\\b`), and one with more choices
  than a rule is split into, are still refused.
"""
import json
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("sec-regex-supported")
BUNDLE = "com.officecommun.search.regexsupported"
work = Path(tempfile.mkdtemp(prefix="search-regex-supported-"))
PORT = sv.srv.server_port
BASE = f"http://127.0.0.1:{PORT}"

MANY = "|".join(f"c{n}" for n in range(40))
FILES = {
    "manifest.json": json.dumps({
        "manifest_version": 3, "name": "RegexLike", "version": "1.0",
        "permissions": ["declarativeNetRequest", "storage"],
        "host_permissions": ["<all_urls>"],
        "background": {"service_worker": "sw.js"},
    }),
    "sw.js": """
// As uBlock Origin Lite does: ask first, add only what is supported.
const dnr = chrome.declarativeNetRequest;
const rules = [
  { id: 1, priority: 1, action: { type: 'block' },
    condition: { regexFilter: '\\\\/ad-(one|two)\\\\.js$', resourceTypes: ['script'] } },
  { id: 2, priority: 1, action: { type: 'block' },
    condition: { regexFilter: '\\\\/(?:pop|under)\\\\.js$', resourceTypes: ['script'] } },
  { id: 3, priority: 1, action: { type: 'block' },
    condition: { regexFilter: '\\\\/edge\\\\b', resourceTypes: ['script'] } },
  { id: 4, priority: 1, action: { type: 'block' },
    condition: { regexFilter: '\\\\/many-(MANY)\\\\.js$', resourceTypes: ['script'] } },
];
(async () => {
  const answers = {};
  for (const r of rules) answers[r.id] = (await dnr.isRegexSupported({ regex: r.condition.regexFilter, isCaseSensitive: false })).isSupported;
  const old = await dnr.getDynamicRules();
  await dnr.updateDynamicRules({ removeRuleIds: old.map((r) => r.id), addRules: rules.filter((r) => answers[r.id]) });
  await chrome.storage.session.set({ ready: true, answers });
})().catch((e) => chrome.storage.session.set({ ready: String(e && e.message || e) }));
""".replace("MANY", MANY),
    "page.html": "<!doctype html><title>page</title>",
}

# Each page loads one script; a script that runs puts "ran" in the title.
SCRIPTS = ["ad-one.js", "ad-two.js", "ad-three.js", "pop.js", "under.js"]


class Pages(sv.H):
    def do_GET(self):
        name = self.path.lstrip("/").split("?")[0]
        if name in SCRIPTS:
            body, kind = b"document.title = 'ran';", "text/javascript"
        elif name.startswith("page-") and name[5:] in SCRIPTS:
            body, kind = f"<!doctype html><title>quiet</title><script src='/{name[5:]}'></script>".encode(), "text/html"
        else:
            return super().do_GET()
        self.send_response(200)
        self.send_header("Content-Type", kind)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)


sv.srv.RequestHandlerClass = Pages


def probe_copy():
    app = work / "Search.app"
    shutil.copytree(Path(sv.ROOT, "build", "Search.app"), app, symlinks=True)
    subprocess.run(["/usr/libexec/PlistBuddy", "-c", f"Set :CFBundleIdentifier {BUNDLE}", str(app / "Contents/Info.plist")], check=True)
    (app / "Contents/embedded.provisionprofile").unlink(missing_ok=True)
    subprocess.run(["codesign", "-f", "-s", "-", "--entitlements", str(Path(sv.ROOT, "Search.entitlements")), "--deep", str(app)],
                   check=True, capture_output=True)
    return str(app)


def look(url, within=8):
    """A bench tab at url → the tab it settled on, then closed."""
    before = {t["id"] for t in sv.cmd({"do": "tabs"})["tabs"]}
    sv.cmd({"do": "open", "url": url})
    end = time.time() + within
    tab = None
    while time.time() < end:
        tabs = [t for t in sv.cmd({"do": "tabs"})["tabs"] if t["id"] not in before]
        tab = tabs[-1] if tabs else None
        if tab and not tab["loading"] and (tab["title"] or time.time() > end - 4):
            break
        time.sleep(0.25)
    if tab:
        try:
            sv.cmd({"do": "close", "id": tab["id"]})
        except RuntimeError:
            pass
    return tab


def wait_for(name, within=30):
    end = time.time() + within
    while time.time() < end:
        ext = next((x for x in sv.cmd({"do": "extensions"})["extensions"] if x["name"] == name and x["loaded"]), None)
        if ext:
            return ext
        time.sleep(0.25)
    return None


def read(page, js, within=10):
    """A promise's value in one of the extension's pages, as JSON."""
    end = time.time() + within
    while time.time() < end:
        try:
            if sv.ev(page, "typeof chrome !== 'undefined' && !!(chrome.storage && chrome.storage.local)"):
                break
        except RuntimeError:
            pass
        time.sleep(0.25)
    sv.ev(page, "window.__o = null; Promise.resolve(" + js + ").then((v) => window.__o = JSON.stringify(v ?? null),"
                " (e) => window.__o = JSON.stringify({ error: String(e && e.message || e) })); 1")
    while time.time() < end:
        got = sv.ev(page, "window.__o")
        if isinstance(got, str):
            return json.loads(got)
        time.sleep(0.25)
    return None


def main():
    t = sv.T()
    sv.APP = probe_copy()
    try:
        sv.setup()
        sv.launch()
        folder = work / "regex"
        folder.mkdir()
        for name, body in FILES.items():
            (folder / name).write_text(body)
        sv.cmd({"do": "ext-folder", "path": str(folder), "yes": True})
        ext = wait_for("RegexLike")
        t.ok("the extension loads", ext is not None)
        if not ext:
            return t
        page = sv.cmd({"do": "ext-page", "id": ext["id"], "path": "page.html"})["id"]
        state = None
        for _ in range(60):
            state = read(page, "chrome.storage.session.get(['ready', 'answers'])")
            if state and state.get("ready") is not None:
                break
            time.sleep(0.25)
        t.ok("its rules go in", state and state.get("ready") is True, state)
        answers = (state or {}).get("answers") or {}
        print(f"       isRegexSupported: {answers}")
        t.ok("a pattern with a choice is supported", answers.get("1") is True, answers)
        t.ok("a pattern with (?:a|b) is supported", answers.get("2") is True, answers)
        t.ok("a pattern with \\b is still refused", answers.get("3") is False, answers)
        t.ok("a pattern with more choices than a split holds is still refused", answers.get("4") is False, answers)
        rules = read(page, "chrome.declarativeNetRequest.getDynamicRules()") or []
        t.ok("the extension sees its own rules, not the pieces", sorted(r["id"] for r in rules) == [1, 2], [r["id"] for r in rules])
        sv.cmd({"do": "close", "id": page})
        time.sleep(1)

        for name in ["ad-one.js", "ad-two.js", "pop.js", "under.js"]:
            tab = look(f"{BASE}/page-{name}")
            t.ok(f"{name} is blocked", tab and tab["title"] == "quiet", tab)
        tab = look(f"{BASE}/page-ad-three.js")
        t.ok("ad-three.js, which no rule names, still runs", tab and tab["title"] == "ran", tab)
    finally:
        sv.finish()
        for kind in ("WebKit", "Caches", "HTTPStorages"):
            shutil.rmtree(Path.home() / "Library" / kind / BUNDLE, ignore_errors=True)
        shutil.rmtree(work, ignore_errors=True)
    return t


if __name__ == "__main__":
    t = main()
    t.done()
    sys.exit(1 if t.failed else 0)
