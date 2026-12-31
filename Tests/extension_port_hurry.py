#!/usr/bin/env python3
"""An extension that opens its port again the moment it closes doesn't take
the Mac with it when its worker can't answer (#2825). In a hidden probe.

Build first (`./build.sh`), then `python3 Tests/extension_port_hurry.py`
(about a minute). Local pages and local extensions only.

React Developer Tools' script opens a port on every page and, when it
closes, another at once. With its worker unable to start, a page went round
some 10,000 times a second, each time through Search's main thread. Here the
same script, counting, against three workers:
- one that doesn't parse, and one that closes every port: a few connections
  in ten seconds, Search's own process at rest;
- one that answers: a single connection, heard at once.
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

sv.use("ext-port-hurry")
work = Path(tempfile.mkdtemp(prefix="search-port-hurry-"))
SECONDS = 10

SCRIPT = """
let n = 0;
const said = document.documentElement.dataset;
const connectPort = () => {
  said.n = ++n;
  const port = chrome.runtime.connect({ name: 'proxy' });
  port.onMessage.addListener((m) => { said.heard = m; });
  port.onDisconnect.addListener(connectPort);
};
connectPort();
"""
WORKERS = {
    "broken": ";)) this does not parse ((",
    "closing": "chrome.runtime.onConnect.addListener((port) => port.disconnect());",
    "answering": "chrome.runtime.onConnect.addListener((port) => port.postMessage('hi'));",
}


def ours(name):
    return next((x for x in sv.cmd({"do": "extensions"})["extensions"] if x["name"] == name), None)


def cpu():
    """Seconds of processor Search's own process has used."""
    out = subprocess.run(["ps", "-o", "time=", "-p", sv.pids()[0]], capture_output=True, text=True).stdout.strip()
    total = 0.0
    for part in out.replace("-", ":").split(":"):
        total = total * 60 + float(part)
    return total


def main():
    t = sv.T()
    try:
        sv.setup()
        sv.launch()
        for name, worker in WORKERS.items():
            folder = work / name
            folder.mkdir()
            (folder / "manifest.json").write_text(json.dumps({
                "manifest_version": 3, "name": name, "version": "1.0",
                "background": {"service_worker": "sw.js"},
                "content_scripts": [{"matches": ["<all_urls>"], "js": ["page.js"], "run_at": "document_start"}],
            }))
            (folder / "page.js").write_text(SCRIPT)
            (folder / "sw.js").write_text(worker)
            sv.cmd({"do": "ext-folder", "path": str(folder), "yes": True})
            end = time.time() + 20
            while time.time() < end and not (ours(name) or {}).get("loaded"):
                time.sleep(0.25)
            time.sleep(2)
            page = sv.cmd({"do": "open", "url": f"{sv.BASE}/{name}"})["id"]
            time.sleep(1)
            before = cpu()
            time.sleep(SECONDS)
            used = (cpu() - before) / SECONDS
            count = int(sv.ev(page, "document.documentElement.dataset.n") or 0)
            if name == "answering":
                t.ok("a worker that answers is connected to once, and heard", count == 1
                     and sv.ev(page, "document.documentElement.dataset.heard") == "hi", count)
            else:
                t.ok(f"a {name} worker is still tried, a few times only", 2 <= count <= 20, count)
                t.ok("Search itself stays at rest", used < 0.3, f"{used:.0%}")
            sv.cmd({"do": "close", "id": page})
            sv.cmd({"do": "ext-remove", "id": ours(name)["id"]})
            time.sleep(0.5)
    finally:
        sv.finish()
        shutil.rmtree(work, ignore_errors=True)
    return t


if __name__ == "__main__":
    t = main()
    t.done()
    sys.exit(1 if t.failed else 0)
