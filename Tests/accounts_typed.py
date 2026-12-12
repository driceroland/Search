#!/usr/bin/env python3
"""The list under a sign-in box narrows to what is typed in it.

Build first (`./build.sh`), then `python3 Tests/accounts_typed.py`. A hidden
probe, the split suite's harness: no window made or shown.

Typing part of an address into Google's first step left every account kept
for the site under the box, none of them like it. Three made-up accounts go
into this world's own keychain items through the CSV import, and are
forgotten at the end. Typed the way a page hears it: the box's value set and
an input event sent.
"""
import os
import sys
import threading
import time
from http.server import ThreadingHTTPServer, BaseHTTPRequestHandler
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("acc-typed")
PORT = 8813
USERS = ["anamaria@example.test", "mariana.k@example.test", "pixel.box@example.test"]

PAGES = {
    # Google's first step: the name box alone, marked for passkeys too.
    "/step1": '<form action="/step2"><input id="u" name="identifier" type="email" autocomplete="username webauthn">'
              '<button>Next</button></form>',
    "/both": '<form action="/done" method="post"><input id="u" name="user" type="text">'
             '<input id="p" name="password" type="password"><button>Sign in</button></form>',
    # A password step whose "show password" was pressed before the caret
    # came to the box: a plain text box, its words a password's.
    "/shown": '<form action="/done" method="post"><input id="p" name="user_password" type="text"'
              ' aria-label="Account password"><button>Sign in</button></form>',
    # Boxes shown in clear that take a secret all the same.
    "/pin": '<form action="/done" method="post"><input id="p" name="login_pin" type="text" inputmode="numeric">'
            '<button>Sign in</button></form>',
    "/late": '<form action="/done" method="post"><input id="p" name="login" type="text">'
             '<button>Sign in</button></form>',
    "/sifre": '<form action="/done" method="post"><label for="p">Şifre</label>'
              '<input id="p" name="login_key" type="text"><button>Sign in</button></form>',
}


class H(BaseHTTPRequestHandler):
    def do_GET(self):
        inner = PAGES.get(self.path.split("?")[0], "<p>done</p>")
        body = f"<!doctype html><title>sign in</title>{inner}".encode()
        self.send_response(200); self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(body))); self.end_headers(); self.wfile.write(body)

    def log_message(self, *a): pass


def acc(**f): return sv.cmd({"do": "accounts", **f})


def rows(r): return [x.get("login") for x in r.get("rows", [])] if r.get("shown") else None


def type_in(tab, box, text):
    sv.ev(tab, f"var b = document.getElementById('{box}'); b.value = {text!r}; "
               "b.dispatchEvent(new InputEvent('input', {bubbles: true})); true")
    time.sleep(0.5)
    return acc()


def main():
    t = sv.T()
    srv = ThreadingHTTPServer(("127.0.0.1", PORT), H)
    threading.Thread(target=srv.serve_forever, daemon=True).start()
    base = f"http://127.0.0.1:{PORT}"
    csv = f"{sv.SUPPORT}-seed.csv"
    try:
        sv.setup(); sv.launch()
        with open(csv, "w") as f:
            f.write("url,username,password\n" + "".join(f"{base}/,{u},made-up-{i}\n" for i, u in enumerate(USERS)))
        r = sv.cmd({"do": "import-file", "path": csv})
        t.ok("three made-up accounts in this world's keychain items", r.get("kept") == 3, r)

        a = sv.sp("open", url=f"{base}/step1")["resultID"]
        sv.sp("select", id=a); time.sleep(1.0)
        sv.ev(a, "document.getElementById('u').focus(); true"); time.sleep(0.8)
        r = acc()
        t.ok("nothing typed: every account", sorted(rows(r) or []) == sorted(USERS), r)
        r = type_in(a, "u", "MARI")
        t.ok("'MARI': the two with it in the name, the one starting with it first",
             rows(r) == ["mariana.k@example.test", "anamaria@example.test"], r)
        r = type_in(a, "u", "zoe")
        t.ok("nothing like it: no list", r.get("shown") is False, r)
        r = type_in(a, "u", "")
        t.ok("emptied: every account again", sorted(rows(r) or []) == sorted(USERS), r)
        r = type_in(a, "u", "pix")
        t.ok("'pix': that one alone", rows(r) == ["pixel.box@example.test"], r)
        time.sleep(0.6)
        acc(pick=0); time.sleep(0.6)
        v = sv.ev(a, "document.getElementById('u').value")
        t.ok("a pick from the narrowed list fills its name", v == "pixel.box@example.test", v)

        # A password box: what is typed there narrows nothing.
        b = sv.sp("open", url=f"{base}/both")["resultID"]
        sv.sp("select", id=b); time.sleep(1.0)
        sv.ev(b, "document.getElementById('p').focus(); true"); time.sleep(0.8)
        r = type_in(b, "p", "mari")
        t.ok("a password typed: every account still", sorted(rows(r) or []) == sorted(USERS), r)
        c = sv.sp("open", url=f"{base}/shown")["resultID"]
        sv.sp("select", id=c); time.sleep(1.0)
        sv.ev(c, "document.getElementById('p').focus(); true"); time.sleep(0.8)
        before = acc()
        r = type_in(c, "p", "mari")
        t.ok("a password shown in clear: what is typed narrows nothing", rows(r) == rows(before), [before, r])
        # A PIN, dots drawn once the caret is in, a password in Turkish.
        for path, what, after in [("/pin", "a PIN", ""), ("/late", "a box masked after the caret came",
                                  "document.getElementById('p').style.webkitTextSecurity = 'disc'; true"),
                                  ("/sifre", "Şifre", "")]:
            d = sv.sp("open", url=f"{base}{path}")["resultID"]
            sv.sp("select", id=d); time.sleep(1.0)
            sv.ev(d, "document.getElementById('p').focus(); true"); time.sleep(0.8)
            if after: sv.ev(d, after); time.sleep(0.3)
            before = acc()
            r = type_in(d, "p", "mari")
            t.ok(f"{what}: every account, what is typed narrows nothing", sorted(rows(before) or []) == sorted(USERS) and rows(r) == rows(before), [before, r])
    finally:
        try:
            r = acc(forget=True)
            t.ok("this world's made-up accounts forgotten", r.get("kept") == 0, r)
        except Exception as e:
            t.ok("this world's made-up accounts forgotten", False, e)
        if os.path.exists(csv): os.remove(csv)
        srv.shutdown(); srv.server_close()
        t.done(); sv.finish()
    sys.exit(1 if t.failed else 0)


if __name__ == "__main__":
    main()
