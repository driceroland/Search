#!/usr/bin/env python3
"""Serve a synthetic session for a stock, release-signed Search upgrade.

Run on an isolated Mac or VM using its normal Search profile. This helper
never launches, edits, or signs an app. Leave it running across the upgrade.
"""
import argparse
import json
import re
import secrets
import tempfile
from http.server import ThreadingHTTPServer
from pathlib import Path
from urllib.parse import urlsplit

import extension_panel_sign_in as fixture


class UpgradeProvider(fixture.Provider):
    def do_OPTIONS(self):
        if self.path == "/register":
            self.token_reply(204)
        else:
            super().do_OPTIONS()

    def do_POST(self):
        if self.path != "/register":
            super().do_POST()
            return
        # This is only the routing ID for a local synthetic fixture. Some
        # WebKit versions omit Origin on an extension's granted requests.
        if self.headers.get("Content-Length") != "32":
            self.token_reply(400)
            return
        body = self.rfile.read(32)
        if not re.fullmatch(rb"[a-p]{32}", body):
            self.token_reply(400)
            return
        extension = body.decode("ascii")
        if self.server.extension not in (None, extension):
            self.token_reply(403)
            return
        self.server.extension = extension
        self.token_reply(200, "{}")

    def do_GET(self):
        path = urlsplit(self.path).path
        if path == "/status":
            counters = ("extension", "authorizations", "exchanges", "refreshes", "account_reads",
                        "ungranted_requests", "redirect_requests", "credentialed_requests")
            self.send(200, json.dumps({key: getattr(self.server, key) for key in counters}, indent=2),
                      Content_Type="application/json")
        elif path == "/panel" and self.server.extension is None:
            self.send(409, "Open the installed extension's Options page first.")
        else:
            super().do_GET()


SEED_PAGE = """<!doctype html><meta charset="utf-8"><title>Signed upgrade fixture</title>
<h1>Signed upgrade fixture</h1>
<button id="seed" disabled>Save a synthetic session</button>
<button id="verify" disabled>Verify the existing session</button>
<p id="status" role="status">Registering the extension…</p>
<script src="seed.js"></script>
"""

SEED_SCRIPT = fixture.VAULT + """
const statusLine = document.querySelector("#status");
const seed = document.querySelector("#seed");
const verify = document.querySelector("#verify");
const refresh = __REFRESH__;
(async () => {
  const registered = await fetch(__SITE__ + "/register", {
    method: "POST", credentials: "omit", body: chrome.runtime.id,
  });
  if (!registered.ok) throw new Error("Extension registration failed");
  const { sealed } = await chrome.storage.local.get("sealed");
  statusLine.textContent = sealed ? "Verify the saved session without writing a key." :
    "No saved session. Seed it for the upgrade, or close this page for fresh sign-in.";
  seed.disabled = Boolean(sealed);
  verify.disabled = !sealed;
})().catch(error => { statusLine.textContent = String(error); });
seed.onclick = async () => {
  seed.disabled = true;
  try {
    await save(refresh);
    statusLine.textContent = "Synthetic session saved. Quit and reopen this build to verify it before upgrading.";
    verify.disabled = false;
  } catch (error) {
    statusLine.textContent = "Session not saved: " + error.name;
    seed.disabled = false;
  }
};
verify.onclick = async () => {
  verify.disabled = true;
  try {
    if (await decryptRefresh() !== refresh) throw new Error("wrong refresh value");
    statusLine.textContent = "Session verified: decryption succeeded and key export was denied.";
  } catch (error) {
    statusLine.textContent = "Session not verified: " + error.name;
  } finally {
    verify.disabled = false;
  }
};
"""


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--delay", type=int, choices=(0, 36), default=0)
    args = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix="search-signed-upgrade-") as temporary, \
         ThreadingHTTPServer(("127.0.0.1", 0), UpgradeProvider) as server:
        server.extension = None
        server.delay = args.delay
        server.authorizations = server.exchanges = server.refreshes = server.account_reads = 0
        server.ungranted_requests = server.redirect_requests = server.credentialed_requests = 0
        fixture.REFRESH = secrets.token_urlsafe(32)
        folder = Path(temporary, "fixture")
        site = f"http://127.0.0.1:{server.server_port}"
        website = f"http://localhost:{server.server_port}"
        fixture.write_fixture(folder, site, website)
        manifest = folder / "manifest.json"
        package = json.loads(manifest.read_text())
        package["options_ui"] = {"page": "seed.html", "open_in_tab": True}
        manifest.write_text(json.dumps(package))
        (folder / "seed.html").write_text(SEED_PAGE)
        (folder / "seed.js").write_text(SEED_SCRIPT.replace("__SITE__", json.dumps(site))
                                                  .replace("__REFRESH__", json.dumps(fixture.REFRESH)))
        print(f"Load unpacked: {folder}", flush=True)
        print("Open the extension's Options page to register it. For the seeded lane, select Save a synthetic session,"
              " then reopen the baseline and select Verify the existing session.", flush=True)
        print(f"After the upgrade: {website}/panel?restore", flush=True)
        print(f"Fresh sign-in: {website}/panel", flush=True)
        print(f"Counts (no secrets): {website}/status", flush=True)
        try:
            server.serve_forever()
        except KeyboardInterrupt:
            pass


if __name__ == "__main__":
    main()
