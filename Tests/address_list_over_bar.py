#!/usr/bin/env python3
"""The address above the page: its suggestions hang over the bookmarks bar
(idea 1509), in a hidden probe.

Build first (`./build.sh`), then `python3 Tests/address_list_over_bar.py`.
A world of its own (split_view.py's harness), started hidden; the window is
pictured from its layers, staged off every screen (bench `layershot`),
nothing shown. With the address above the page and the bookmarks bar under
it, the list under the field opened under the bar: the bar's folders drew
over its first row and took the click meant for it. Checked where the bar
has a bookmark and the first row has nothing: the list's ground, plain.
"""
import os
import subprocess
import sys
import tempfile
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("addr-over-bar")


def netscape(nodes):
    def items(nodes):
        out = []
        for n in nodes:
            if isinstance(n, tuple):
                out += [f"<DT><H3>{n[0]}</H3>", "<DL><p>"] + items(n[1]) + ["</DL><p>"]
            else:
                out.append(f'<DT><A HREF="{n}">{n.split("/")[-1]}</A>')
        return out
    return "\n".join(["<!DOCTYPE NETSCAPE-Bookmark-file-1>", "<DL><p>"] + items(nodes) + ["</DL><p>"])


def main():
    from PIL import Image
    t = sv.T()
    try:
        sv.setup(sidebar=True, **{"address.shown": True, "bookmarks.bar": True, "privacy.httpsFirst": False})
        subprocess.run(["defaults", "write", sv.SUITE, "address.place", "page"])
        sv.launch()
        with tempfile.NamedTemporaryFile("w", suffix=".html", delete=False) as f:
            f.write(netscape([("Folder One", ["https://example.com/a"]), ("Folder Two", ["https://example.com/b"]),
                              "https://example.com/c"]))
        sv.cmd({"do": "import-file", "path": f.name})
        os.remove(f.name)
        sv.cmd({"do": "resize", "width": 1200, "height": 760, "steps": 1})
        sv.page("one")
        sv.cmd({"do": "ui", "inline": True})
        time.sleep(0.5)
        sv.cmd({"do": "field", "text": "exam"})
        time.sleep(1.5)
        s = sv.cmd({"do": "suggest"})
        t.ok("the field is open in the row, with suggestions", s.get("editing") and len(s.get("offers", [])) >= 3, s.get("offers"))
        path = os.path.join(sv.SUPPORT, "over-bar")
        shot = sv.cmd({"do": "layershot", "path": path, "wide": True, "stage": True, "frames": 1})
        im = Image.open(shot["frames"][0]["file"]).convert("RGB")
        k = shot["scale"]
        # The bar's last bookmark, "c", sits about 483–510 points across and
        # 52–66 down, under the first row's empty middle.
        box = [im.getpixel((int(x * k), int(y * k))) for x in range(483, 511, 2) for y in range(52, 67, 2)]
        spread = max(max(p[i] for p in box) - min(p[i] for p in box) for i in range(3))
        t.ok("the list is over the bar: plain ground where the bar has a bookmark", spread < 24, spread)
    finally:
        sv.finish()
    t.done()
    sys.exit(1 if t.failed else 0)


if __name__ == "__main__":
    main()
