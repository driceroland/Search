#!/usr/bin/env python3
"""Isolated end-to-end lifecycle verification for Clear Browsing Data on Exit.

Assembles a disposable copy of Search.app inside a temporary directory using
the freshly built `.build/debug/Search` binary, assigns a unique test bundle
identifier (`com.officecommun.search.exitverify.*`), enables `LSUIElement`,
ad-hoc signs it with `Search.entitlements`, and launches it with a unique
`SEARCH_PROBE` world so it uses its own:
- Application Support folder (`~/Library/Application Support/Search (<world>)`)
- UserDefaults suite (`com.officecommun.search.test.<world>`)
- WebKit default data store (`~/Library/WebKit/<bundle-id>`)
- HTTP disk cache (`~/Library/Caches/<bundle-id>`)
- HTTPStorages (`~/Library/HTTPStorages/<bundle-id>*`)

The user's real Search profile, settings, WebKit container, and login keychain
are never read, listed, or modified. All temporary files, test containers, and
LaunchServices registrations are removed in `finally`.

Build first:
    swift build --product Search
Then run:
    python3 Tests/clear_on_exit.py
"""

import json
import os
import plistlib
import shutil
import signal
import socket
import subprocess
import sys
import tempfile
import threading
import time
import uuid
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
TEMPLATE_APP = ROOT / "build" / "Search.app"
DEBUG_BINARY = ROOT / ".build" / "debug" / "Search"
ENTITLEMENTS = ROOT / "Search.entitlements"
LSREGISTER = (
    "/System/Library/Frameworks/CoreServices.framework/Frameworks/"
    "LaunchServices.framework/Support/lsregister"
)
HOME = Path.home()
COCOA_EPOCH_OFFSET = 978307200.0

RUN_TAG = uuid.uuid4().hex[:8]
WORLD = f"exit-e2e-{RUN_TAG}"
BUNDLE = f"com.officecommun.search.exitverify.{RUN_TAG}"
SUPPORT = HOME / "Library" / "Application Support" / f"Search ({WORLD})"
SUITE = f"com.officecommun.search.test.{WORLD}"
SOCK = SUPPORT / "bench.sock"

CONTAINER_PATHS = [
    HOME / "Library" / "WebKit" / BUNDLE,
    HOME / "Library" / "Caches" / BUNDLE,
    HOME / "Library" / "HTTPStorages" / BUNDLE,
    HOME / "Library" / "HTTPStorages" / f"{BUNDLE}.binarycookies",
    HOME / "Library" / "Preferences" / f"{BUNDLE}.plist",
]

# Fail-closed guard against ever touching the real Search profile or container.
assert WORLD.startswith("exit-e2e-"), WORLD
assert BUNDLE.startswith("com.officecommun.search.exitverify."), BUNDLE
assert BUNDLE != "com.officecommun.search", BUNDLE
assert SUPPORT.name == f"Search ({WORLD})", SUPPORT


class ServerState:
    def __init__(self):
        self.lock = threading.Lock()
        self.cache_hits = {}
        self.cache_gen = 0

    def reset_cache_gen(self):
        with self.lock:
            self.cache_gen += 1
            self.cache_hits = {}
            return self.cache_gen

    def record_cache_hit(self, host, key):
        with self.lock:
            bucket = (self.cache_gen, host, key)
            self.cache_hits[bucket] = self.cache_hits.get(bucket, 0) + 1
            return self.cache_gen, self.cache_hits[bucket]

    def get_cache_hits(self, host, key):
        with self.lock:
            return self.cache_hits.get((self.cache_gen, host, key), 0)


STATE = ServerState()


class Handler(BaseHTTPRequestHandler):
    def _host_key(self):
        return (self.headers.get("Host") or "").split(":", 1)[0].lower()

    def _send(self, body, content_type="text/html; charset=utf-8", headers=()):
        data = body.encode("utf-8") if isinstance(body, str) else body
        self.send_response(200)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(len(data)))
        for k, v in headers:
            self.send_header(k, v)
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        path, _, query = self.path.partition("?")
        host = self._host_key()

        if path == "/set":
            mark = query or "mark"
            headers = [
                ("Cache-Control", "no-store"),
                ("Set-Cookie", f"srv={mark}; Max-Age=86400; Path=/; HttpOnly"),
                ("Set-Cookie", f"sess={mark}; Path=/; HttpOnly"),
            ]
            body = f"""<!doctype html><title>set</title><script>
window.__done = false;
document.cookie = 'js={mark}; max-age=86400; path=/';
localStorage.setItem('ls', '{mark}');
(async () => {{
  await new Promise((resolve, reject) => {{
    const req = indexedDB.open('exitverify', 1);
    req.onupgradeneeded = () => req.result.createObjectStore('kv');
    req.onerror = () => reject(req.error);
    req.onsuccess = () => {{
      const tx = req.result.transaction('kv', 'readwrite');
      tx.objectStore('kv').put('{mark}', 'k');
      tx.oncomplete = () => resolve();
      tx.onerror = () => reject(tx.error);
    }};
  }});
  window.__done = true;
}})().catch(e => {{ window.__done = 'err:' + e; }});
</script>"""
            self._send(body, headers=headers)
            return

        if path == "/check":
            sent = (self.headers.get("Cookie") or "").replace("\\", "").replace('"', "")
            body = f"""<!doctype html><title>check</title><script>
window.__got = null;
(async () => {{
  let idb = '';
  try {{
    idb = await new Promise((resolve, reject) => {{
      const req = indexedDB.open('exitverify', 1);
      req.onupgradeneeded = () => req.result.createObjectStore('kv');
      req.onerror = () => reject(req.error);
      req.onsuccess = () => {{
        const tx = req.result.transaction('kv', 'readonly');
        const get = tx.objectStore('kv').get('k');
        get.onsuccess = () => resolve(get.result || '');
        get.onerror = () => reject(get.error);
      }};
    }});
  }} catch (e) {{
    idb = 'err:' + e;
  }}
  window.__got = {{
    sent: "{sent}",
    doc: document.cookie,
    ls: localStorage.getItem('ls') || '',
    idb: idb
  }};
}})();
</script>"""
            self._send(body, headers=[("Cache-Control", "no-store")])
            return

        if path == "/cache-probe":
            gen, hit = STATE.record_cache_hit(host, query or "default")
            payload = json.dumps({"host": host, "gen": gen, "hit": hit, "key": query or "default"})
            self._send(
                payload,
                content_type="application/json",
                headers=[("Cache-Control", "public, max-age=3600")],
            )
            return

        if path == "/cache-shell":
            key = query or "default"
            body = f"""<!doctype html><title>cache-shell</title><script>
window.__cache = null;
(async () => {{
  const r = await fetch('/cache-probe?{key}');
  window.__cache = await r.json();
}})().catch(e => {{ window.__cache = {{ error: String(e) }}; }});
</script>"""
            self._send(body, headers=[("Cache-Control", "no-store")])
            return

        self._send(f"<!doctype html><title>{path}</title><p>{host}{path}", headers=[("Cache-Control", "no-store")])

    def log_message(self, *args):
        pass


class Reporter:
    def __init__(self):
        self.passed = 0
        self.failed = 0

    def ok(self, name, cond, extra=""):
        if cond:
            self.passed += 1
            print(f"  ok   {name}")
        else:
            self.failed += 1
            print(f"  FAIL {name} -> {extra}")

    def info(self, msg):
        print(f"  ..   {msg}")

    def done(self):
        print(f"\nResult: {self.passed} passed, {self.failed} failed")


def build_disposable_app(work_dir: Path) -> Path:
    if not TEMPLATE_APP.is_dir():
        raise RuntimeError(f"Missing template bundle: {TEMPLATE_APP}")
    if not DEBUG_BINARY.is_file():
        raise RuntimeError(f"Missing freshly built binary: {DEBUG_BINARY} (run swift build --product Search)")

    app = work_dir / "Search.app"
    shutil.copytree(TEMPLATE_APP, app, symlinks=True)
    shutil.copy2(DEBUG_BINARY, app / "Contents" / "MacOS" / "Search")
    os.chmod(app / "Contents" / "MacOS" / "Search", 0o755)

    info_path = app / "Contents" / "Info.plist"
    with open(info_path, "rb") as f:
        info = plistlib.load(f)
    info["CFBundleIdentifier"] = BUNDLE
    info["CFBundleName"] = f"SearchExitVerify"
    info["LSUIElement"] = True
    with open(info_path, "wb") as f:
        plistlib.dump(info, f)

    (app / "Contents" / "embedded.provisionprofile").unlink(missing_ok=True)
    sign = subprocess.run(
        [
            "codesign",
            "-f",
            "-s",
            "-",
            "--entitlements",
            str(ENTITLEMENTS),
            "--deep",
            str(app),
        ],
        capture_output=True,
        text=True,
    )
    if sign.returncode != 0:
        raise RuntimeError(f"codesign failed: {sign.stderr or sign.stdout}")
    return app


def cocoa_now() -> float:
    return time.time() - COCOA_EPOCH_OFFSET


def defaults_write(key: str, value):
    if isinstance(value, bool):
        cmd = ["defaults", "write", SUITE, key, "-bool", "true" if value else "false"]
    elif isinstance(value, str):
        cmd = ["defaults", "write", SUITE, key, "-string", value]
    elif isinstance(value, list):
        cmd = ["defaults", "write", SUITE, key, "-array", *value]
    elif isinstance(value, dict):
        # Write dictionary via plist serialization to handle array values cleanly.
        tmp_fd, tmp_path = tempfile.mkstemp(suffix=".plist")
        try:
            with os.fdopen(tmp_fd, "wb") as f:
                plistlib.dump(value, f)
            subprocess.run(["defaults", "write", SUITE, key, "-dict-add"], capture_output=True)
            # Replace whole key cleanly using python plist import into domain.
            exported = subprocess.run(["defaults", "export", SUITE, "-"], capture_output=True)
            domain = plistlib.loads(exported.stdout) if exported.returncode == 0 and exported.stdout else {}
            domain[key] = value
            subprocess.run(
                ["defaults", "import", SUITE, "-"],
                input=plistlib.dumps(domain),
                check=True,
            )
            return
        finally:
            Path(tmp_path).unlink(missing_ok=True)
    else:
        raise TypeError(f"Unsupported pref value for {key}: {value!r}")
    subprocess.run(cmd, check=True)


def defaults_read_all() -> dict:
    proc = subprocess.run(["defaults", "export", SUITE, "-"], capture_output=True)
    if proc.returncode != 0 or not proc.stdout:
        return {}
    return plistlib.loads(proc.stdout)


def app_pids(app: Path):
    target = str(app / "Contents" / "MacOS" / "Search")
    out = subprocess.run(["pgrep", "-f", target], capture_output=True, text=True).stdout.split()
    return [int(p) for p in out if p.isdigit()]


def socket_pids(app: Path):
    if not SOCK.exists():
        return []
    held = subprocess.run(["lsof", "-t", "--", str(SOCK)], capture_output=True, text=True).stdout.split()
    held_set = {int(p) for p in held if p.isdigit()}
    running = set(app_pids(app))
    return sorted(held_set & running)


def wait_for_exit(pid: int, timeout=20.0) -> bool:
    deadline = time.time() + timeout
    while time.time() < deadline:
        try:
            os.kill(pid, 0)
        except ProcessLookupError:
            return True
        time.sleep(0.1)
    return False


def wait_for_all_exit(app: Path, timeout=15.0) -> bool:
    deadline = time.time() + timeout
    while time.time() < deadline:
        if not app_pids(app):
            return True
        time.sleep(0.1)
    return False


def kill_probe_apps(app: Path, sig=signal.SIGTERM):
    for pid in app_pids(app):
        try:
            os.kill(pid, sig)
        except ProcessLookupError:
            pass


def wipe_world(app: Path):
    kill_probe_apps(app, signal.SIGTERM)
    if not wait_for_all_exit(app, 5.0):
        kill_probe_apps(app, signal.SIGKILL)
        wait_for_all_exit(app, 3.0)
    shutil.rmtree(SUPPORT, ignore_errors=True)
    subprocess.run(["defaults", "delete", SUITE], capture_output=True)
    for path in CONTAINER_PATHS:
        shutil.rmtree(path, ignore_errors=True)
        path.unlink(missing_ok=True)


def wait_for_socket_ready(app: Path, exclude_pids=(), timeout=20.0) -> int:
    deadline = time.time() + timeout
    excluded = set(exclude_pids)
    while time.time() < deadline:
        pids = [p for p in socket_pids(app) if p not in excluded]
        if pids and SOCK.exists():
            try:
                cmd({"do": "tabs"})
                return pids[0]
            except Exception:
                pass
        time.sleep(0.15)
    raise RuntimeError(f"Timed out waiting for bench socket on {SOCK} (excluded={excluded})")


def launch_app(app: Path) -> int:
    SOCK.unlink(missing_ok=True)
    before = set(app_pids(app))
    subprocess.run(
        ["open", "-n", "-g", "-j", "--env", f"SEARCH_PROBE={WORLD}", str(app)],
        check=True,
    )
    pid = wait_for_socket_ready(app, exclude_pids=before, timeout=20.0)
    # Give startup recovery / initial SwiftUI setup a beat to settle.
    time.sleep(0.8)
    return pid


def cmd(req: dict, timeout=30.0) -> dict:
    with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as c:
        c.settimeout(timeout)
        c.connect(str(SOCK))
        c.sendall(json.dumps(req).encode("utf-8") + b"\n")
        data = b""
        while True:
            chunk = c.recv(65536)
            if not chunk:
                break
            data += chunk
    line = data.split(b"\n", 1)[0] or b"{}"
    answer = json.loads(line)
    if "error" in answer:
        raise RuntimeError(f"{req}: {answer['error']}")
    return answer


def ev(tab_id: str, js: str):
    return cmd({"do": "eval", "id": tab_id, "js": js}).get("value")


def wait_js(tab_id: str, js: str, timeout=12.0):
    deadline = time.time() + timeout
    while time.time() < deadline:
        try:
            val = ev(tab_id, js)
        except RuntimeError:
            val = None
        if val not in (None, False):
            return val
        time.sleep(0.2)
    return None


def quit_app_cleanly(app: Path, pid: int) -> bool:
    cmd({"do": "quit"})
    return wait_for_exit(pid, timeout=20.0)


def write_json(path: Path, obj):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(obj, indent=2), encoding="utf-8")


def read_json(path: Path):
    if not path.is_file():
        return None
    return json.loads(path.read_text(encoding="utf-8"))


def seed_common_files(port: int, downloads_dir: Path, history_extra=None):
    now = cocoa_now()
    history = [
        {
            "url": f"http://127.0.0.1:{port}/kept-history",
            "key": f"127.0.0.1:{port}/kept-history",
            "title": "Kept Visit",
            "count": 2,
            "last": now,
        },
        {
            "url": f"http://localhost:{port}/dropped-history",
            "key": f"localhost:{port}/dropped-history",
            "title": "Dropped Visit",
            "count": 3,
            "last": now,
        },
    ]
    if history_extra:
        history.append(history_extra)
    write_json(SUPPORT / "history.json", history)

    bookmarks = [
        {
            "id": str(uuid.uuid4()).upper(),
            "title": "Saved Non-Whitelisted Bookmark",
            "url": f"http://localhost:{port}/bookmark",
        }
    ]
    write_json(SUPPORT / "bookmarks.json", bookmarks)

    fake_file = downloads_dir / "sample-report.pdf"
    fake_file.write_bytes(b"%PDF-1.4 sample")
    downloads = [
        {
            "name": "sample-report.pdf",
            "from": "localhost",
            "path": str(fake_file),
            "date": now,
            "address": f"http://localhost:{port}/files/sample-report.pdf",
        }
    ]
    write_json(SUPPORT / "downloads.json", downloads)

    search_sites = [
        {
            "name": "localhost",
            "host": "localhost",
            "template": f"http://localhost:{port}/search?q=%s",
        }
    ]
    write_json(SUPPORT / "search-sites.json", search_sites)

    backup_session = SUPPORT / "Backups" / "latest" / "session.json"
    write_json(backup_session, {"tabs": [{"url": f"http://localhost:{port}/backup", "title": "Backup"}], "active": 0})

    return bookmarks, downloads


def seed_common_prefs(port: int, *, clear_on_exit: bool):
    defaults_write("bench", True)
    defaults_write("welcomed", True)
    defaults_write("privacy.clearOnExit", clear_on_exit)
    defaults_write("privacy.clearOnExit.cookies", True)
    defaults_write("privacy.clearOnExit.storageAndCache", True)
    defaults_write("privacy.clearOnExit.history", True)
    defaults_write("privacy.clearOnExit.permissions", True)
    defaults_write("privacy.clearOnExit.keepSites", "127.0.0.1")
    defaults_write(f"capture.http://127.0.0.1:{port}|camera", "allow")
    defaults_write(f"capture.http://localhost:{port}|camera", "allow")
    defaults_write("nofloat.127.0.0.1", True)
    defaults_write("nofloat.localhost", True)
    defaults_write("privacy.popupSites", ["127.0.0.1", "localhost"])
    defaults_write(
        "privacy.appSites",
        {"127.0.0.1": ["com.example.kept"], "localhost": ["com.example.gone"]},
    )
    defaults_write("test.unrelatedPref", "keep-me-intact")


def populate_sites(port: int, mark: str, cache_key: str, t: Reporter, prefix: str):
    kept_tab = cmd({"do": "open", "url": f"http://127.0.0.1:{port}/set?{mark}"})["id"]
    other_tab = cmd({"do": "open", "url": f"http://localhost:{port}/set?{mark}"})["id"]
    t.ok(f"{prefix}: kept site seeded", wait_js(kept_tab, "window.__done") is True)
    t.ok(f"{prefix}: non-kept site seeded", wait_js(other_tab, "window.__done") is True)

    kept_check = cmd({"do": "open", "url": f"http://127.0.0.1:{port}/check"})["id"]
    other_check = cmd({"do": "open", "url": f"http://localhost:{port}/check"})["id"]
    kg = wait_js(kept_check, "window.__got") or {}
    og = wait_js(other_check, "window.__got") or {}
    t.ok(
        f"{prefix}: pre-quit kept site has cookies + storage",
        f"srv={mark}" in kg.get("sent", "")
        and f"sess={mark}" in kg.get("sent", "")
        and f"js={mark}" in kg.get("sent", "")
        and kg.get("ls") == mark
        and kg.get("idb") == mark,
        kg,
    )
    t.ok(
        f"{prefix}: pre-quit non-kept site has cookies + storage",
        f"srv={mark}" in og.get("sent", "")
        and f"sess={mark}" in og.get("sent", "")
        and f"js={mark}" in og.get("sent", "")
        and og.get("ls") == mark
        and og.get("idb") == mark,
        og,
    )

    # Confirm HTTP cache caches /cache-probe within Process 1.
    c1_tab = cmd({"do": "open", "url": f"http://127.0.0.1:{port}/cache-shell?{cache_key}"})["id"]
    c1 = wait_js(c1_tab, "window.__cache") or {}
    c1_again = cmd({"do": "open", "url": f"http://127.0.0.1:{port}/cache-shell?{cache_key}"})["id"]
    c1_b = wait_js(c1_again, "window.__cache") or {}
    t.ok(
        f"{prefix}: kept HTTP cache primed in Process 1",
        c1.get("hit") == 1 and c1_b.get("hit") == 1,
        (c1, c1_b),
    )

    c2_tab = cmd({"do": "open", "url": f"http://localhost:{port}/cache-shell?{cache_key}"})["id"]
    c2 = wait_js(c2_tab, "window.__cache") or {}
    c2_again = cmd({"do": "open", "url": f"http://localhost:{port}/cache-shell?{cache_key}"})["id"]
    c2_b = wait_js(c2_again, "window.__cache") or {}
    t.ok(
        f"{prefix}: non-kept HTTP cache primed in Process 1",
        c2.get("hit") == 1 and c2_b.get("hit") == 1,
        (c2, c2_b),
    )


def verify_post_cleanup_files(port: int, bookmarks, downloads, t: Reporter, prefix: str):
    marker = SUPPORT / "exit-cleanup-pending.json"
    t.ok(f"{prefix}: pending marker removed", not marker.exists(), marker.exists())

    history_data = read_json(SUPPORT / "history.json")
    t.ok(f"{prefix}: history.json cleared (including kept site)", history_data in (None, []), history_data)
    t.ok(f"{prefix}: search-sites.json removed", not (SUPPORT / "search-sites.json").exists())
    backups_dir = SUPPORT / "Backups"
    backups_left = sorted(str(p.relative_to(backups_dir)) for p in backups_dir.rglob("*")) if backups_dir.exists() else []
    t.ok(f"{prefix}: Backups/ removed", not backups_dir.exists(), backups_left)

    t.ok(f"{prefix}: bookmarks.json untouched", read_json(SUPPORT / "bookmarks.json") == bookmarks)
    t.ok(f"{prefix}: downloads.json and source URL untouched", read_json(SUPPORT / "downloads.json") == downloads)

    sc = read_json(SUPPORT / "session-cookies-default.json") or {}
    domains = sorted({c.get("domain", "") for c in sc.get("cookies", [])})
    t.ok(
        f"{prefix}: session-cookies-default.json kept 127.0.0.1 and dropped localhost",
        "127.0.0.1" in domains and "localhost" not in domains,
        domains,
    )

    prefs = defaults_read_all()
    t.ok(f"{prefix}: kept camera permission retained", prefs.get(f"capture.http://127.0.0.1:{port}|camera") == "allow")
    t.ok(f"{prefix}: non-kept camera permission removed", f"capture.http://localhost:{port}|camera" not in prefs)
    t.ok(f"{prefix}: kept nofloat retained", prefs.get("nofloat.127.0.0.1") is True)
    t.ok(f"{prefix}: non-kept nofloat removed", "nofloat.localhost" not in prefs)
    t.ok(f"{prefix}: popupSites filtered", prefs.get("privacy.popupSites") == ["127.0.0.1"], prefs.get("privacy.popupSites"))
    t.ok(f"{prefix}: appSites filtered", prefs.get("privacy.appSites") == {"127.0.0.1": ["com.example.kept"]}, prefs.get("privacy.appSites"))
    t.ok(f"{prefix}: unrelated pref untouched", prefs.get("test.unrelatedPref") == "keep-me-intact", prefs.get("test.unrelatedPref"))


def verify_post_cleanup_live(port: int, mark: str, cache_key: str, t: Reporter, prefix: str):
    kept_check = cmd({"do": "open", "url": f"http://127.0.0.1:{port}/check"})["id"]
    other_check = cmd({"do": "open", "url": f"http://localhost:{port}/check"})["id"]
    kg = wait_js(kept_check, "window.__got") or {}
    og = wait_js(other_check, "window.__got") or {}

    t.ok(
        f"{prefix}: kept site retained persistent, session, JS cookies + storage",
        f"srv={mark}" in kg.get("sent", "")
        and f"sess={mark}" in kg.get("sent", "")
        and f"js={mark}" in kg.get("sent", "")
        and kg.get("ls") == mark
        and kg.get("idb") == mark,
        kg,
    )
    t.ok(
        f"{prefix}: non-kept site cleared cookies + localStorage + IndexedDB",
        f"srv={mark}" not in og.get("sent", "")
        and f"sess={mark}" not in og.get("sent", "")
        and f"js={mark}" not in og.get("sent", "")
        and og.get("ls") == ""
        and og.get("idb") == "",
        og,
    )

    hist = cmd({"do": "history"}).get("history", [])
    t.ok(f"{prefix}: live history empty in relaunched process", hist == [], hist)

    # Cross-process HTTP cache eviction check (must hit server again even for kept site!).
    c1_tab = cmd({"do": "open", "url": f"http://127.0.0.1:{port}/cache-shell?{cache_key}"})["id"]
    c1 = wait_js(c1_tab, "window.__cache") or {}
    c2_tab = cmd({"do": "open", "url": f"http://localhost:{port}/cache-shell?{cache_key}"})["id"]
    c2 = wait_js(c2_tab, "window.__cache") or {}
    t.ok(
        f"{prefix}: kept site HTTP cache evicted across processes",
        c1.get("hit") == 2 and STATE.get_cache_hits("127.0.0.1", cache_key) == 2,
        (c1, STATE.get_cache_hits("127.0.0.1", cache_key)),
    )
    t.ok(
        f"{prefix}: non-kept site HTTP cache evicted across processes",
        c2.get("hit") == 2 and STATE.get_cache_hits("localhost", cache_key) == 2,
        (c2, STATE.get_cache_hits("localhost", cache_key)),
    )


def scenario_master_off(app: Path, port: int, downloads_dir: Path, t: Reporter):
    print("\n[Scenario 1] Master toggle OFF prevents cleanup across quit & relaunch")
    wipe_world(app)
    STATE.reset_cache_gen()
    seed_common_prefs(port, clear_on_exit=False)
    bookmarks, downloads = seed_common_files(port, downloads_dir)
    mark = "offmark1"
    cache_key = "offcache"

    pid1 = launch_app(app)
    hist1 = cmd({"do": "history"}).get("history", [])
    t.ok("S1: seeded history.json decoded by app", len(hist1) == 2, hist1)
    populate_sites(port, mark, cache_key, t, "S1")
    time.sleep(1.0)
    t.ok("S1: Process 1 quit cleanly", quit_app_cleanly(app, pid1))

    t.ok("S1: no pending marker written", not (SUPPORT / "exit-cleanup-pending.json").exists())
    t.ok("S1: history.json preserved", len(read_json(SUPPORT / "history.json") or []) == 2)
    t.ok("S1: search-sites.json preserved", (SUPPORT / "search-sites.json").is_file())
    t.ok("S1: Backups/ preserved", (SUPPORT / "Backups" / "latest" / "session.json").is_file())
    t.ok("S1: bookmarks.json untouched", read_json(SUPPORT / "bookmarks.json") == bookmarks)
    t.ok("S1: downloads.json untouched", read_json(SUPPORT / "downloads.json") == downloads)
    sc = read_json(SUPPORT / "session-cookies-default.json") or {}
    domains = sorted({c.get("domain", "") for c in sc.get("cookies", [])})
    t.ok("S1: session cookies kept for both hosts", "127.0.0.1" in domains and "localhost" in domains, domains)
    prefs = defaults_read_all()
    t.ok("S1: non-kept permissions preserved", f"capture.http://localhost:{port}|camera" in prefs and "nofloat.localhost" in prefs)
    t.ok("S1: unrelated pref preserved", prefs.get("test.unrelatedPref") == "keep-me-intact")

    pid2 = launch_app(app)
    t.ok("S1: relaunched in new process", pid2 != pid1, (pid1, pid2))
    kg = wait_js(cmd({"do": "open", "url": f"http://127.0.0.1:{port}/check"})["id"], "window.__got") or {}
    og = wait_js(cmd({"do": "open", "url": f"http://localhost:{port}/check"})["id"], "window.__got") or {}
    t.ok(
        "S1: both sites retain cookies + storage after relaunch",
        f"srv={mark}" in kg.get("sent", "")
        and f"sess={mark}" in kg.get("sent", "")
        and kg.get("ls") == mark
        and kg.get("idb") == mark
        and f"srv={mark}" in og.get("sent", "")
        and f"sess={mark}" in og.get("sent", "")
        and og.get("ls") == mark
        and og.get("idb") == mark,
        (kg, og),
    )
    c1 = wait_js(cmd({"do": "open", "url": f"http://127.0.0.1:{port}/cache-shell?{cache_key}"})["id"], "window.__cache") or {}
    c2 = wait_js(cmd({"do": "open", "url": f"http://localhost:{port}/cache-shell?{cache_key}"})["id"], "window.__cache") or {}
    t.ok(
        "S1: HTTP disk cache persists across processes when toggle OFF (control)",
        c1.get("hit") == 1 and c2.get("hit") == 1,
        (c1, c2),
    )
    t.ok("S1: live history preserved in Process 2", len(cmd({"do": "history"}).get("history", [])) == 2)
    t.ok("S1: Process 2 quit cleanly", quit_app_cleanly(app, pid2))


def scenario_normal_quit(app: Path, port: int, downloads_dir: Path, t: Reporter):
    print("\n[Scenario 2] Normal quit (NSApp.terminate) cleanup & relaunch")
    wipe_world(app)
    STATE.reset_cache_gen()
    seed_common_prefs(port, clear_on_exit=True)
    bookmarks, downloads = seed_common_files(port, downloads_dir)
    mark = "quitmark2"
    cache_key = "quitcache"

    pid1 = launch_app(app)
    populate_sites(port, mark, cache_key, t, "S2")
    time.sleep(1.0)
    t.ok("S2: Process 1 quit cleanly", quit_app_cleanly(app, pid1))

    verify_post_cleanup_files(port, bookmarks, downloads, t, "S2")

    pid2 = launch_app(app)
    t.ok("S2: relaunched in new process", pid2 != pid1, (pid1, pid2))
    verify_post_cleanup_live(port, mark, cache_key, t, "S2")
    t.ok("S2: Process 2 quit cleanly", quit_app_cleanly(app, pid2))


def scenario_interruption_recovery(app: Path, port: int, downloads_dir: Path, t: Reporter):
    print("\n[Scenario 3] Simulated interruption (SIGKILL) + pending-cleanup marker startup recovery")
    wipe_world(app)
    STATE.reset_cache_gen()
    seed_common_prefs(port, clear_on_exit=True)
    bookmarks, downloads = seed_common_files(port, downloads_dir)
    mark = "recmark3"
    cache_key = "reccache"

    pid1 = launch_app(app)
    populate_sites(port, mark, cache_key, t, "S3")
    # Wait for SessionCookies 400ms debounce so both hosts' session cookies are on disk.
    deadline = time.time() + 10.0
    pre_domains = []
    while time.time() < deadline:
        sc = read_json(SUPPORT / "session-cookies-default.json") or {}
        pre_domains = sorted({c.get("domain", "") for c in sc.get("cookies", [])})
        if "127.0.0.1" in pre_domains and "localhost" in pre_domains:
            break
        time.sleep(0.25)
    t.ok("S3: pre-SIGKILL session-cookies file contains both hosts", "127.0.0.1" in pre_domains and "localhost" in pre_domains, pre_domains)

    # Simulate an interrupted quit right after Links.handleTermination persisted the marker.
    marker_path = SUPPORT / "exit-cleanup-pending.json"
    write_json(
        marker_path,
        {
            "createdAt": cocoa_now(),
            "attempts": 0,
            "lastIssueCount": 0,
            "lastReason": "simulated-interruption",
        },
    )
    os.kill(pid1, signal.SIGKILL)
    t.ok("S3: Process 1 terminated via SIGKILL", wait_for_exit(pid1, 10.0))
    t.ok("S3: pending marker present before cold relaunch", marker_path.is_file())
    t.ok("S3: history still present before recovery launch", len(read_json(SUPPORT / "history.json") or []) == 2)

    pid2 = launch_app(app)
    t.ok("S3: cold relaunch started new process", pid2 != pid1, (pid1, pid2))
    deadline = time.time() + 15.0
    while time.time() < deadline and marker_path.exists():
        time.sleep(0.2)
    t.ok("S3: startup recovery removed pending marker", not marker_path.exists())
    time.sleep(0.6)

    verify_post_cleanup_files(port, bookmarks, downloads, t, "S3")
    verify_post_cleanup_live(port, mark, cache_key, t, "S3")
    t.ok("S3: Process 2 quit cleanly", quit_app_cleanly(app, pid2))

    # Retry-cap check: a marker already at maxRecoveryAttempts (3) must be dropped without clearing.
    print("\n[Scenario 3b] Startup recovery retry cap drops exhausted marker without clearing")
    sentinel_history = [
        {
            "url": f"http://localhost:{port}/kept-by-retry-cap",
            "key": f"localhost:{port}/kept-by-retry-cap",
            "title": "Retry Cap Sentinel",
            "count": 1,
            "last": cocoa_now(),
        }
    ]
    write_json(SUPPORT / "history.json", sentinel_history)
    defaults_write(f"capture.http://localhost:{port}|camera", "allow")
    write_json(
        marker_path,
        {
            "createdAt": cocoa_now(),
            "attempts": 3,
            "lastIssueCount": 1,
            "lastReason": "timeout",
        },
    )
    pid3 = launch_app(app)
    deadline = time.time() + 10.0
    while time.time() < deadline and marker_path.exists():
        time.sleep(0.2)
    t.ok("S3b: exhausted marker dropped", not marker_path.exists())
    t.ok("S3b: history untouched when retry cap hit", len(read_json(SUPPORT / "history.json") or []) == 1)
    t.ok("S3b: permission untouched when retry cap hit", defaults_read_all().get(f"capture.http://localhost:{port}|camera") == "allow")
    t.ok("S3b: Process 3 quit cleanly", quit_app_cleanly(app, pid3))


def scenario_updater_relaunch(app: Path, port: int, downloads_dir: Path, t: Reporter):
    print("\n[Scenario 4] Updater-triggered relaunch (Updater.relaunch -> Relaunch.swift)")
    wipe_world(app)
    STATE.reset_cache_gen()
    seed_common_prefs(port, clear_on_exit=True)
    bookmarks, downloads = seed_common_files(port, downloads_dir)
    mark = "updmark4"
    cache_key = "updcache"

    pid1 = launch_app(app)
    populate_sites(port, mark, cache_key, t, "S4")
    time.sleep(1.0)

    cmd({"do": "update", "action": "relaunch"})
    t.ok("S4: Process 1 exited via Updater.relaunch()", wait_for_exit(pid1, 20.0))

    # Do NOT call launch_app(): wait for Relaunch.swift's shell helper to bring Process 2 back.
    pid2 = wait_for_socket_ready(app, exclude_pids={pid1}, timeout=25.0)
    time.sleep(0.8)
    t.ok("S4: Relaunch.swift spawned a new Search process", pid2 != pid1, (pid1, pid2))

    verify_post_cleanup_files(port, bookmarks, downloads, t, "S4")
    verify_post_cleanup_live(port, mark, cache_key, t, "S4")
    t.ok("S4: Process 2 quit cleanly", quit_app_cleanly(app, pid2))


def verify_keychain_untouched_by_code(t: Reporter):
    print("\n[Static check] Exit cleanup path has zero Vault/SecItem keychain calls")
    cleanup_src = (ROOT / "Sources" / "Search" / "ExitCleanup.swift").read_text(encoding="utf-8")
    t.ok("Static: ExitCleanup.swift has no Vault references", "Vault" not in cleanup_src)
    t.ok("Static: ExitCleanup.swift has no SecItem references", "SecItem" not in cleanup_src)


def verify_cleanup(work_dir: Path, t: Reporter):
    leftovers = [str(p) for p in [SUPPORT, *CONTAINER_PATHS, work_dir] if p.exists()]
    t.ok("Cleanup: all temporary test dirs/containers removed", leftovers == [], leftovers)


def main():
    t = Reporter()
    work_dir = Path(tempfile.mkdtemp(prefix="search-exit-e2e-"))
    downloads_dir = work_dir / "downloads"
    downloads_dir.mkdir(parents=True, exist_ok=True)
    server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    port = server.server_port
    app = None

    try:
        print(f"Isolated E2E environment: WORLD={WORLD}, BUNDLE={BUNDLE}, PORT={port}")
        app = build_disposable_app(work_dir)
        verify_keychain_untouched_by_code(t)
        scenario_master_off(app, port, downloads_dir, t)
        scenario_normal_quit(app, port, downloads_dir, t)
        scenario_interruption_recovery(app, port, downloads_dir, t)
        scenario_updater_relaunch(app, port, downloads_dir, t)
    finally:
        server.shutdown()
        if app is not None:
            try:
                wipe_world(app)
            finally:
                subprocess.run([LSREGISTER, "-u", str(app)], capture_output=True)
        shutil.rmtree(work_dir, ignore_errors=True)
        verify_cleanup(work_dir, t)
        t.done()

    sys.exit(1 if t.failed else 0)


if __name__ == "__main__":
    if sys.platform != "darwin":
        sys.exit("Tests/clear_on_exit.py requires macOS")
    main()
