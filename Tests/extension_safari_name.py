#!/usr/bin/env python3
"""Recall's website finding the Recall from the Chrome Web Store (idea 1159),
in a hidden probe. Needs the network: the real extension, the real site.

Build first (`./build.sh`), then `python3 Tests/extension_safari_name.py`.
Same harness as external_messaging.py: a copy of build/Search.app under a
bundle id of its own, in a world of its own, started hidden; all of it is
removed afterwards. Nobody signs in, and what is sent is a message Recall
doesn't know, which it answers all the same.

- the name Recall's Safari extension goes by reaches the store's on
  app.recall.it, and a name that is nearly it reaches nobody;
- not from another site, nor from a private tab Recall isn't let into, nor
  once Recall is turned off.
"""
import json
import shutil
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import external_messaging as em  # noqa: E402  (its probe copy and work folder)

sv = em.sv
sv.use("ext-safari-name")
STORE = "ldbooahljamnocpaahaidnmlgfklbben"
SAFARI = "com.wiki.recall.SafariExtension.Extension (25UGTC8NG3)"
SITE = "https://app.recall.it/"

ASK = """(function (key, id) {
  window.__r = window.__r || {};
  const keep = (v) => { window.__r[key] = v; };
  if (!window.browser || !browser.runtime) { keep({ none: true }); return 1; }
  Promise.resolve(browser.runtime.sendMessage(id, { type: "search-probe" }))
    .then((reply) => keep({ reply: reply === undefined ? null : reply }), (e) => keep({ error: String(e && e.message || e) }));
  return 1;
})(%s, %s)"""


def ask(tab, key, id, within=8):
    sv.ev(tab, ASK % (json.dumps(key), json.dumps(id)))
    until = time.time() + within
    while time.time() < until:
        got = sv.ev(tab, f"JSON.stringify((window.__r || {{}})[{json.dumps(key)}] || null)")
        if got and got != "null": return json.loads(got)
        time.sleep(0.2)
    return None


def heard(answer): return bool(answer and answer.get("reply"))


def recall(on=True, within=90):
    until = time.time() + within
    while time.time() < until:
        found = next((x for x in sv.cmd({"do": "extensions"})["extensions"] if x["id"] == STORE and x["loaded"] == on), None)
        if found: return found
        time.sleep(0.5)
    return None


def visit(private=False):
    if private: tab = sv.cmd({"do": "open", "url": SITE, "private": True})["id"]
    else: tab = sv.sp("open", url=SITE)["resultID"]
    for _ in range(60):
        if str(sv.ev(tab, "location.origin + document.readyState")).endswith("complete"): break
        time.sleep(0.5)
    time.sleep(1)
    return tab


def main():
    t = sv.T()
    sv.APP = em.probe_copy()
    try:
        sv.setup(sidebar=True)
        sv.launch()
        sv.cmd({"do": "ext-answer", "answer": "yes"})
        sv.cmd({"do": "ext-add", "id": STORE, "yes": True})
        t.ok("Recall installs from the Chrome Web Store", recall() is not None)
        time.sleep(3)
        site = visit()
        t.ok("its site loads", sv.ev(site, "location.origin") == SITE[:-1], sv.ev(site, "location.href"))
        own = ask(site, "own", STORE)
        t.ok("its own id reaches it", heard(own), own)
        named = ask(site, "safari", SAFARI)
        t.ok("its Safari name reaches it too, with the same answer", heard(named) and named == own, (named, own))
        near = ask(site, "near", SAFARI.lower())
        t.ok("a name that is nearly it reaches nobody", not heard(near), near)
        other = sv.page("other"); time.sleep(1)
        away = ask(other, "away", SAFARI)
        t.ok("nor does the name from another site", not heard(away), away)
        shy = visit(private=True)
        private = ask(shy, "private", SAFARI)
        t.ok("nor from a private tab Recall isn't let into", not heard(private), private)
        sv.cmd({"do": "ext-enable", "id": STORE, "on": False})
        recall(on=False, within=10)
        again = visit()
        off = ask(again, "off", SAFARI)
        t.ok("nor once Recall is off", not heard(off), off)
    finally:
        sv.finish()
        for kind in ("WebKit", "Caches", "HTTPStorages"):
            shutil.rmtree(Path.home() / "Library" / kind / em.BUNDLE, ignore_errors=True)
        shutil.rmtree(em.work, ignore_errors=True)
    return t


if __name__ == "__main__":
    t = main()
    t.done()
    sys.exit(1 if t.failed else 0)
