#!/usr/bin/env python3
"""Spoof Mode's fullscreen lock and tab sharing, in the real app, hidden.

Build first (`./build.sh`), then `python3 Tests/spoof_lock_share.py`. Needs
the network (a real HTTPS page: sharing is refused anywhere else).

Fullscreen lock, only while sharing: the page is laid out at the display's full-screen size and
drawn scaled to fit the room it has, letterboxed — so innerWidth, the screen,
outerWidth and media queries all say the display's size, devicePixelRatio is
the display's, and resizing the window changes none of it (no resize event).

Tab sharing: getDisplayMedia from a real click on https://example.com, the
sheet answered by the run (bench spoof share=…): a live video track that
says what the sheet said (a full screen, or a tab), frames that are the page,
and Stop ending it on both sides.
"""
import json
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("spoof-lock-share")
SITE = "example.com"
PAGE = f"https://{SITE}/"
failures = []


def check(name, ok, detail=""):
    print(("ok   " if ok else "FAIL ") + name + (f"  ({detail})" if detail and not ok else ""), flush=True)
    if not ok:
        failures.append(name)


def ev(tab, js):
    return sv.cmd({"do": "eval", "id": tab, "js": js}).get("value")


def spoof(**f):
    return sv.cmd({"do": "spoof", **f})


def until(tab, js, seconds=10):
    end = time.time() + seconds
    while time.time() < end:
        value = ev(tab, js)
        if value:
            return value
        time.sleep(0.2)
    return ev(tab, js)


try:
    sv.setup()
    sv.launch()
    sv.cmd({"do": "pages", "on": True})
    spoof(site=SITE, on=True)
    tab = sv.cmd({"do": "open", "url": "about:blank"})["id"]
    sv.sp("select", id=tab)
    spoof(id=tab, occlusion=False)
    sv.cmd({"do": "go", "id": tab, "url": PAGE})
    sv.cmd({"do": "wait", "id": tab, "seconds": 25})
    time.sleep(1.5)

    # Not sharing: the page is laid out at its own size, nothing locked.
    check("no share: nothing locked", not any(l["id"] == tab for l in spoof()["locked"]), str(spoof()["locked"]))
    own = json.loads(ev(tab, "JSON.stringify({iw: innerWidth, sw: screen.width})"))
    check("no share: laid out at the window's size", own["iw"] == own["sw"], str(own))

    spoof(share="monitor")
    ev(tab, """(() => {
      window.__share = 'waiting';
      const b = document.createElement('button');
      b.id = 'share'; b.textContent = 'share';
      b.style.cssText = 'position:fixed;left:20px;top:20px;width:200px;height:80px;z-index:99999';
      b.onclick = () => navigator.mediaDevices.getDisplayMedia({video: true}).then(stream => {
        window.__stream = stream;
        const track = stream.getVideoTracks()[0];
        const v = document.createElement('video');
        v.muted = true; v.playsInline = true; v.srcObject = stream; v.play();
        window.__video = v;
        window.__share = JSON.stringify({ok: true, label: track.label, settings: track.getSettings(),
          caps: track.getCapabilities().displaySurface, state: track.readyState});
      }, e => { window.__share = 'error: ' + e.name + ': ' + e.message; });
      document.body.appendChild(b);
      return true; })()""")
    sv.cmd({"do": "tap", "id": tab, "selector": "#share"})
    result = until(tab, "window.__share !== 'waiting' && window.__share")
    check("share: getDisplayMedia from a click succeeds", isinstance(result, str) and result.startswith("{"), str(result))
    if isinstance(result, str) and result.startswith("{"):
        r = json.loads(result)
        check("share: reported as a full screen", r["settings"].get("displaySurface") == "monitor" and r["label"] == "screen:0:0", str(r))
        check("share: track is live", r["state"] == "live", str(r))
        check("share: the app shows it sharing", tab in spoof()["sharing"])
        time.sleep(2)
        pixels = ev(tab, """(() => { const v = window.__video; if (!v || !v.videoWidth) return 'no frames';
          const c = document.createElement('canvas'); c.width = v.videoWidth; c.height = v.videoHeight;
          const x = c.getContext('2d'); x.drawImage(v, 0, 0);
          const d = x.getImageData(0, 0, c.width, c.height).data; let lit = 0, n = 0;
          for (let i = 0; i < d.length; i += 4 * 97) { n++; if (d[i] + d[i+1] + d[i+2] > 60) lit++; }
          return c.width + 'x' + c.height + ' lit ' + Math.round(100 * lit / n) + '%'; })()""")
        check("share: frames arrive and show the page", isinstance(pixels, str) and "lit" in pixels
              and int(pixels.split("lit ")[1].rstrip("%")) > 20, str(pixels))
        # The lock, while sharing.
        time.sleep(1)
        state = spoof()
        lock = next((l for l in state["locked"] if l["id"] == tab), None)
        check("lock: the page is locked", lock is not None, str(state["locked"]))
        size = lock["size"] if lock else [0, 0]
        page = json.loads(ev(tab, """JSON.stringify({iw: innerWidth, ih: innerHeight, sw: screen.width, sh: screen.height,
            ow: outerWidth, oh: outerHeight, cw: document.documentElement.clientWidth, dpr: devicePixelRatio,
            mq: matchMedia('(min-width: ' + (screen.width - 1) + 'px)').matches, fs: !!document.fullscreenElement})"""))
        check("lock: innerWidth/innerHeight are the display's", [page["iw"], page["ih"]] == [int(size[0]), int(size[1])], f"{page} vs {size}")
        check("lock: screen is the display", [page["sw"], page["sh"]] == [int(size[0]), int(size[1])], str(page))
        check("lock: outer size is the display", [page["ow"], page["oh"]] == [int(size[0]), int(size[1])], str(page))
        check("lock: layout is the display's width", page["cw"] == int(size[0]), str(page))
        check("lock: media queries agree", page["mq"] is True, str(page))
        check("lock: devicePixelRatio is the display's", page["dpr"] in (1, 2, 3), str(page))
        check("lock: fullscreen reported", page["fs"] is True)
        if lock:
            frame, space = lock["frame"], lock["space"]
            aspect = size[0] / size[1]
            check("lock: page drawn in the display's shape", abs(frame[2] / frame[3] - aspect) < 0.02, f"{frame} {size}")
            check("lock: page fits the room it has", frame[2] <= space[0] + 0.5 and frame[3] <= space[1] + 0.5
                  and (abs(frame[2] - space[0]) < 1.5 or abs(frame[3] - space[1]) < 1.5), f"{frame} in {space}")
            check("lock: zoom lays it out at the display's size", abs(lock["zoom"] - frame[2] / size[0]) < 0.01, str(lock))

        ev(tab, """window.__resized = 0; addEventListener('resize', () => __resized++);
            onresize = () => __resized++;
            visualViewport.addEventListener('resize', () => __resized++); visualViewport.onresize = () => __resized++;
            window.__observed = []; new ResizeObserver(e => __observed.push(Math.round(e[0].contentRect.width) + 'x' + Math.round(e[0].contentRect.height))).observe(document.documentElement);
            window.__vv = visualViewport.width + 'x' + visualViewport.height; true""")
        before_size = lock["space"] if lock else None
        video_size = "window.__video.videoWidth + 'x' + window.__video.videoHeight"
        before_video = ev(tab, video_size)
        sv.cmd({"do": "resize", "width": 1100, "height": 760})
        time.sleep(1)
        after = json.loads(ev(tab, "JSON.stringify({iw: innerWidth, ih: innerHeight, sw: screen.width, r: __resized, vv: visualViewport.width + 'x' + visualViewport.height, vv0: __vv, ro: __observed})"))
        check("lock: a window resize changes nothing the page sees", [after["iw"], after["ih"]] == [page["iw"], page["ih"]]
              and after["r"] == 0 and after["vv"] == after["vv0"], str(after))
        after_video = ev(tab, video_size)
        check("share: resizing keeps the stream dimensions fixed", bool(before_video) and before_video != "0x0" and after_video == before_video,
              f"{before_video} -> {after_video}")
        check("lock: the document's size never changed (ResizeObserver)", len(set(after["ro"])) <= 1, str(after["ro"]))
        lock2 = next((l for l in spoof()["locked"] if l["id"] == tab), None)
        check("lock: the window really changed size", lock2 is not None and lock2["space"] != before_size, f"{before_size} -> {lock2}")
        check("lock: the page is fitted again to the new room", lock2 is not None and lock2["frame"] != lock["frame"]
              and abs(lock2["zoom"] - lock2["frame"][2] / size[0]) < 0.01, str(lock2))

        ev(tab, "window.__stream.getTracks().forEach(t => t.stop()); true")
        time.sleep(1)
        check("share: stopping the track ends the share in the app", tab not in spoof()["sharing"])

        # The share over: the lock lets go.
        time.sleep(1.5)
        check("share over: the lock lets go", not any(l["id"] == tab for l in spoof()["locked"]), str(spoof()["locked"]))
        back = json.loads(ev(tab, "JSON.stringify({iw: innerWidth, sw: screen.width})"))
        check("share over: laid out at the window's size again", back["iw"] == back["sw"] and back["iw"] < int(size[0]), str(back))

    # Again, reported as a single tab.
    spoof(share="browser")
    ev(tab, "window.__share = 'waiting'; true")
    sv.cmd({"do": "tap", "id": tab, "selector": "#share"})
    result = until(tab, "window.__share !== 'waiting' && window.__share")
    if isinstance(result, str) and result.startswith("{"):
        r = json.loads(result)
        check("share: reported as a tab", r["settings"].get("displaySurface") == "browser"
              and r["label"].startswith("web-contents-media-stream://"), str(r))
        sv.cmd({"do": "go", "id": tab, "url": PAGE + "?again"})
        sv.cmd({"do": "wait", "id": tab, "seconds": 20})
        time.sleep(1)
        check("share: navigating away ends it", tab not in spoof()["sharing"])
    else:
        check("share: reported as a tab", False, str(result))

    # Off: the lock lets go.
    spoof(site=SITE, on=False)
    time.sleep(3)
    check("off: the lock lets go", not any(l["id"] == tab for l in spoof()["locked"]))
    plain = json.loads(ev(tab, "JSON.stringify({iw: innerWidth, sw: screen.width})"))
    check("off: the page sees the real screen and its own size", plain["iw"] < plain["sw"], str(plain))
finally:
    sv.finish()

print()
print(f"{len(failures)} failed" if failures else "all passed")
sys.exit(1 if failures else 0)
