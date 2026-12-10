#!/usr/bin/env python3
"""Verify the on-disk background migration under one Keychain identity.

Build first (`./build.sh debug`), then `python3 Tests/extension_panel_migration.py`.
This checks package migration independently of replacing the signed app bundle.
"""
import json
from pathlib import Path
import sys

import extension_panel_sign_in as fixture


def exercise(folder, server, _site, website):
    sv = fixture.sv
    result = sv.T()
    sv.cmd({"do": "ext-folder", "path": str(folder), "yes": True})

    def loaded():
        return next((extension for extension in sv.cmd({"do": "extensions"})["extensions"]
                     if extension["name"] == fixture.NAME and extension["loaded"]), None)

    initial = fixture.wait_for(loaded, 25)
    assert initial
    server.extension = initial["id"]
    installed = Path(sv.SUPPORT) / "Extensions" / server.extension
    manifest = installed / "manifest.json"
    generated = ["search-shim.js", "search-background-entry.js"]
    previous = ["search-shim.js", "background.js"]

    def scripts():
        return json.loads(manifest.read_text())["background"]["scripts"]

    result.ok("the installed fixture starts with the guarded loader", scripts() == generated)
    sv.quit()
    payload = json.loads(manifest.read_text())
    payload["background"]["scripts"] = previous
    manifest.write_text(json.dumps(payload))
    sv.launch()
    assert fixture.wait_for(loaded, 20)
    result.ok("the app opens a package already prepared in the older layout", scripts() == previous)
    panel = sv.cmd({"do": "open", "url": website + "/panel"})["id"]
    state = fixture.panel_result(panel, 20)
    result.ok("the old prepared background writes a working session", state == "signed-in" and server.exchanges == 1, state)
    sv.cmd({"do": "close", "id": panel})
    sv.quit()

    # A new preparation revision invalidates this marker. The app binary,
    # Keychain records and the extension's saved data are unchanged.
    (installed / ".search-shim").unlink()
    sv.launch()
    assert fixture.wait_for(loaded, 20)
    result.ok("re-preparation migrates the older manifest to the guarded loader", scripts() == generated)
    panel = sv.cmd({"do": "open", "url": website + "/panel?restore"})["id"]
    state = fixture.panel_result(panel, 20)
    result.ok("the migrated module decrypts the previous session without another grant",
              state == "signed-in" and server.refreshes == 1 and server.exchanges == 1, state)
    return result


if __name__ == "__main__":
    sys.exit(fixture.main(check_flow=exercise))
