#!/usr/bin/env python3
"""An extension whose lists are bigger than WebKit takes blocks part of them,
where it blocked nothing, in a hidden probe, network-free (a local server on
127.0.0.1).

Build first (`./build.sh`), then `python3 Tests/extension_large_rulesets.py`.
It runs a copy of build/Search.app under a bundle id of its own, in a world
of its own with split_view.py's harness, started hidden; the copy, its
WebKit folders and the world are removed afterwards.

WebKit holds 150,000 rules for one extension, writes one for each site a
rule names, and refuses all of them past that. Surfshark's lists come to
640,000. The extension here has one rule for a script on the local server
and 160,000 made-up sites, and asks for the rulesets it already has each
time its worker starts, as Surfshark does. Checked:

- the script is stopped, and the page's other one runs;
- Settings says the extension blocks less than in Chrome;
- asking again for the rulesets already on is no error, and they stay on;
- a ruleset it turns on later fits beside them, and both apply;
- so does a dynamic rule;
- all of it holds after a relaunch.

Without the lists cut (ExtensionShims.fitRules), the script loads and
Settings says nothing.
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

sv.use("extension-large-rulesets")
BUNDLE = "com.officecommun.search.largerulesets"
NAME = "LargeLists"
BASE = f"http://127.0.0.1:{sv.srv.server_port}"
work = Path(tempfile.mkdtemp(prefix="search-large-rulesets-"))
SCRIPTS = ["ad", "later", "dynamic", "fine"]


def block(id, **condition):
    return {"id": id, "priority": 1, "action": {"type": "block"}, "condition": condition}


FILES = {
    "manifest.json": json.dumps({
        "manifest_version": 3, "name": NAME, "version": "1.0",
        "background": {"service_worker": "sw.js"},
        "permissions": ["declarativeNetRequest", "storage"],
        "declarative_net_request": {"rule_resources": [
            {"id": "ads", "enabled": True, "path": "ads.json"},
            {"id": "sites", "enabled": True, "path": "sites.json"},
            {"id": "region", "enabled": False, "path": "region.json"},
        ]},
    }),
    "ads.json": json.dumps([block(1, urlFilter="/ad.js")]),
    "sites.json": json.dumps([block(1, requestDomains=[f"h{n}.example" for n in range(160_000)])]),
    "region.json": json.dumps([block(1, urlFilter="/later.js"),
                               block(2, requestDomains=[f"r{n}.example" for n in range(1_000)])]),
    "sw.js": """
const dnr = chrome.declarativeNetRequest;
const same = () => dnr.updateEnabledRulesets({ enableRulesetIds: ["ads", "sites"], disableRulesetIds: ["ads", "sites"] });
same();
chrome.runtime.onMessage.addListener((m, s, reply) => {
  (async () => {
    if (m === "same") await same();
    if (m === "region") await dnr.updateEnabledRulesets({ enableRulesetIds: ["region"] });
    if (m === "dynamic") await dnr.updateDynamicRules({ addRules: [{ id: 7, priority: 1, action: { type: "block" }, condition: { urlFilter: "/dynamic.js" } }] });
    return { on: (await dnr.getEnabledRulesets()).sort() };
  })().then(reply, (e) => reply({ error: String(e && e.message || e) }));
  return true;
});
""",
    "page.html": "<!doctype html><title>page</title>",
}


class Pages(sv.H):
    """/scripts: a page that puts the name of each script that ran in its
    title. Nothing is kept, so each look asks for all of them again."""
    def do_GET(self):
        name = self.path.strip("/").removesuffix(".js")
        if self.path == "/scripts":
            body = "<!doctype html><title>ran:</title>" + "".join(f"<script src='/{n}.js'></script>" for n in SCRIPTS)
            kind = "text/html"
        elif name in SCRIPTS:
            body, kind = f"document.title += ' {name}';", "text/javascript"
        else:
            return super().do_GET()
        self.send_response(200)
        self.send_header("Content-Type", kind)
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body.encode())


sv.srv.RequestHandlerClass = Pages


def probe_copy():
    """build/Search.app under a bundle id of its own, signed ad hoc."""
    app = work / "Search.app"
    shutil.copytree(Path(sv.ROOT, "build", "Search.app"), app, symlinks=True)
    subprocess.run(["/usr/libexec/PlistBuddy", "-c", f"Set :CFBundleIdentifier {BUNDLE}", str(app / "Contents/Info.plist")], check=True)
    (app / "Contents/embedded.provisionprofile").unlink(missing_ok=True)
    subprocess.run(["codesign", "-f", "-s", "-", "--entitlements", str(Path(sv.ROOT, "Search.entitlements")), "--deep", str(app)],
                   check=True, capture_output=True)
    return str(app)


def loaded(within=60):
    """The extension once it runs; its lists are read and cut first."""
    end = time.time() + within
    while time.time() < end:
        ext = next((e for e in sv.cmd({"do": "extensions"})["extensions"] if e["name"] == NAME and e["loaded"]), None)
        if ext:
            return ext
        time.sleep(0.5)
    return None


def ran():
    """Which of the page's scripts ran, in a tab opened now and closed."""
    before = {t["id"] for t in sv.cmd({"do": "tabs"})["tabs"]}
    sv.cmd({"do": "open", "url": f"{BASE}/scripts"})
    title = ""
    for _ in range(40):
        time.sleep(0.25)
        tab = next((t for t in sv.cmd({"do": "tabs"})["tabs"] if t["id"] not in before), None)
        # Its last script always runs: the page is done once it has.
        if tab and tab["title"].endswith("fine"):
            title = tab["title"]
            break
    for tab in sv.cmd({"do": "tabs"})["tabs"]:
        if tab["id"] not in before:
            sv.cmd({"do": "close", "id": tab["id"]})
    return title.split()[1:]


def settles(expected, within=90):
    """Looks until the page runs these scripts: WebKit compiles the rules
    for some seconds before they apply."""
    end = time.time() + within
    got = ran()
    while got != expected and time.time() < end:
        time.sleep(1)
        got = ran()
    return got


def ask(page, message, within=90):
    """The worker's answer to a message from the extension's page."""
    sv.ev(page, "window.__o = null; chrome.runtime.sendMessage(%s).then((r) => window.__o = JSON.stringify(r ?? null),"
                " (e) => window.__o = JSON.stringify({ error: String(e) })); 1" % json.dumps(message))
    end = time.time() + within
    while time.time() < end:
        got = sv.ev(page, "window.__o")
        if isinstance(got, str):
            return json.loads(got) or {}
        time.sleep(0.25)
    return {}


def opened(ext):
    page = sv.cmd({"do": "ext-page", "id": ext["id"], "path": "page.html"})["id"]
    sv.cmd({"do": "wait", "id": page, "seconds": 10})
    time.sleep(0.5)
    return page


def main():
    t = sv.T()
    folder = work / "ext"
    folder.mkdir()
    for name, body in FILES.items():
        (folder / name).write_text(body)
    sv.APP = probe_copy()
    try:
        sv.setup()
        sv.launch()
        got = ran()
        t.ok("before the extension, every script runs", got == SCRIPTS, got)
        sv.cmd({"do": "ext-folder", "path": str(folder), "yes": True})
        ext = loaded()
        t.ok("the extension loads", ext is not None)
        if not ext:
            return t
        got = settles(["later", "dynamic", "fine"])
        t.ok("the script its list names is stopped, the others run", got == ["later", "dynamic", "fine"], got)
        t.ok("Settings says it blocks less than in Chrome", "Blocks less than in Chrome" in ext["cantDo"], ext["cantDo"])
        print(f"       {ext['cantDo']}")

        page = opened(ext)
        got = ask(page, "same")
        t.ok("asking for the rulesets already on is no error, and they stay on", got.get("on") == ["ads", "sites"], got)
        got = ask(page, "region")
        t.ok("a ruleset turned on later fits beside them", got.get("on") == ["ads", "region", "sites"], got)
        got = settles(["dynamic", "fine"])
        t.ok("… and applies with the first", got == ["dynamic", "fine"], got)
        got = ask(page, "dynamic")
        t.ok("a dynamic rule goes in", got.get("on") == ["ads", "region", "sites"], got)
        got = settles(["fine"])
        t.ok("… and applies", got == ["fine"], got)

        sv.quit()
        sv.launch()
        ext = loaded()
        t.ok("after a relaunch the extension loads", ext is not None)
        got = settles(["fine"])
        t.ok("… and blocks as it did", got == ["fine"], got)
        t.ok("… and Settings still says so", bool(ext) and "Blocks less than in Chrome" in ext["cantDo"], ext)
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
