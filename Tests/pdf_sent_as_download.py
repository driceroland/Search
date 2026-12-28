#!/usr/bin/env python3
"""A PDF a site sends as a file to save, viewed in a tab instead (#672).

Settings › General › Downloads › PDFs sent as downloads: Save, as ever, Ask
each time, or Open in a tab. The site is asked once whatever becomes of it,
which this counts, and the PDF, a blue sheet, is checked as drawn, not only
as a tab with the right address.

Build first (`./build.sh debug`), then `python3 Tests/pdf_sent_as_download.py`.
It uses the split suite's harness: started hidden, no window shown,
everything removed afterwards. The question is answered for here (`downloads-rows`
with `twice`) and never comes up: the sheet itself, after a real click, is
SentPDFTabTests'. The save sheet's View in a Tab button is tried by hand.
"""
import subprocess
import sys
import tempfile
import time
from collections import Counter
from http.server import BaseHTTPRequestHandler
from pathlib import Path
from urllib.parse import urlparse

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("pdf-sent")


def paper():
    """An A4 PDF, blue all over."""
    draw = b"0 0 1 rg 0 0 595 842 re f"
    out, at = b"%PDF-1.4\n", []
    for n, body in enumerate([b"<< /Type /Catalog /Pages 2 0 R >>", b"<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
                              b"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Contents 4 0 R >>",
                              b"<< /Length %d >>\nstream\n%s\nendstream" % (len(draw), draw)], 1):
        at.append(len(out))
        out += b"%d 0 obj\n%s\nendobj\n" % (n, body)
    return (out + b"xref\n0 5\n0000000000 65535 f \n" + b"".join(b"%010d 00000 n \n" % o for o in at)
            + b"trailer\n<< /Size 5 /Root 1 0 R >>\nstartxref\n%d\n%%%%EOF\n" % len(out))


PDF = paper()
ASKED = Counter()
# A page until its file is ready, as an export's is.
READY = []
STYLE = 'style="display:block;font-size:20px;line-height:36px;padding:0 20px"'
LINKS = [("redirect", "/to", ""), ("next", "/next", ""), ("zip", "/file.zip", ""), ("attr", "/attr.pdf", "download")]
LINKS += [(id, f"/{id}.pdf", "") for id in "link once both0 binary shy fake cut kept behind little big second".split()]
LINKS += [(id, f"/{id}.pdf", "target=_blank") for id in "blank fakeblank cutblank slow one two stay".split()]
PAGE = "<title>page</title>" + "".join(f"<a id={id} href='{href}' {more} {STYLE}>{id}</a>" for id, href, more in LINKS) + (
    f"<form method=post action=/form.pdf><button id=form {STYLE}>form</button></form>"
    f"<button id=opened {STYLE} onclick=\"const w=window.open('');setTimeout(()=>w.location='/opened.pdf',300)\">opened</button>"
    f"<button id=many {STYLE} onclick=\"const w=window.open('');for(let i=0;i<4;i++)setTimeout(()=>w.location='/many'+i+'.pdf',300+400*i)\">many</button>"
    f"<button id=frame {STYLE} onclick=\"const f=document.createElement('iframe');f.hidden=true;f.src='/frame.pdf';document.body.append(f)\">frame</button>")


class Site(BaseHTTPRequestHandler):
    def do_POST(self):
        self.rfile.read(int(self.headers.get("Content-Length") or 0))
        self.do_GET()

    def do_GET(self):
        path = urlparse(self.path).path
        ASKED[path] += 1
        head, body = {}, PDF
        if path == "/to":
            self.send_response(302)
            self.send_header("Location", "/redirected.pdf")
            self.send_header("Content-Length", "0")
            self.end_headers()
            return
        if path == "/once.pdf" and ASKED[path] > 1:
            self.send_error(410)
            return
        if path.endswith(".pdf") or path.endswith(".zip") or path in READY:
            binary = path in ("/binary.pdf", "/file.zip")
            name = path[1:] if "." in path else f"{path[1:]}.pdf"
            head = {"Content-Type": "application/octet-stream" if binary else "application/pdf",
                    "Content-Disposition": f'attachment; filename="{name}"'}
            if path.startswith("/fake"):
                body = b"<!doctype html><title>Sign in</title>Your session has ended."
        else:
            head = {"Content-Type": "text/html"}
            script = "<script>setTimeout(()=>location='/itself.pdf',400)</script>" if path == "/itself" else ""
            body = ("<!doctype html><meta charset=utf-8>" + (PAGE if path == "/page" else f"<title>{path}</title><p>{path}") + script).encode()
        size = 200 << 20 if path == "/big.pdf" else len(body) * (2 if path.startswith("/cut") else 1)
        self.send_response(200)
        for name, value in {**head, "Content-Length": str(size)}.items():
            self.send_header(name, value)
        self.end_headers()
        if path.startswith("/slow"):
            self.wfile.write(body[:200])
            time.sleep(4)
            body = body[200:]
        self.wfile.write(body)

    def log_message(self, *a):
        pass


sv.srv.RequestHandlerClass = Site


def until(check, within=8):
    """What `check` says as soon as it is something, or at last."""
    end = time.time() + within
    while not (said := check()) and time.time() < end:
        time.sleep(0.1)
    return said


def rows(**kw):
    return sv.cmd({"do": "downloads-rows", **kw})


def state():
    return sv.sp("state")


def tab(path, but=None):
    """The tab at `path`. `but`, the one a link was clicked in, which says the
    link's address too for a moment, until its answer turns out a download."""
    return next((x["id"] for x in state()["tabs"] if urlparse(x["url"]).path == path and x["id"] != but), None)


def info(id):
    return next((x for x in sv.cmd({"do": "tabs"})["tabs"] if x["id"] == id), {})


def saved():
    folder = Path(sv.SUPPORT) / "Downloads"
    return sorted(p.name for p in folder.iterdir()) if folder.exists() else []


def folders(pids):
    """These copies of Search's own temporary folders. Another's, and a unit
    test's, have the same name but for the number."""
    return [d for pid in pids for d in Path(tempfile.gettempdir()).glob(f"office-import-{pid}-*")]


def left():
    """Files on their way to a tab: none, once it is there or isn't coming."""
    return [str(f) for d in folders(sv.pids()) for f in d.rglob("*")]


def tap(id, sel, **how):
    if state()["activeID"] != id:
        sv.sp("select", id=id)
        time.sleep(0.3)
    sv.cmd({"do": "tap", "id": id, "selector": f"#{sel}", **how})


def blue(id):
    """How much of the tab, as the bench pictures it, is the PDF's blue."""
    png = f"{sv.SUPPORT}/sheet.png"
    sv.cmd({"do": "shot", "id": id, "path": png, "width": 200})
    subprocess.run(["sips", "-s", "format", "bmp", png, "--out", png + ".bmp"], capture_output=True)
    data = Path(png + ".bmp").read_bytes()
    step = int.from_bytes(data[28:30], "little") // 8
    dots = [data[i:i + 3] for i in range(int.from_bytes(data[10:14], "little"), len(data) - 2, step)]
    return sum(b > 200 and g < 90 and r < 90 for b, g, r in dots) / len(dots)


def there(id):
    """Whether the PDF is there to see by now."""
    try:
        return blue(id) > 0.1
    except RuntimeError:
        # Not loading yet, as a tab just brought back: no page to picture.
        return False


def drawn(id):
    return bool(id) and bool(until(lambda: there(id)))


def setting(choice):
    subprocess.run(["defaults", "write", sv.SUITE, "downloads.pdfs", "-string", choice])


def close(*ids):
    for id in ids:
        if id:
            sv.sp("close", id=id)


def quiet():
    """Nothing coming in, for long enough that nothing more is about to."""
    until(lambda: not rows()["rows"])
    time.sleep(0.4)


def on_a_tab(t):
    setting("tab")
    sv.launch()
    page = sv.page("page")

    for sel, path, what in [("link", "/link.pdf", "a link"), ("form", "/form.pdf", "a form's answer"),
                            ("once", "/once.pdf", "a link that works once"), ("redirect", "/redirected.pdf", "a redirect"),
                            ("binary", "/binary.pdf", "one sent as a plain file"), ("blank", "/blank.pdf", "a link to a new tab")]:
        before = len(state()["tabs"])
        tap(page, sel)
        shown = until(lambda: tab(path, but=page))
        t.ok(f"{what}: shown in a tab, under its own address", drawn(shown), (shown, state()["tabs"]))
        t.ok(f"{what}: one tab more, in front, the page as it was",
             len(state()["tabs"]) == before + 1 and state()["activeID"] == shown and tab("/page") == page)
        t.ok(f"{what}: its site asked once", ASKED[path] == 1, ASKED[path])
        if sel != "once":
            close(shown)
    t.ok("nothing saved, listed or left over", not saved() and not rows()["rows"] and not rows()["completed"] and not left(),
         (saved(), rows(), left()))

    before = len(state()["tabs"])
    tap(page, "opened")
    shown = until(lambda: next((x["id"] for x in state()["tabs"] if x["url"].endswith("/opened.pdf") and there(x["id"])), None))
    t.ok("a window a script opened first: shown", shown and ASKED["/opened.pdf"] == 1, state()["tabs"])
    close(*[x["id"] for x in state()["tabs"][before:]])
    tap(page, "many")
    until(lambda: len(saved()) == 3)
    quiet()
    many = [x["url"][-9:] for x in state()["tabs"] if "/many" in x["url"] and drawn(x["id"])]
    t.ok("four from one click: one shown, the others saved", many == ["many0.pdf"] and saved() == ["many1.pdf", "many2.pdf", "many3.pdf"],
         (state()["tabs"], saved()))
    close(*[x["id"] for x in state()["tabs"] if "/many" in x["url"]])

    tap(page, "both0", mods=["cmd"])
    sv.ev(page, "setTimeout(() => location = '/both1.pdf', 300)")
    t.ok("a ⌘-click whose page goes to another: one shown, the other saved", until(lambda: "both1.pdf" in saved())
         and drawn(tab("/both0.pdf")) and not tab("/both1.pdf"), (state()["tabs"], saved()))
    close(tab("/both0.pdf"))
    before = len(state()["tabs"])

    tap(page, "behind", mods=["cmd"])
    shown = until(lambda: tab("/behind.pdf", but=page))
    t.ok("⌘-click: shown behind the page", drawn(shown) and state()["activeID"] == page and len(state()["tabs"]) == before + 1, state()["tabs"])
    close(shown)
    # ⌘ held, so that the page is still in front for the second click.
    tap(page, "one", mods=["cmd"])
    tap(page, "two", mods=["cmd"])
    both = until(lambda: all(ids := [tab(f"/{n}.pdf", but=page) for n in ("one", "two")]) and ids) or []
    t.ok("two at once: both shown", len(both) == 2 and all(drawn(id) for id in both), state()["tabs"])
    close(*both)

    # A small window's links stay in it.
    sv.cmd({"do": "little", "what": f"{sv.BASE}/page"})
    little = lambda js: sv.cmd({"do": "eval", "little": True, "js": js}).get("value")
    until(lambda: little("document.title") == "page")
    sv.cmd({"do": "tap", "little": True, "selector": "#little"})
    t.ok("from a small window: shown in it", until(lambda: little("document.contentType") == "application/pdf")
         and ASKED["/little.pdf"] == 1 and not tab("/little.pdf"), state()["tabs"])
    sv.cmd({"do": "little", "what": "close"})

    # Still coming in as you look elsewhere and come back.
    tap(page, "slow")
    slow = [until(lambda: ASKED["/slow.pdf"] and state()["activeID"]), sv.cmd({"do": "open", "url": f"{sv.BASE}/slowtyped.pdf"})["id"]]
    for id in (page, slow[0], page, slow[1]):
        sv.sp("select", id=id)
        time.sleep(0.3)
    t.ok("a slow one: its tab waits for it", drawn(slow[0]) and drawn(slow[1]), state()["tabs"])
    t.ok("a slow one: its site asked once", ASKED["/slow.pdf"] == ASKED["/slowtyped.pdf"] == 1, ASKED)
    close(*slow)

    # An address given to a tab: shown in that tab, and Reload Page there.
    typed = sv.cmd({"do": "open", "url": f"{sv.BASE}/typed.pdf"})["id"]
    t.ok("an address opened: shown in its own tab", drawn(typed) and tab("/typed.pdf") == typed, info(typed))
    sv.ev(typed, "window.mark = 1")
    sv.cmd({"do": "reload"})
    t.ok("Reload draws it again", until(lambda: sv.ev(typed, "window.mark ? 0 : 1")) and drawn(typed), info(typed))
    t.ok("and its site was asked once in all", ASKED["/typed.pdf"] == 1, ASKED["/typed.pdf"])
    close(typed)

    # Back, and sleep then wake, on the link that works once.
    once = tab("/once.pdf")
    sv.sp("select", id=once)
    sv.cmd({"do": "go", "id": once, "url": f"{sv.BASE}/next"})
    until(lambda: info(once)["title"] == "/next")
    sv.ev(once, "history.back()")
    t.ok("Back draws it again", until(lambda: tab("/once.pdf") == once) and drawn(once), info(once))
    sv.sp("select", id=page)
    said = sv.cmd({"do": "sleep", "id": once, "hand": True})
    sv.sp("select", id=once)
    t.ok("slept and woken, it is drawn again", said["asleep"] and drawn(once), (said, info(once)))
    t.ok("and is in its history once", sv.ev(once, "history.length") == 1, sv.ev(once, "history.length"))
    t.ok("and its site was asked once in all", ASKED["/once.pdf"] == 1, ASKED["/once.pdf"])
    close(once)

    # Its window closed on the way, another still open: the file isn't lost.
    windows = lambda **kw: sv.cmd({"do": "windows", **kw})
    windows(action="new")
    sv.cmd({"do": "open", "url": f"{sv.BASE}/slowgone.pdf", "window": 2})
    until(lambda: ASKED["/slowgone.pdf"] and left())
    windows(action="close", n=2)
    t.ok("its window closed on the way: saved and listed", until(lambda: "slowgone.pdf" in saved()) and not tab("/slowgone.pdf")
         and until(lambda: "slowgone.pdf" in str(rows()["completed"])) and not left(), (saved(), rows(), left(), windows()))

    # What is no PDF, or never arrives whole.
    before = len(state()["tabs"])
    tap(page, "fake")
    t.ok("a page under a PDF's name is a file in Downloads", until(lambda: "fake.pdf" in saved()), saved())
    tap(page, "fakeblank")
    t.ok("and its waiting tab closes", until(lambda: "fakeblank.pdf" in saved() and len(state()["tabs"]) == before), state()["tabs"])
    t.ok("each asked for once", ASKED["/fake.pdf"] == ASKED["/fakeblank.pdf"] == 1, ASKED)
    for sel in ("cut", "cutblank"):
        tap(page, sel)
        until(lambda: ASKED[f"/{sel}.pdf"])
        quiet()
    t.ok("one cut short leaves no tab, no file and nothing behind",
         until(lambda: len(state()["tabs"]) == before) and not any(n.startswith("cut") for n in saved()) and not left(),
         (state()["tabs"], saved(), left()))

    # What stays a download.
    kept = len(rows()["completed"])
    for sel, name in [("attr", "attr.pdf"), ("frame", "frame.pdf"), ("zip", "file.zip")]:
        tap(page, sel)
        t.ok(f"{name} is saved as ever", until(lambda: name in saved()) and len(state()["tabs"]) == before, saved())
    t.ok("and listed", until(lambda: len(rows()["completed"]) == kept + 3), rows()["completed"])
    itself = sv.page("itself")
    t.ok("one a page sends by itself is saved as ever", until(lambda: "itself.pdf" in saved()) and not tab("/itself.pdf"), saved())
    close(itself)
    export = sv.page("export")
    sv.sp("select", id=page)
    slept = sv.cmd({"do": "sleep", "id": export, "hand": True}).get("asleep")
    sv.sp("select", id=export)
    until(lambda: info(export).get("title") == "/export" and not info(export).get("asleep") and not info(export).get("loading"))
    READY.append("/export")
    sv.ev(export, "setTimeout(() => location.replace(location.href), 100)")
    t.ok("so is one a page that was asleep sends by itself", until(lambda: "export.pdf" in saved()) and slept and not blue(export) > 0.1,
         (slept, saved(), info(export)))
    close(export)
    tap(page, "big")
    t.ok("one over 100 MB is a download, with its row",
         until(lambda: any(r["name"] == "big.pdf" for r in rows()["rows"]) or "Download failed" in str(rows())) and not tab("/big.pdf"), rows())

    # A private tab.
    shy = sv.cmd({"do": "open", "url": f"{sv.BASE}/page", "private": True})["id"]
    until(lambda: info(shy).get("title") == "page")
    files, listed = saved(), rows()["completed"]
    tap(shy, "shy")
    shown = until(lambda: tab("/shy.pdf", but=shy))
    t.ok("from a private tab: a private tab", drawn(shown) and info(shown).get("shy") is True, info(shown))
    t.ok("from a private tab: nothing saved, listed or left", saved() == files and rows()["completed"] == listed and not left(),
         (saved(), rows(), left()))
    ran = sv.pids()
    t.ok("a folder of its own while it runs", folders(ran), ran)
    sv.quit()
    t.ok("nothing is left at quit", not folders(ran), folders(ran))


def asked_each_time(t):
    ASKED.clear()
    setting("ask")
    sv.launch()
    page = sv.page("page")
    files = saved()

    rows(twice="view")
    tap(page, "link")
    shown = until(lambda: tab("/link.pdf", but=page))
    t.ok("View: shown", drawn(shown), state()["tabs"])
    r = rows()
    t.ok("View: asked once, nothing saved or listed", r["asked"] == ["View or download “link.pdf”?"] and saved() == files and not r["rows"], r)
    close(shown)

    before = len(state()["tabs"])
    rows(twice="cancel")
    tap(page, "stay")
    until(lambda: len(rows()["asked"]) == 2)
    t.ok("Cancel: no tab, no file, no row", until(lambda: len(state()["tabs"]) == before and not rows()["rows"]) and saved() == files,
         (state()["tabs"], saved()))

    rows(twice="again")
    tap(page, "second")
    t.ok("Download: saved, and no tab", until(lambda: "second.pdf" in saved()) and not tab("/second.pdf"), saved())
    quiet()
    tap(page, "second")
    t.ok("already in Downloads: one question, not two",
         until(lambda: len(saved()) == len(files) + 2) and len(rows()["asked"]) == 4, (saved(), rows()["asked"]))
    t.ok("each asked for once a click", ASKED["/link.pdf"] == ASKED["/stay.pdf"] == 1 and ASKED["/second.pdf"] == 2, ASKED)
    asked = len(rows()["asked"])
    for sel, name in [("attr", "attr"), ("frame", "frame"), ("zip", "file")]:
        n = len(saved())
        tap(page, sel)
        until(lambda: len(saved()) == n + 1)
    said = rows()["asked"][asked:]
    t.ok("<a download>, a hidden frame and a ZIP: never View", not any(q.startswith("View") for q in said), said)
    asked = len(rows(twice="view")["asked"])
    tap(page, "many")
    until(lambda: ASKED["/many3.pdf"])
    shown = until(lambda: tab("/many0.pdf", but=page))
    said = [q for q in rows()["asked"][asked:] if q.startswith("View")]
    t.ok("four from one click: View or download asked once", drawn(shown) and said == ["View or download “many0.pdf”?"],
         (said, state()["tabs"]))
    close(*[x["id"] for x in state()["tabs"] if "/many" in x["url"]])

    # Closed and brought back, and after a relaunch: asked for again, as
    # any page is, but you aren't.
    rows(twice="view")
    tap(page, "kept")
    shown = until(lambda: tab("/kept.pdf", but=page))
    drawn(shown)
    asked = len(rows()["asked"])
    close(shown)
    sv.sp("reopen")
    shown = until(lambda: tab("/kept.pdf"))
    t.ok("⇧⌘T: shown again in the same tab, no question",
         drawn(shown) and [x["url"] for x in state()["tabs"]].count(f"{sv.BASE}/kept.pdf") == 1 and len(rows()["asked"]) == asked,
         (state()["tabs"], rows()["asked"]))
    before = len(state()["tabs"])
    sv.sp("save")
    sv.quit()
    sv.launch()
    shown = until(lambda: tab("/kept.pdf"))
    sv.sp("select", id=shown)
    t.ok("after a relaunch: shown in its tab, no question", drawn(shown) and len(state()["tabs"]) == before and not rows()["asked"],
         (state()["tabs"], rows()["asked"]))
    t.ok("its site asked once each time", ASKED["/kept.pdf"] == 3, ASKED["/kept.pdf"])
    sv.quit()


def on_save(t):
    ASKED.clear()
    setting("save")
    sv.launch()
    page = sv.page("page")
    rows(twice="again")
    before, files = len(state()["tabs"]), len(saved())
    for n, sel in enumerate(("form", "blank", "redirect"), 1):
        tap(page, sel)
        until(lambda: len(saved()) == files + n)
    t.ok("Save: three files, no question, no tab", len(saved()) == files + 3 and not rows()["asked"]
         and until(lambda: len(state()["tabs"]) == before), (saved(), rows()["asked"], state()["tabs"]))
    t.ok("Save: no temporary file or folder", not folders(sv.pids()), folders(sv.pids()))


def main():
    t = sv.T()
    try:
        sv.setup()
        for part in (on_a_tab, asked_each_time, on_save):
            part(t)
    finally:
        sv.finish()
        t.done()
    return 1 if t.failed else 0


if __name__ == "__main__":
    sys.exit(main())
