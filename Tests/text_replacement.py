#!/usr/bin/env python3
"""Text replacements in pages, checked in a hidden probe.

Build first (`./build.sh`), then run `python3 Tests/text_replacement.py`.

WebKit keeps its text checker's switches in the app's *standard* defaults,
the domain named by the bundle id, which a probe of the real app shares with
the Search someone is using: turning Text Replacement off here would turn it
off there. So the build is copied, under a bundle id of its own, and the copy
runs hidden in a world of its own (SEARCH_PROBE). Its settings, its standard
defaults, its WebKit folders and the copy itself are removed afterwards.

What is typed is the shortcut macOS puts in every Mac's Text Replacements,
"omw" → "On my way!", read here and never written: a Mac without it skips
that check. Nothing here makes, shows or brings forward a window.

Boxes with spellcheck="false", which WebKit's checker skips, are Search's own
to do (TextReplacer.swift): a plain textarea, an editable box, one that keeps
its own text and selection as Lexical does, one that refuses every edit but
typing; and the boxes that must be left alone.
"""

import hashlib
import json
import os
import shutil
import socket
import sqlite3
import subprocess
import sys
import tempfile
import threading
import time
from http.server import ThreadingHTTPServer, BaseHTTPRequestHandler
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
BUILT = ROOT / "build" / "Search.app"
HOME = os.path.expanduser("~")
ID = "com.officecommun.search.textcheck"
W = f"tr-{hashlib.sha1(str(ROOT).encode()).hexdigest()[:8]}"
SUPPORT = f"{HOME}/Library/Application Support/Search ({W})"
SUITE = f"com.officecommun.search.test.{W}"
SOCK = f"{SUPPORT}/bench.sock"
COPY = Path(tempfile.mkdtemp(prefix="tr-probe-")) / "Search.app"
EXE = str(COPY / "Contents" / "MacOS" / "Search")

PAGE = b"""<!doctype html><title>typing</title>
<style>[contenteditable] { white-space: pre-wrap; border: 1px solid }</style>
<input id=i autocomplete=off><textarea id=t></textarea>
<textarea id=ac autocorrect=off></textarea>
<textarea id=n spellcheck=false autocorrect=off autocomplete=off></textarea>
<div id=c contenteditable spellcheck=false></div>
<div id=l contenteditable spellcheck=false></div>
<div id=r contenteditable spellcheck=false></div>
<input id=x spellcheck=false>
<textarea id=p spellcheck=false autocomplete="current-password"></textarea>
<textarea id=m spellcheck=false style="font-family: Menlo, monospace"></textarea>
<div class=cm-editor><div id=cm contenteditable spellcheck=false></div></div>
<script>
const $ = id => document.getElementById(id);
window.sent = []; window.edits = [];
for (const id of ['n', 'c']) {
  $(id).addEventListener('input', e => edits.push([id, e.inputType, e.data]));
  $(id).addEventListener('keydown', e => { if (e.key === 'Enter') { e.preventDefault(); sent.push($(id).value ?? $(id).textContent); } });
}
// Its own text and selection: every edit cancelled, applied to its copy, and
// the box drawn again a microtask later. The selection is only ever read on
// selectionchange, never from the edit.
window.own = { text: '', from: 0, to: 0 };
const draw = () => queueMicrotask(() => {
  $('l').innerHTML = '<p><span></span></p>';
  const span = $('l').querySelector('span'); span.textContent = own.text;
  if (span.firstChild) getSelection().collapse(span.firstChild, own.from); else getSelection().collapse(span, 0);
});
document.addEventListener('selectionchange', () => {
  const s = getSelection();
  if (!$('l').contains(s.anchorNode) || s.anchorNode.nodeType !== 3) return;
  own.from = Math.min(s.anchorOffset, s.focusOffset); own.to = Math.max(s.anchorOffset, s.focusOffset);
});
$('l').addEventListener('beforeinput', e => {
  e.preventDefault();
  if (e.inputType !== 'insertText') return;
  own.text = own.text.slice(0, own.from) + e.data + own.text.slice(own.to);
  own.from = own.to = own.from + e.data.length;
  draw();
});
$('l').addEventListener('keydown', e => { if (e.key === 'Enter') { e.preventDefault(); sent.push(own.text); } });
// Takes one letter at a time and nothing else.
$('r').addEventListener('beforeinput', e => { if ((e.data || '').length !== 1) e.preventDefault(); });
</script>"""
class H(BaseHTTPRequestHandler):
    def do_GET(self):
        self.send_response(200); self.send_header("Content-Type", "text/html")
        self.send_header("Content-Length", str(len(PAGE))); self.end_headers(); self.wfile.write(PAGE)
    def log_message(self, *a): pass
srv = None
for port in range(8820, 8826):
    try: srv = ThreadingHTTPServer(("127.0.0.1", port), H); break
    except OSError: continue
if not srv: sys.exit("no free port in 8820–8825")
threading.Thread(target=srv.serve_forever, daemon=True).start()
BASE = f"http://127.0.0.1:{srv.server_port}"

def omw():
    """The Mac's own "omw", if it still has it — read only."""
    db = f"{HOME}/Library/KeyboardServices/TextReplacements.db"
    try:
        with sqlite3.connect(f"file:{db}?mode=ro", uri=True) as c:
            row = c.execute("select ZPHRASE from ZTEXTREPLACEMENTENTRY where ZSHORTCUT='omw' and (ZWASDELETED is null or ZWASDELETED=0)").fetchone()
            return row[0] if row else None
    except sqlite3.Error:
        return None

def ours():
    """Only the copy this run made, by its own path."""
    out = subprocess.run(["pgrep", "-f", EXE], capture_output=True, text=True).stdout.split()
    return out

def wipe():
    subprocess.run(["rm", "-rf", SUPPORT])
    for domain in (SUITE, ID):
        subprocess.run(["defaults", "delete", domain], capture_output=True)
    for folder in ("WebKit", "Caches", "HTTPStorages", "Saved Application State"):
        name = f"{ID}.savedState" if folder == "Saved Application State" else ID
        subprocess.run(["rm", "-rf", f"{HOME}/Library/{folder}/{name}"])
    subprocess.run(["rm", "-f", f"{HOME}/Library/Preferences/{ID}.plist", f"{HOME}/Library/Preferences/{SUITE}.plist"])

def make_copy():
    shutil.copytree(BUILT, COPY, symlinks=True)
    plist = str(COPY / "Contents" / "Info.plist")
    subprocess.run(["plutil", "-replace", "CFBundleIdentifier", "-string", ID, plist], check=True)
    (COPY / "Contents" / "embedded.provisionprofile").unlink(missing_ok=True)
    subprocess.run(["codesign", "--force", "--deep", "-s", "-", "--entitlements", str(ROOT / "Search.entitlements"), str(COPY)],
                   check=True, capture_output=True)

def cmd(req):
    with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as c:
        c.settimeout(30); c.connect(SOCK); c.sendall(json.dumps(req).encode() + b"\n")
        data = b""
        while True:
            ch = c.recv(65536)
            if not ch: break
            data += ch
    return json.loads(data.split(b"\n", 1)[0] or b"{}")

def ev(id, js): return cmd({"do": "eval", "id": id, "js": js}).get("value")

class T:
    passed = failed = 0
    def ok(self, name, cond, extra=""):
        if cond: self.passed += 1; print(f"  ok   {name}")
        else: self.failed += 1; print(f"  FAIL {name} {extra}")

def typed(t, tab, field, text):
    ev(tab, f"(() => {{ const f = document.getElementById('{field}'); f.value = ''; f.focus(); return document.activeElement.id }})()")
    cmd({"do": "key", "id": tab, "text": text})
    time.sleep(1)
    return ev(tab, f"document.getElementById('{field}').value")

def pressed(tab, field, text, clear=True):
    """Typed as a hand does, a key at a time, into any of the page's boxes."""
    if clear:
        ev(tab, f"(() => {{ const f = $('{field}'); if ('value' in f) f.value = ''; else f.textContent = ''; own.text = ''; own.from = own.to = 0; f.blur(); f.focus() }})()")
    else:
        ev(tab, f"$('{field}').focus()")
    for ch in text:
        if ch == "\r": cmd({"do": "key", "id": tab, "text": ch, "code": 36})
        else: cmd({"do": "key", "id": tab, "text": ch})
    time.sleep(0.3)
    return (ev(tab, f"$('{field}').value ?? $('{field}').textContent") or "").replace("\u00a0", " ")

def unchecked(t, tab, phrase):
    """spellcheck="false", with text replacement on."""
    print("  autocorrect=off with spell checking on, WebKit's own:", repr(pressed(tab, "ac", "omw ")))
    for field, what in (("n", "textarea"), ("c", "editable box"), ("l", "editor with a text of its own")):
        value = pressed(tab, field, "hi omw x")
        t.ok(f"no spell checking, {what} → {value!r}", value == f"hi {phrase} x", str(ev(tab, "JSON.stringify([own, edits])")))
        value = pressed(tab, field, "omw\r")
        t.ok(f"Return in the {what} sends the phrase", ev(tab, "sent.at(-1)") == phrase, str(ev(tab, "JSON.stringify(sent)")))
    edits = json.loads(ev(tab, "JSON.stringify(edits)"))
    t.ok("the page sees one ordinary edit", ["n", "insertText", phrase] in edits and ["c", "insertText", phrase] in edits, str(edits))
    # Undo, against the box WebKit replaces in by itself ("t").
    undone = {}
    for field in ("t", "n", "c"):
        pressed(tab, field, "omw ")
        ev(tab, "document.execCommand('undo')")
        undone[field] = ev(tab, f"$('{field}').value ?? $('{field}').textContent")
    t.ok(f"Undo takes it back as WebKit's own: {undone}", undone["n"] == undone["c"] == undone["t"] != None and phrase not in undone["n"])
    value = pressed(tab, "r", "omw x")
    t.ok(f"refused by the editor, the word stays whole → {value!r}", value == "omw x")
    for field, what in (("x", "one-line field"), ("p", "password box"), ("m", "monospaced box"), ("cm", "code editor")):
        value = pressed(tab, field, "omw ")
        t.ok(f"left alone, {what} → {value!r}", value == "omw ")
    value = pressed(tab, "n", "xomw ")
    t.ok(f"part of a longer word → {value!r}", value == "xomw ")
    # What the page put there itself, or says was typed, is never looked up.
    ev(tab, "$('n').value = 'omw'; $('n').focus(); $('n').setSelectionRange(3, 3)")
    value = pressed(tab, "n", " ", clear=False)
    t.ok(f"put there by the page, then a real space → {value!r}", value == "omw ")
    ev(tab, "$('n').value = ''; $('n').focus(); for (const key of 'omw') { $('n').dispatchEvent(new KeyboardEvent('keydown', { key, bubbles: true })); document.execCommand('insertText', false, key) }")
    value = pressed(tab, "n", " ", clear=False)
    t.ok(f"keys made up by the page, then a real space → {value!r}", value == "omw ")
    # A password box shown as text, and one that becomes secret between the
    # word and the space.
    ev(tab, "$('x').type = 'password'")
    pressed(tab, "x", "om")
    ev(tab, "$('x').type = 'text'")
    value = pressed(tab, "x", "w ", clear=False)
    t.ok(f"password box turned to text → {value!r}", value == "omw ")
    pressed(tab, "n", "omw")
    ev(tab, "$('n').style.webkitTextSecurity = 'disc'")
    value = pressed(tab, "n", " ", clear=False)
    ev(tab, "$('n').style.webkitTextSecurity = ''")
    t.ok(f"box masked after the word → {value!r}", value == "omw ")
    # The page writes over the word before the space: nothing of it comes out.
    pressed(tab, "n", "omw")
    ev(tab, "$('n').value = 'other'; $('n').setSelectionRange(5, 5)")
    value = pressed(tab, "n", " ", clear=False)
    t.ok(f"box rewritten by the page → {value!r}", value == "other ")
    # A selected stretch is typed over, never replaced.
    pressed(tab, "n", "omw")
    ev(tab, "$('n').setSelectionRange(0, 3)")
    value = pressed(tab, "n", " ", clear=False)
    t.ok(f"space over a selection → {value!r}", value == " ")
    # Spell checking back on for a part of the box: replaced once, by one or the other.
    ev(tab, "$('c').innerHTML = '<span spellcheck=true>a </span>'; $('c').focus(); getSelection().collapse($('c').firstChild.firstChild, 2)")
    value = pressed(tab, "c", "omw x", clear=False)
    t.ok(f"spell checked part of the box → {value!r}", value in (f"a {phrase} x", "a omw x"))
    # A burst longer than the allowance: later words are still looked up.
    value = pressed(tab, "n", "abcdefghijkl mnopqrstuvwx omw y")
    t.ok(f"a long burst → {value!r}", value == f"abcdefghijkl mnopqrstuvwx {phrase} y")
    t.ok("the page has no way to ask", ev(tab, "typeof window.webkit?.messageHandlers?.searchTextReplacement") == "undefined")

def launch():
    """The copy, hidden, never brought forward → a bench tab on the page."""
    if os.path.exists(SOCK): os.remove(SOCK)
    subprocess.run(["open", "-n", "-g", "-j", "--env", f"SEARCH_PROBE={W}", str(COPY)], check=True)
    for _ in range(150):
        if os.path.exists(SOCK): break
        time.sleep(0.1)
    time.sleep(2)
    tab = cmd({"do": "open", "url": f"{BASE}/"})["id"]
    cmd({"do": "wait", "id": tab, "seconds": 10})
    time.sleep(0.5)
    return tab

def quit():
    try: cmd({"do": "quit"})
    except Exception: pass
    for _ in range(30):
        if not ours(): break
        time.sleep(0.2)
    for p in ours(): subprocess.run(["kill", p])
    time.sleep(0.5)

def main():
    if ours(): sys.exit("a copy from this run is already running")
    wipe()
    for k in ["bench", "welcomed"]: subprocess.run(["defaults", "write", SUITE, k, "-bool", "true"])
    make_copy()
    t = T()
    try:
        tab = launch()
        state = cmd({"do": "textcheck", "id": tab})
        print("textcheck:", json.dumps(state))
        mac = state.get("mac", {})
        page = state.get("page", {})
        if "error" not in state:
            t.ok(f"text replacement in pages follows the Mac ({mac.get('replacement')})", page.get("replacement") == mac.get("replacement"), str(state))
            for name in ("quotes", "dashes"):
                t.ok(f"smart {name} start off (the Mac: {mac.get(name)})", page.get(name) is False and state["kept"][name] is None, str(state))
            menu = state.get("menu", [])
            titles = [m["title"] for m in menu]
            t.ok("Edit › Substitutions lists its items", titles == ["Show Substitutions", "Smart Quotes", "Smart Dashes", "Text Replacement"], str(titles))
            ticks = {m["title"]: m["on"] for m in menu}
            t.ok("its ticks are the page's", ticks.get("Text Replacement") == page.get("replacement")
                 and ticks.get("Smart Quotes") == page.get("quotes") and ticks.get("Smart Dashes") == page.get("dashes"), str(menu))

        phrase = omw()
        if phrase is None:
            print("  skip typing: this Mac has no \"omw\" text replacement")
        else:
            for field in ("i", "t"):
                value = typed(t, tab, field, "omw ")
                expect = mac.get("replacement", True)
                t.ok(f"typing omw in the {'input' if field == 'i' else 'textarea'} → {value!r}",
                     value == (phrase + " " if expect else "omw "))

            if mac.get("replacement", True): unchecked(t, tab, phrase)

        if "error" not in state:
            # The menu's own action: off, typed, back on, typed.
            before = state["page"]["replacement"]
            after = cmd({"do": "textcheck", "id": tab, "toggle": "replacement"})
            t.ok("Text Replacement switches off from the menu", after["page"]["replacement"] == (not before), str(after))
            ticks = {m["title"]: m["on"] for m in after.get("menu", [])}
            t.ok("and the menu's tick follows", ticks.get("Text Replacement") == (not before), str(after.get("menu")))
            if phrase is not None:
                value = typed(t, tab, "t", "omw ")
                t.ok(f"typing omw with it off → {value!r}", value == ("omw " if before else phrase + " "))
                value = pressed(tab, "n", "omw ")
                t.ok(f"and without spell checking → {value!r}", value == ("omw " if before else phrase + " "))
            for name in ("quotes", "dashes"):
                on = cmd({"do": "textcheck", "id": tab, "toggle": name})
                ticks = {m["title"]: m["on"] for m in on.get("menu", [])}
                t.ok(f"smart {name} turn on from the menu, tick and all", on["page"][name] is True
                     and ticks.get(f"Smart {name.capitalize()}") is True, str(on))
            # Choices made in the menu are kept, and outrank where each starts.
            quit()
            tab = launch()
            again = cmd({"do": "textcheck", "id": tab})
            t.ok("text replacement switched off stays off after a relaunch", again["page"]["replacement"] == (not before)
                 and again["kept"]["replacement"] == (not before), str(again))
            for name in ("quotes", "dashes"):
                t.ok(f"smart {name} turned on stay on after a relaunch", again["page"][name] is True
                     and again["kept"][name] is True, str(again))
            back = cmd({"do": "textcheck", "id": tab, "toggle": "replacement"})
            t.ok("text replacement back on", back["page"]["replacement"] == before, str(back))
            for name in ("quotes", "dashes"):
                off = cmd({"do": "textcheck", "id": tab, "toggle": name})
                t.ok(f"smart {name} back off", off["page"][name] is False, str(off))
    finally:
        quit()
        wipe()
        shutil.rmtree(COPY.parent, ignore_errors=True)
        srv.shutdown()
    print(f"{t.passed} passed, {t.failed} failed")
    sys.exit(1 if t.failed else 0)

main()
