#!/usr/bin/env python3
"""A song WebKit plays as HLS loads its segments as `media` (#1892) — in a hidden probe.

Build first (`./build.sh`), then `python3 Tests/extension_hls_media.py`
(needs ffmpeg for the silent fixture). Same harness as extension_ubol.py: a
copy of build/Search.app under a bundle id of its own, in a world of its own,
started hidden; the copy, its WebKit folders and the world are removed
afterwards. Nothing is audible: the fixture is silence and the element muted.

Spotify's web player hands WebKit (FairPlay) an HLS playlist and the media
element loads every segment itself; in Chrome (Widevine) it fetches them for
Media Source Extensions. uBlock Origin Lite's
`||scdn.co/audio/$media,redirect=noop-1s.mp4,domain=open.spotify.com` is
written against Chrome, where it only meets ads. Checked here with a local
page and a local extension carrying a rule of that shape for this page:

- without the extension, the HLS stream plays (its time moves on);
- with the rule, the segments under /audio/ never reach the server as
  themselves and the time stays at 0: in WebKit, HLS segments are `media`.

That is why Search leaves such rules out for open.spotify.com
(ExtensionShims.takesOwnAudio); the shape itself is unit-tested in
ExtensionMisreadRulesTests.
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

sv.use("sec-hls-media")
BUNDLE = "com.officecommun.search.hlsmedia"
work = Path(tempfile.mkdtemp(prefix="search-hls-media-"))
PORT = sv.srv.server_port
BASE = f"http://127.0.0.1:{PORT}"
MEDIA = work / "media"
HITS = {"audio": 0}

PAGE = """<!doctype html><title>hls</title><video id=v muted playsinline></video><script>
const v = document.getElementById('v');
v.muted = true; v.volume = 0;
v.src = '/hls/list.m3u8';
v.play().catch((e) => { window.__err = String(e); });
setInterval(() => { document.title = 'hls ' + v.currentTime.toFixed(2) + ' ' + (v.error ? 'error' + v.error.code : 'ok'); }, 250);
</script>"""


class Pages(sv.H):
    def do_GET(self):
        path = self.path.split("?")[0]
        if path.startswith("/hls-page"):
            body, kind = PAGE.encode(), "text/html"
        elif path == "/hls/list.m3u8":
            body, kind = (MEDIA / "list.m3u8").read_bytes(), "application/vnd.apple.mpegurl"
        elif path.startswith("/audio/") and (MEDIA / path[len("/audio/"):]).is_file():
            HITS["audio"] += 1
            body, kind = (MEDIA / path[len("/audio/"):]).read_bytes(), "video/mp2t"
        else:
            return super().do_GET()
        self.send_response(200)
        self.send_header("Content-Type", kind)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)


sv.srv.RequestHandlerClass = Pages


def fixture():
    """Six seconds of silence as HLS: segments named under /audio/."""
    MEDIA.mkdir()
    subprocess.run(["ffmpeg", "-loglevel", "error", "-f", "lavfi", "-i", "anullsrc=r=44100:cl=stereo", "-t", "6",
                    "-c:a", "aac", "-b:a", "64k", "-f", "hls", "-hls_time", "2", "-hls_list_size", "0",
                    "-hls_base_url", "/audio/", "-hls_segment_filename", str(MEDIA / "seg%d.ts"), str(MEDIA / "list.m3u8")],
                   check=True)
    subprocess.run(["ffmpeg", "-loglevel", "error", "-f", "lavfi", "-i", "anullsrc=r=44100:cl=stereo", "-t", "1",
                    "-c:a", "aac", str(work / "noop-1s.mp4")], check=True)


def extension():
    folder = work / "audiorule"
    folder.mkdir()
    (folder / "manifest.json").write_text(json.dumps({
        "manifest_version": 3, "name": "AudioRuleLike", "version": "1.0",
        "permissions": ["declarativeNetRequest"],
        "host_permissions": ["<all_urls>"],
        "declarative_net_request": {"rule_resources": [{"id": "main", "enabled": True, "path": "rules.json"}]},
        "web_accessible_resources": [{"resources": ["/noop-1s.mp4"], "matches": ["<all_urls>"]}],
    }))
    # uBOL's shape, without its `initiatorDomains: ["open.spotify.com"]`:
    # WebKit reads that as the frame's address being the site followed by
    # `/`, which this page's port never is.
    (folder / "rules.json").write_text(json.dumps([
        {"id": 1, "priority": 19, "action": {"type": "redirect", "redirect": {"extensionPath": "/noop-1s.mp4"}},
         "condition": {"resourceTypes": ["media"], "urlFilter": "/audio/"}},
    ]))
    shutil.copy(work / "noop-1s.mp4", folder / "noop-1s.mp4")
    return folder


def wait_for(name, within=30):
    end = time.time() + within
    while time.time() < end:
        ext = next((x for x in sv.cmd({"do": "extensions"})["extensions"] if x["name"] == name and x["loaded"]), None)
        if ext:
            return ext
        time.sleep(0.5)
    return None


def play(within=12):
    """The page's title once its time moved past 2 s, or at the end."""
    before = {x["id"] for x in sv.cmd({"do": "tabs"})["tabs"]}
    sv.cmd({"do": "open", "url": f"{BASE}/hls-page"})
    end, title, tab = time.time() + within, "", None
    while time.time() < end:
        tabs = [x for x in sv.cmd({"do": "tabs"})["tabs"] if x["id"] not in before]
        tab = tabs[-1] if tabs else None
        title = tab["title"] if tab else ""
        parts = title.split()
        if len(parts) == 3 and float(parts[1]) > 2:
            break
        time.sleep(0.25)
    if tab:
        try:
            sv.cmd({"do": "close", "id": tab["id"]})
        except RuntimeError:
            pass
    parts = title.split()
    return (float(parts[1]) if len(parts) == 3 else 0.0), title


def main():
    t = sv.T()
    fixture()
    sv.APP = str(work / "Search.app")
    shutil.copytree(Path(sv.ROOT, "build", "Search.app"), sv.APP, symlinks=True)
    subprocess.run(["/usr/libexec/PlistBuddy", "-c", f"Set :CFBundleIdentifier {BUNDLE}", sv.APP + "/Contents/Info.plist"], check=True)
    Path(sv.APP, "Contents/embedded.provisionprofile").unlink(missing_ok=True)
    subprocess.run(["codesign", "-f", "-s", "-", "--entitlements", str(Path(sv.ROOT, "Search.entitlements")), "--deep", sv.APP],
                   check=True, capture_output=True)
    try:
        sv.setup()
        sv.launch()
        HITS["audio"] = 0
        at, title = play()
        t.ok("without a rule, the HLS stream plays", at > 2, (title, HITS))
        plain_hits = HITS["audio"]
        sv.cmd({"do": "ext-folder", "path": str(extension()), "yes": True})
        ext = wait_for("AudioRuleLike")
        t.ok("the extension with uBOL's Spotify-shaped rule loads", ext is not None)
        time.sleep(2)
        HITS["audio"] = 0
        at, title = play()
        print(f"       segments served: {plain_hits} without the rule, {HITS['audio']} with it; with it: {title!r}")
        t.ok("with the rule, the segments are taken as `media`: the stream doesn't play", at < 0.5 and HITS["audio"] == 0, (title, HITS))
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
