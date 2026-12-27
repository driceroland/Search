#!/usr/bin/env python3
"""The line along the bottom of the floating video, dragged to seek (#2848).

Build first (`./build.sh`), then `python3 Tests/float_seek.py`. Needs ffmpeg
for its forty seconds of video. They play in a hidden probe, are lifted into
the floating window off every screen, and the line is dragged through the
bench: once for a video in the page, once for one in a frame.
"""
import json
import os
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402
from float_iframe import serve_dir  # noqa: E402

sv.use("float-seek")

# Whole in the page: the little server here answers no ranges, and WebKit
# wants them to seek.
PLAYER = """<!doctype html><meta charset=utf-8><title>player</title>
<style>body { margin: 0 } video { width: 640px; height: 360px; display: block }</style>
<video muted loop playsinline></video>
<script>
fetch('clip.mp4').then(r => r.blob()).then(b => {
  var v = document.querySelector('video'); v.src = URL.createObjectURL(b); v.play();
});
</script>
"""

FRAMED = """<!doctype html><meta charset=utf-8><title>framed</title>
<iframe src="player.html" allow="autoplay" style="width: 640px; height: 360px; border: 0"></iframe>
"""

STATE = """(function () {
  var frame = document.querySelector('iframe');
  var v = (frame ? frame.contentDocument : document).querySelector('video');
  return JSON.stringify({ at: v.currentTime, paused: v.paused, length: v.duration });
})()"""


def main():
    ffmpeg = shutil.which("ffmpeg") or "/opt/homebrew/bin/ffmpeg"
    if not os.path.exists(ffmpeg):
        sys.exit("Tests/float_seek.py needs ffmpeg to make its test video")
    pages = tempfile.TemporaryDirectory(prefix="float-seek-")
    subprocess.run([ffmpeg, "-loglevel", "error", "-y", "-f", "lavfi", "-i", "testsrc=size=320x180:rate=10", "-t", "40",
                    "-c:v", "libx264", "-pix_fmt", "yuv420p", "-movflags", "+faststart", f"{pages.name}/clip.mp4"], check=True)
    Path(pages.name, "player.html").write_text(PLAYER)
    Path(pages.name, "framed.html").write_text(FRAMED)
    server = serve_dir(pages.name)
    t = sv.T()

    def float_(action, **what):
        return sv.cmd({"do": "float", "action": action, **what})

    try:
        sv.setup()
        sv.launch()
        for name in ["player", "framed"]:
            tab = sv.cmd({"do": "open", "url": f"http://127.0.0.1:{server.server_port}/{name}.html"})["id"]
            sv.cmd({"do": "select", "id": tab})
            time.sleep(2)

            def now():
                return json.loads(sv.ev(tab, STATE))

            def drag(x, y, dx, dy):
                out = float_("drag", args=[x, y, dx, dy])
                time.sleep(0.6)
                return out

            def near(at, want):
                return want - 0.5 <= at <= want + 3

            t.ok(f"{name}: the video floats", float_("lift", wait=1.5).get("showing") is True)
            before = float_("state")
            wide, middle = before["width"], before["width"] / 2

            out = drag(middle, 2, wide / 4, 0)
            t.ok(f"{name}: dragged to three quarters, the time is shown", out["time"] == "0:30", out)
            t.ok(f"{name}: and the video goes there", near(now()["at"], 30), now())
            t.ok(f"{name}: the time goes as it is let go", float_("state")["time"] == "", float_("state"))
            drag(middle, 2, -wide / 4, 40)
            t.ok(f"{name}: back to a quarter, wandering off the line", near(now()["at"], 10), now())
            out = drag(middle, 2, -wide, 0)
            t.ok(f"{name}: past the window's side, the start", out["time"] == "0:00" and near(now()["at"], 0), (out, now()))
            after = float_("state")
            t.ok(f"{name}: the window hasn't moved or changed", after == before, (before, after))

            # Last: a resize follows the Mac's own pointer, wherever it is.
            at = now()["at"]
            out = drag(middle, 2, 0, -40)
            t.ok(f"{name}: pulled down, it is the edge, not the line", out["time"] == "" and near(now()["at"], at), (out, now()))
            out = drag(middle, 60, wide / 4, 0)
            t.ok(f"{name}: higher up, a drag is no seek", out["time"] == "" and near(now()["at"], at), (out, now()))
            t.ok(f"{name}: playing through all of it", not now()["paused"], now())
            sv.cmd({"do": "close", "id": tab})
    finally:
        t.done()
        sv.finish()
        server.shutdown()
        pages.cleanup()
    sys.exit(1 if t.failed else 0)


if __name__ == "__main__":
    main()
