#!/usr/bin/env python3
"""Scrolling, page loads and memory: Search's window against a bare WKWebView.

Build first (`./build.sh`), then

    lockf -t 900 /private/tmp/claude-501/search-probe.lock python3 Tests/scroll_perf.py scroll [--rounds 3] [--out FILE]
    ... python3 Tests/scroll_perf.py load [--rounds 3] [--out FILE]
    ... python3 Tests/scroll_perf.py census

PERF_APP=/path/to/Search.app measures another build (a copy kept for before/after).

A hidden probe (SEARCH_PROBE world "scroll-perf-<checkout>"); its window is
staged far off every screen by the bench's `scrollframes` (as foldframes
stages it), so Core Animation and WebKit draw at the display's pace and
nothing shows. Each case flings the page in front up and down (a trackpad's
phases and glide, one event a display frame), then does the same in a bare
WKWebView in a borderless window beside it, interleaved, while the CPU of the
app and each WebKit process is read (rsample). Media are muted; nothing here
makes, shows or brings forward a window. What it can't time is the window
server putting the window on a screen (blur behind it, rounded clips): a
window on no screen is composited onto none — `census` counts those.
"""
import json
import os
import statistics
import subprocess
import sys
import threading
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402
import perf_tools  # noqa: E402

sv.use("scroll-perf")
if os.environ.get("PERF_APP"):
    sv.APP = os.environ["PERF_APP"]

# Long pages: a local article (deterministic), and real ones read only.
LOCAL = "http://127.0.0.1:{port}/article"
SITES = ["https://en.wikipedia.org/wiki/History_of_the_Internet",
         "https://www.theverge.com/",
         "https://github.com/apple/swift"]
LOAD_SITES = ["https://www.youtube.com/", "https://www.amazon.com/s?k=usb+c+cable", "https://www.nytimes.com/",
              "https://www.theverge.com/", "https://en.wikipedia.org/wiki/History_of_the_Internet",
              "https://www.reddit.com/r/macapps/"]


CASES = [("sidebar + card (default)", {}),
         ("card off", {"cards": False}),
         ("glass + card", {"glass": True}),
         ("glass, card off", {"glass": True, "cards": False}),
         ("tabs on top", {"sidebar": False}),
         ("sidebar folded", {"folded": True}),
         ("120 Hz always", {"pages120": "always"}),
         ("blocker off", {"shield": False})]
BASE = {"cards": True, "glass": False, "sidebar": True, "folded": False, "pages120": "never", "shield": True}


def serve():
    from http.server import ThreadingHTTPServer, BaseHTTPRequestHandler

    class H(BaseHTTPRequestHandler):
        def do_GET(self):
            if self.path == "/plain":
                body = ("<!doctype html><title>plain</title><style>body{margin:0}</style>" + "".join(
                    f"<p style='font:16px sans-serif;margin:0;padding:10px'>line {i}</p>" for i in range(3000))).encode()
                self.send_response(200); self.send_header("Content-Type", "text/html"); self.send_header("Content-Length", str(len(body)))
                self.end_headers(); self.wfile.write(body)
                return
            paras = "".join(f"<h2>Part {i}</h2><p>" + ("Lorem ipsum dolor sit amet, consectetur adipiscing elit. " * 18)
                            + f"</p><div style='height:180px;background:linear-gradient(#{i*37%255:02x}88aa,#fff);border-radius:12px'></div>"
                            for i in range(160))
            body = (f"<!doctype html><meta charset=utf-8><title>article</title><style>body{{font:17px Georgia;max-width:720px;margin:40px auto}}"
                    f"header{{position:sticky;top:0;background:#fff;padding:8px;box-shadow:0 2px 6px #0002}}</style>"
                    f"<header>Sticky header</header>{paras}").encode()
            self.send_response(200); self.send_header("Content-Type", "text/html"); self.send_header("Content-Length", str(len(body)))
            self.end_headers(); self.wfile.write(body)

        def log_message(self, *a):
            pass
    srv = ThreadingHTTPServer(("127.0.0.1", 0), H)
    threading.Thread(target=srv.serve_forever, daemon=True).start()
    return srv.server_port


def app_pid():
    p = sv.pids()
    return int(p[0]) if p else None


def sampled(pid, secs, fn):
    """fn() run while rsample reads every process of the app for secs."""
    out = {}
    t = threading.Thread(target=lambda: out.update(perf_tools.sample(pid, secs)))
    t.start()
    r = fn()
    t.join()
    return r, out


def cpu_by_kind(sample, bare_pid, tab_pid, app):
    kinds = {}
    for p in sample.get("procs", []):
        if p["pid"] == app:
            k = "app"
        elif p["pid"] == bare_pid:
            k = "web(bare)"
        elif p["pid"] == tab_pid:
            k = "web"
        else:
            k = p["name"].replace("com.apple.WebKit.", "")
        kinds[k] = kinds.get(k, 0) + p["cpu_ms"]
    return {k: round(v) for k, v in kinds.items()}


def start(**prefs):
    sv.setup(**prefs)
    sv.launch()
    pid = app_pid()
    assert pid, "no probe"
    return pid


def scroll_case(pid, bare, url, extra=None):
    req = {"do": "scrollframes", "action": "scroll", "bare": bare, "flings": 6}
    r, s = sampled(pid, 4.6, lambda: sv.cmd(req))
    return r, s


def scroll(rounds, out):
    port = serve()
    urls = [f"http://127.0.0.1:{port}/plain", LOCAL.format(port=port)] + SITES
    pid = start()
    rows = []
    try:
        for url in urls:
            sv.cmd({"do": "ui", **BASE})
            sv.cmd({"do": "scrollframes", "action": "load", "url": url})
            time.sleep(1)
            sv.cmd({"do": "scrollframes", "action": "bare", "url": url})
            time.sleep(4)
            for rnd in range(rounds):
                for name, change in CASES:
                    sv.cmd({"do": "ui", **BASE, **change})
                    time.sleep(1.5)
                    for bare in ([False, True] if rnd % 2 == 0 else [True, False]):
                        if bare and name != CASES[0][0]:
                            continue  # the bare view doesn't change with Search's settings
                        r, s = sampled(pid, 4.4, lambda: sv.cmd({"do": "scrollframes", "action": "scroll", "bare": bare, "flings": 6}))
                        row = {"url": url, "case": "bare WKWebView" if bare else name, "round": rnd, **r,
                               "cpu": cpu_by_kind(s, r.get("webPid") if bare else None, None if bare else r.get("webPid"), pid)}
                        rows.append(row)
                        out.write(json.dumps(row) + "\n"); out.flush()
                        pg = r.get("page", {})
                        print(f"{url[:34]:34} {row['case']:24} ui moves/s {r.get('movesPerSec'):5} p95 {r.get('p95'):5} long {r.get('long'):3} | "
                              f"page frames {pg.get('moves')} p95 {pg.get('p95')} long {pg.get('long')} | main busy {r.get('busyMs')} "
                              f"longest {r.get('longestPass')} churn {r.get('churn')} | cpu {row['cpu']}", flush=True)
    finally:
        sv.finish()
    return rows


def load(rounds, out):
    pid = start()
    rows = []
    try:
        sv.cmd({"do": "scrollframes", "action": "bare", "url": "about:blank"})
        for rnd in range(rounds):
            for url in LOAD_SITES:
                for bare in ([False, True] if rnd % 2 == 0 else [True, False]):
                    r = sv.cmd({"do": "scrollframes", "action": "load", "url": url, "bare": bare, "limit": 25})
                    row = {"url": url, "bare": bare, "round": rnd, **r}
                    rows.append(row)
                    out.write(json.dumps(row) + "\n"); out.flush()
                    print(f"{url[:45]:45} {'bare  ' if bare else 'search'} wall {r.get('wallMs')} load {round(r.get('load', 0))} "
                          f"fcp {round(r.get('fcp', 0))} ttfb {round(r.get('ttfb', 0))} res {r.get('res')}", flush=True)
                    for b in [True, False]:
                        sv.cmd({"do": "scrollframes", "action": "load", "url": "about:blank", "bare": b, "limit": 3})
    finally:
        sv.finish()
    return rows


MEM_SITES = ["https://www.youtube.com/", "https://www.amazon.com/s?k=usb+c+cable", "https://www.nytimes.com/",
             "https://www.theverge.com/", "https://en.wikipedia.org/wiki/History_of_the_Internet"]


def footprint(pid):
    procs = perf_tools.sample(pid, 0.1).get("procs", [])
    return round(sum(p["mb"] for p in procs), 1), len(procs), {f'{p["name"]}:{p["pid"]}': p["mb"] for p in procs}


def mem(rounds, out, settle=40):
    """All five sites open: Search's processes together, and a bare WKWebView app's."""
    sites = Path("/private/tmp/claude-501/scroll-perf-sites.txt")
    sites.write_text("\n".join(MEM_SITES) + "\n")
    for rnd in range(rounds):
        for who in (["search", "bare"] if rnd % 2 == 0 else ["bare", "search"]):
            if who == "search":
                pid = start()
                try:
                    for url in MEM_SITES:
                        tab = sv.cmd({"do": "open", "url": "about:blank"})
                        tid = tab.get("id") or tab.get("tab")
                        sv.cmd({"do": "mute", "id": tid})
                        sv.cmd({"do": "go", "id": tid, "url": url})
                    time.sleep(settle)
                    total, n, each = footprint(pid)
                finally:
                    sv.finish()
            else:
                app = perf_tools.plainweb_app()
                before = set(subprocess.run(["pgrep", "-x", "plainweb"], capture_output=True, text=True).stdout.split())
                subprocess.run(["open", "-n", "-g", "-j", app, "--args", str(sites)])
                time.sleep(2)
                pids = set(subprocess.run(["pgrep", "-x", "plainweb"], capture_output=True, text=True).stdout.split()) - before
                pid = int(pids.pop())
                time.sleep(settle - 2)
                total, n, each = footprint(pid)
                subprocess.run(["kill", str(pid)])
            row = {"round": rnd, "who": who, "mb": total, "procs": n, "each": each}
            out.write(json.dumps(row) + "\n"); out.flush()
            print(f"{who:6} round {rnd}: {total} MB in {n} processes  {each}", flush=True)
            time.sleep(3)


def census():
    port = serve()
    pid = start()
    try:
        sv.cmd({"do": "scrollframes", "action": "load", "url": LOCAL.format(port=port)})
        for name, change in [("card on", {"cards": True, "glass": False}), ("card off", {"cards": False, "glass": False}),
                             ("glass+card", {"cards": True, "glass": True}), ("glass, card off", {"cards": False, "glass": True})]:
            sv.cmd({"do": "ui", **change}); time.sleep(1)
            c = sv.cmd({"do": "scrollframes", "action": "census"})
            print(name, json.dumps({k: c.get(k) for k in ["layers", "shown", "masks", "shadows", "filters", "roundedClips", "big", "clearBig", "kinds", "apart"]}))
    finally:
        sv.finish()


if __name__ == "__main__":
    what = sys.argv[1] if len(sys.argv) > 1 else "scroll"
    rounds = int(sys.argv[sys.argv.index("--rounds") + 1]) if "--rounds" in sys.argv else 2
    path = sys.argv[sys.argv.index("--out") + 1] if "--out" in sys.argv else f"/private/tmp/claude-501/scroll-perf-{what}.jsonl"
    if what == "census":
        census()
    else:
        with open(path, "a") as out:
            {"scroll": scroll, "load": load, "mem": mem}[what](rounds, out)
