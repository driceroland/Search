#!/usr/bin/env python3
"""Compare a signed-in Markdown link in packaged Search with its raw view.

After ./build.sh debug, run python3 -B Tests/remote_markdown.py. Optionally
pass --control-app /path/to/upstream/Search.app to capture the same navigation
with the setting on in an unmodified build. Uses hidden, disposable profiles.
"""
import argparse
import json
import os
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

import local_markdown as md
import split_view as sv

PATH = "/api/sessions/example/outputs/survey.md?revision=2"


class Survey(BaseHTTPRequestHandler):
    def do_GET(self):
        body = b""
        if self.path == "/survey":
            self.send_response(302)
            self.send_header("Set-Cookie", "survey=fixture; Path=/; HttpOnly; SameSite=Lax")
            self.send_header("Location", PATH)
        elif self.path == PATH:
            signed_in = "survey=fixture" in self.headers.get("Cookie", "").split("; ")
            self.server.statuses.append(200 if signed_in else 401)
            self.send_response(self.server.statuses[-1])
            self.send_header("Content-Type", "text/plain; charset=utf-8")
            body = md.SOURCE.encode() if signed_in else b"Sign in to read the survey."
        else:
            self.send_response(404)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *_args):
        pass


def run(server, control):
    base = f"http://127.0.0.1:{server.server_port}"
    server.statuses = []
    sv.use(f"markdown-ui-remote-{os.getpid()}")
    sv.setup(**({"markdown.local": True} if control else {}))
    sv.launch()
    try:
        md.appearance("light", 960)
        sv.sp("open", url=base + PATH)
        page = md.mounted("page", lambda p: "Sign in to read" in p.get("text", ""))
        md.check("signed-out response stays readable", page.get("text", "").strip() == "Sign in to read the survey.")

        tab = sv.sp("open", url=base + "/survey")["resultID"]
        formatted = not control
        page = md.mounted("page", lambda p: "Alder" in p.get("text", "") and bool(p.get("table")) == formatted)
        md.check("signed-in response has expected layout",
                 (page.get("heading"), page.get("table")) == ((md.TITLE, 4) if formatted else ("", 0)))
        state = md.probe("state")
        md.check("redirect keeps the final URL including its query", state["address"] == base + PATH)
        md.check("web preview has no local document or Markdown Save As command",
                 not state["document"] and not md.probe("file-menu")["available"])
        # The DOM is ready before the tab strip finishes crossfading its title.
        time.sleep(0.5)
        md.screenshot("upstream" if control else "preview")
        if not control:
            md.appearance("dark", 700)
            md.screenshot("preview-narrow-dark")
            md.check("narrow preview fits the viewport",
                     (narrow := md.probe("page"))["scrollWidth"] == narrow["viewport"] and narrow["width"] > 0)
            md.probe("setting", enabled=False)
            md.bench("devmode", id=tab, reload=True)
            raw = md.mounted("page", lambda p: p.get("text", "").startswith("# " + md.TITLE))
            md.check("turn off and reload shows the same Markdown as source",
                     raw.get("table") == 0 and raw.get("text", "").startswith("# " + md.TITLE))
        md.check("one GET per navigation; none to render the document",
                 server.statuses == ([401, 200] if control else [401, 200, 200]), statuses=server.statuses)
    finally:
        sv.finish()


if __name__ == "__main__":
    args = argparse.ArgumentParser(description=__doc__)
    args.add_argument("--control-app", type=Path)
    args = args.parse_args()
    md.run_dir = sv.ROOT / ".build" / "RemoteMarkdown" / f"{time.strftime('%Y%m%d-%H%M%S')}-{os.getpid()}"
    md.run_dir.mkdir(parents=True)
    with ThreadingHTTPServer(("127.0.0.1", 0), Survey) as server:
        threading.Thread(target=server.serve_forever, daemon=True).start()
        run(server, control=False)
        if args.control_app:
            sv.APP = str(args.control_app.resolve(strict=True))
            run(server, control=True)
        server.shutdown()
    md.inspect_screenshots()
    (md.run_dir / "results.json").write_text(json.dumps({"checks": md.checks, "captures": md.shots}, indent=2))
    print(f"{sum(c['pass'] for c in md.checks)}/{len(md.checks)} passed; {md.run_dir}")
    raise SystemExit(0 if all(c["pass"] for c in md.checks) else 1)
