#!/usr/bin/env python3
"""Coding agents in the Search you have open (AgentControl), in a hidden probe.

Build first (`./build.sh`), then `python3 Tests/agent_control.py`. The split
suite's harness starts the build hidden in a world of its own with
"Let coding agents use Search" on, and removes everything afterwards. The
agent's side is ./search-mcp, spoken to over stdio as Claude Code would.
The window's question is answered through the bench's `agents` verb, which
only a test run has.

Checked: nothing happens until the question is answered, and only one
question at a time; the agent's own tab on a page served from 127.0.0.1, read with a
password's value kept in the page; typing checked; a real click and the page
it leads to; addresses Search won't go to and keys it won't press; a
picture with the password blacked out; your tabs unseen unless allowed,
read-only when allowed, a private one never; Stop dropping the connection;
Don't Allow for that one alone, the one waiting asked at once and the
refused one not straight back; Don't Allow All. The pill gone as soon as
the agent disconnects, and shown idle, then let go, when it stops asking.
Several agents at once: each asked in turn, driving its own tab at the
same time as the other, never seeing the other's; Stop on one, and idle,
leaving the other; more connections each waiting their turn.

"Allow Until It Quits", offered to every agent: let go when idle or
disconnected, the next connection of the same running program is let in
without asking, with its card and Stop, and never with your tabs; another
name, another program giving the same name, another profile, or the same
program opened again is asked; Stop, a no, Ask Again and the setting
turned off each take it back. A question asked with Search behind is
announced (counted here: a test run neither bounces nor notifies).
"""

import base64
import json
import os
import socket
import stat
import subprocess
import sys
import tempfile
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qs, urlparse

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("agent-control")
ROOT = Path(__file__).resolve().parents[1]
VERBOSE = "-v" in sys.argv
AGENT_SOCK = f"{sv.SUPPORT}/Agent/agent.sock"

FORM = """<!doctype html><title>form</title>
<h1>Sign in</h1>
<form action="/done" method="get">
  <label>Name <input name="name" id="name"></label>
  <label>Password <input type="password" name="pw" value="hunter2-secret"></label>
  <button id="go">Send</button>
</form>
<p><a href="file:///etc/hosts" id="file">A file</a></p>
"""


class Page(BaseHTTPRequestHandler):
    def do_GET(self):
        url = urlparse(self.path)
        if url.path == "/done":
            name = parse_qs(url.query).get("name", [""])[0]
            body = f"<!doctype html><title>done</title><p>Hello {name}</p>"
        elif url.path == "/perm":
            # What a page in an agent's tab is answered when it asks to see,
            # hear, locate or notify: each answer written into the page.
            body = """<!doctype html><title>perm</title><p id=out></p><script>
              var out = document.getElementById('out');
              function say(k, v) { out.textContent += k + '=' + v + ' '; }
              Notification.requestPermission().then(function (p) { say('notify', p); });
              navigator.mediaDevices.getUserMedia({ video: true, audio: true })
                .then(function () { say('camera', 'granted'); }, function (e) { say('camera', e.name); });
              navigator.geolocation.getCurrentPosition(function () { say('where', 'granted'); },
                function (e) { say('where', 'denied' + e.code); });
            </script>"""
        elif url.path == "/frames":
            body = """<!doctype html><title>frames</title>
              <label>Password <input type=password value="frame-secret"></label>
              <iframe srcdoc="<p>inside</p>" style="width:200px;height:80px"></iframe>
              <shut-thing style="display:block;width:100px;height:30px"></shut-thing>
              <script>customElements.define('shut-thing', class extends HTMLElement {
                constructor() { super(); this.attachShadow({ mode: 'closed' }).innerHTML = '<b>hidden</b>'; } });</script>"""
        else:
            body = FORM
        data = body.encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def log_message(self, *a):
        pass


srv = ThreadingHTTPServer(("127.0.0.1", 0), Page)
threading.Thread(target=srv.serve_forever, daemon=True).start()
BASE = f"http://127.0.0.1:{srv.server_port}"


class Client:
    """./search-mcp, as an agent runs it."""

    def __init__(self, name="claude-code", via=None, flags=()):
        # `via`: a program that starts search-mcp as its child, standing in
        # for claude as its parent. `flags`: more of search-mcp's own.
        self.p = subprocess.Popen(
            ([via] if via else []) + [str(ROOT / "search-mcp"), "--world", sv.W, *flags],
            stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True,
            # A group of its own: closed, the launcher's child goes with it.
            start_new_session=True,
        )
        self.n = 0
        init = self.rpc("initialize", {"protocolVersion": "2025-06-18", "capabilities": {},
                                       "clientInfo": {"name": name}})
        assert init["serverInfo"]["name"] == "search", init

    def send(self, method, params=None):
        self.n += 1
        self.p.stdin.write(json.dumps({"jsonrpc": "2.0", "id": self.n, "method": method, "params": params or {}}) + "\n")
        self.p.stdin.flush()
        return self.n

    def answer(self, n):
        out = json.loads(self.p.stdout.readline())
        assert out["id"] == n, out
        return out["result"]

    def rpc(self, method, params=None):
        return self.answer(self.send(method, params))

    def tool(self, which, /, **args):
        out = self.rpc("tools/call", {"name": which, "arguments": args})
        return said(which, args, out)

    def close(self):
        try:
            self.p.stdin.close()
            self.p.wait(5)
        except Exception:
            self.p.kill()
        try:
            os.killpg(self.p.pid, 9)
        except OSError:
            pass


def said(which, args, out):
    if VERBOSE:
        print(f"  {which} {json.dumps(args)[:100]} → {json.dumps(out)[:260]}")
    content = out["content"]
    if len(content) == 1 and content[0]["type"] == "text":
        return json.loads(content[0]["text"]), bool(out.get("isError"))
    return content, bool(out.get("isError"))


def code(x):
    return x.get("error", {}).get("code") if isinstance(x, dict) else None


def node(read, role, name):
    return next((n for n in read["nodes"] if n["role"] == role and n["name"] == name), None)


def agents(action="state", **f):
    return sv.cmd({"do": "agents", "action": action, **f})


def until(check, within=10):
    end = time.time() + within
    while time.time() < end:
        if check():
            return True
        time.sleep(0.1)
    return False


def raw_connect():
    """A second program connecting while one is there: what it hears."""
    with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as c:
        c.settimeout(5)
        c.connect(AGENT_SOCK)
        try:
            c.sendall(b'{"do":"hello","client":"other"}\n')
        except BrokenPipeError:
            # Turned away before it spoke, as search-mcp expects: the
            # refusal is already there to be read.
            pass
        data = b""
        while b"\n" not in data:
            chunk = c.recv(4096)
            if not chunk:
                break
            data += chunk
    return json.loads(data.split(b"\n")[0] or b"{}")


LAUNCHER_C = r"""
#include <spawn.h>
#include <sys/wait.h>
extern char **environ;
int main(int argc, char **argv) {
    pid_t pid; int status = 1;
    if (argc < 2 || posix_spawn(&pid, argv[1], 0, 0, argv + 1, environ) != 0) return 127;
    waitpid(pid, &status, 0);
    return WEXITSTATUS(status);
}
"""


def make_launcher():
    """A program that starts search-mcp as its child, as an agent does: the
    running program a yes is for, and not the harness's Python."""
    folder = tempfile.mkdtemp(prefix="agent-launcher-")
    source, binary = f"{folder}/launcher.c", f"{folder}/launcher"
    with open(source, "w") as f:
        f.write(LAUNCHER_C)
    subprocess.run(["cc", "-O1", "-o", binary, source], check=True)
    return folder, binary


t = sv.T()


def main():
    clients = []
    try:
        sv.setup(agents=True, spaces=True)
        # A notification grant you gave the test site before, which the
        # agent's tab never gets (M1).
        subprocess.run(["defaults", "write", sv.SUITE, f"capture.{BASE}|notifications", "-bool", "true"])
        sv.launch()
        t.ok("the socket is there with the setting on", until(lambda: os.path.exists(AGENT_SOCK)))
        mode = os.stat(AGENT_SOCK).st_mode
        t.ok("the socket is a socket, 0600", stat.S_ISSOCK(mode) and stat.S_IMODE(mode) == 0o600, oct(mode))
        room = os.lstat(os.path.dirname(AGENT_SOCK))
        t.ok("in a folder of its own, 0700", stat.S_ISDIR(room.st_mode) and stat.S_IMODE(room.st_mode) == 0o700, oct(room.st_mode))
        # A tab of yours, and a private one, before any agent.
        yours = sv.sp("open", url=f"{BASE}/yours")["resultID"]
        sv.cmd({"do": "open", "url": f"{BASE}/private-one", "private": True})
        time.sleep(1)

        # ---- the first agent: nothing until allowed
        a = Client("claude-code"); clients.append(a)
        n = a.send("tools/call", {"name": "open_tab", "arguments": {"url": f"{BASE}/form"}})
        t.ok("the question is up", until(lambda: agents().get("state") == "asking"), agents())
        st = agents()
        t.ok("it names the client", st.get("client") == "Claude Code", st)
        t.ok("and the program that asked", "python" in st.get("program", "").lower() or st.get("program"), st)
        time.sleep(1.5)
        t.ok("nothing opened while asking", st.get("own") == 0 and agents().get("own") == 0)
        tabs_before = {x["id"] for x in sv.cmd({"do": "tabs"})["tabs"]}
        t.ok("no agent tab yet", not any(x.get("bench") and x["id"] not in (yours,) for x in sv.cmd({"do": "tabs"})["tabs"]
                                        if x["url"].endswith("/form")), tabs_before)
        with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as other:
            other.connect(AGENT_SOCK)
            other.sendall(b'{"do":"hello","client":"other"}\n')
            t.ok("a second agent waits its turn, the first question still up",
                 until(lambda: agents().get("client") == "Claude Code"
                       and [s["state"] for s in agents().get("sessions", [])] == ["asking", "waiting"]), agents())
        t.ok("and goes with its connection, unasked", until(lambda: len(agents().get("sessions", [])) == 1), agents())
        agents("allow")
        opened, err = said("open_tab", {}, a.answer(n))
        t.ok("allowed: its tab opens", not err and opened.get("page") == "p1" and opened["url"].endswith("/form"), opened)
        t.ok("allowed, without your tabs", agents().get("state") == "allowed" and agents().get("seesTabs") is False)
        first_tab = agents().get("workingOn")
        t.ok("the dot is on the tab it works in, and only there", first_tab and agents().get("marked") == [first_tab], agents())
        st = agents("draw")
        t.ok("Stop is drawn in the chrome, never over the page", st.get("pillDrawn") is True and st.get("overPage") is False, st)

        # ---- reading, with the password kept in the page
        read, err = a.tool("read_page", page="p1")
        text = json.dumps(read)
        pw = node(read, "textbox", "Password") if not err else None
        t.ok("read_page gives controls with handles", not err and node(read, "textbox", "Name", ) and pw, read)
        t.ok("the password's value never leaves the page", "hunter2" not in text and pw and pw.get("redacted"), pw)
        name = node(read, "textbox", "Name")
        typed, err = a.tool("type", element=name["element"], text="Ada")
        t.ok("typing is checked", not err and typed.get("verified") is True, typed)
        typed, err = a.tool("type", element=pw["element"], text="new-secret-9", keys=True)
        t.ok("typing into the password, real keys, checked", not err and typed.get("verified") is True, typed)
        t.ok("and never says what it held", "holds" not in typed and "want" not in typed, typed)
        again, _ = a.tool("read_page", page="p1")
        t.ok("what was typed in the password stays in the page", "new-secret-9" not in json.dumps(again), again)

        # ---- a picture, blacked out where it must be
        shot, err = a.tool("screenshot", page="p1")
        image = next((c for c in shot if c["type"] == "image"), None) if not err else None
        about = json.loads(next((c["text"] for c in shot if c["type"] == "text"), "{}")) if not err else {}
        t.ok("a picture of its own tab", image and base64.b64decode(image["data"])[:4] == b"\x89PNG", shot if err else about)
        t.ok("with the password blacked out", about.get("blackedOut", 0) >= 1, about)

        # ---- refusals, decided in Search
        for bad in ("file:///etc/hosts", "search://settings", "search://passwords", "javascript:alert(1)"):
            x, err = a.tool("navigate", page="p1", url=bad)
            t.ok(f"won't go to {bad}", err and code(x) == "refused_address", x)
        x, err = a.tool("press", page="p1", key="cmd+a")
        t.ok("no ⌘ keys", err and code(x) == "bad_key", x)
        for keys in ("ctrl+k", "ctrl+y"):
            x, err = a.tool("press", page="p1", key=keys)
            t.ok(f"H2: no {keys}", err and code(x) == "bad_key", x)
        x, err = a.tool("press", page="p1", key="\u0019")
        t.ok("no control character pressed", err and code(x) == "bad_key", x)
        x, err = a.tool("type", element=node(again, "textbox", "Name")["element"], text="a\u000bb")
        t.ok("no control character typed", err and code(x) == "bad_text", x)
        x, err = a.tool("press", page="p1", key="Tab")
        t.ok("a named key is pressed", not err, x)
        for sel in ("input[value='hunter2-secret']", '[va\\lue^="h"]', '[v\\61lue^="h"]', "input:placeholder-shown"):
            x, err = a.tool("wait_for", page="p1", selector=sel, timeout=1)
            t.ok(f"H1: no selector {sel}", err and code(x) == "bad_condition", x)
        link = node(again, "link", "A file")
        x, err = a.tool("click", element=link["element"]) if link else ({}, True)
        t.ok("a link to a file goes nowhere", not err and not x.get("navigated") and x["url"].endswith("/form"), x)
        x, err = a.tool("wait_for", page="p9")
        t.ok("a page it doesn't have", err and code(x) == "stale_page", x)

        # ---- a real click and where it leads
        again, _ = a.tool("read_page", page="p1")
        x, err = a.tool("click", element=node(again, "button", "Send")["element"])
        t.ok("a real click submits the form", not err and x.get("navigated") is True, x)
        t.ok("L3: the address it is given keeps the password out", "new-secret-9" not in json.dumps(x) and "pw=redacted" in x.get("url", ""), x)
        time.sleep(1)
        t.ok("L7: no offer to save the password it signed in with", sv.cmd({"do": "probe"}).get("offering") is False)
        x, err = a.tool("wait_for", page="p1", url="pw=new", timeout=1)
        t.ok("L3: the address's secret can't be waited on", err and code(x) == "timeout", x)
        x, err = a.tool("wait_for", page="p1", text="Hello Ada")
        t.ok("wait_for the page it led to", not err and x.get("met") is True, x)

        # ---- M1: no camera, microphone, location or notifications
        x, err = a.tool("open_tab", url=f"{BASE}/perm")
        perm = x.get("page")
        st = agents()
        t.ok("the dot moves to the tab it works in now", st.get("workingOn") not in ("", first_tab)
             and st.get("marked") == [st.get("workingOn")], st)
        a.tool("read_page", page="p1")
        st = agents()
        t.ok("and back again", st.get("workingOn") == first_tab and st.get("marked") == [first_tab], st)
        x, err = a.tool("wait_for", page=perm, text="notify=", timeout=8)
        x, err = a.tool("wait_for", page=perm, text="camera=", timeout=8)
        said_, _ = a.tool("read_page", page=perm)
        words = said_.get("text", "")
        t.ok("M1: notifications denied, though the site was allowed", "notify=denied" in words, words)
        t.ok("M1: the camera refused", "camera=NotAllowedError" in words, words)
        t.ok("M1: the location never given", "where=granted" not in words, words)
        st = sv.cmd({"do": "probe"})
        t.ok("M1: no question raised for it", st.get("asking", "") == "", st.get("asking"))

        # ---- M2: frames and closed roots blacked out
        x, err = a.tool("open_tab", url=f"{BASE}/frames")
        shot, err = a.tool("screenshot", page=x.get("page"))
        about = json.loads(next((c["text"] for c in shot if c["type"] == "text"), "{}")) if not err else {}
        t.ok("M2: the password, the frame and the closed root blacked out", about.get("blackedOut") == 3, about)
        a.tool("close_tab", page=x.get("page"))
        a.tool("close_tab", page=perm)

        # ---- L6: the bench never reaches an agent's tab
        agent_tab = next(x["id"] for x in sv.cmd({"do": "tabs"})["tabs"] if x["url"].startswith(BASE + "/done"))
        sv.cmd({"do": "close", "id": "all"})
        try:
            sv.cmd({"do": "place", "id": agent_tab, "to": 0})
            t.ok("L6: the bench can't move it", False)
        except RuntimeError as e:
            t.ok("L6: the bench can't move it", "place needs" in str(e), str(e))
        t.ok("L6: the bench's close all leaves it", any(x["id"] == agent_tab for x in sv.cmd({"do": "tabs"})["tabs"]))
        try:
            sv.cmd({"do": "eval", "id": agent_tab, "js": "1"})
            t.ok("L6: the bench can't run a script in it", False)
        except RuntimeError as e:
            t.ok("L6: the bench can't run a script in it", "no tab" in str(e), str(e))

        # ---- only its own tabs
        listed, err = a.tool("list_tabs")
        pages = listed.get("tabs", []) if not err else []
        t.ok("list_tabs: only its own", pages and all(p["mine"] for p in pages) and len(pages) == 1, listed)
        mine = [x for x in sv.cmd({"do": "tabs"})["tabs"] if x["url"].startswith(BASE + "/done")]
        t.ok("its tab is a bench tab, never selected", mine and mine[0]["bench"] and not mine[0]["active"], mine)

        # ---- Stop
        agents("stop")
        t.ok("Stop: disconnected in Search", until(lambda: agents().get("connected") is False), agents())
        x, err = a.tool("list_tabs")
        t.ok("Stop: the agent hears it", err and code(x) == "stopped", x)
        x, err = a.tool("list_tabs")
        t.ok("and isn't asked about again straight away", err and code(x) == "not_now", x)
        a.close()
        t.ok("its tab stays for you to look at",
             any(x["url"].startswith(BASE + "/done") for x in sv.cmd({"do": "tabs"})["tabs"]))

        # ---- a second agent, allowed to see your tabs
        time.sleep(11)
        b = Client("codex"); clients.append(b)
        n = b.send("tools/call", {"name": "list_tabs", "arguments": {}})
        t.ok("asked again", until(lambda: agents().get("state") == "asking"), agents())
        t.ok("the question is drawn", until(lambda: agents("draw").get("drawn") is True), agents())
        time.sleep(0.7)
        agents("press")
        t.ok("M4: Allow pressed with no click behind it is ignored", agents().get("state") == "asking", agents())
        agents("click", on="allow", stale=True)
        t.ok("M4: a stale click still current doesn't allow", agents().get("state") == "asking", agents())
        agents("click", on="allow", outside=True)
        t.ok("M4: a fresh click beside the button doesn't allow", agents().get("state") == "asking", agents())
        agents("click", on="tabs", stale=True)
        t.ok("M4: nor tick the box", agents().get("wantsTabs") is False, agents())
        agents("click", on="tabs")
        t.ok("M4: a fresh click on the box ticks it", agents().get("wantsTabs") is True, agents())
        agents("click", on="allow")
        listed, err = said("list_tabs", {}, b.answer(n))
        urls = [p["url"] for p in listed.get("tabs", [])] if not err else []
        t.ok("with your tabs: yours listed", any(u.endswith("/yours") for u in urls), listed)
        t.ok("never a private one", not any("private-one" in u for u in urls), urls)
        theirs = next((p for p in listed.get("tabs", []) if p["url"].endswith("/yours")), None)
        if theirs:
            read, err = b.tool("read_page", page=theirs["page"])
            t.ok("your tab can be read", not err and read.get("title") == "form", read)
            t.ok("but gives no handles to touch it by", not err and all("element" not in nd for nd in read["nodes"]), read)
            x, err = b.tool("navigate", page=theirs["page"], url=f"{BASE}/elsewhere")
            t.ok("and is never used", err and code(x) == "not_yours", x)
            x, err = b.tool("screenshot", page=theirs["page"])
            t.ok("nor pictured", err and code(x) == "not_yours", x)
            x, err = b.tool("wait_for", page=theirs["page"], text="Sign in", timeout=1)
            t.ok("H1: on your tab, nothing in the page is waited on", err and code(x) == "bad_condition", x)
            x, err = b.tool("wait_for", page=theirs["page"], url="/yours", title="form", timeout=2)
            t.ok("H1: its address and title are", not err and x.get("met") is True, x)
        st = agents("draw")
        t.ok("Stop drawn while connected, never over the page", st.get("pillDrawn") is True and st.get("overPage") is False, st)
        t.ok("a tab of yours it read wears the dot while it does", st.get("marked") == [st.get("workingOn")], st)
        x, err = b.tool("disconnect")
        t.ok("disconnect lets go", not err and agents().get("connected") is False, (x, agents()))
        st = agents("draw")
        t.ok("after disconnect, Stop and every dot are gone", st.get("pillDrawn") is False and st.get("marked") == [], st)
        b.close()

        # ---- Don't Allow
        c = Client("someone"); clients.append(c)
        n = c.send("tools/call", {"name": "open_tab", "arguments": {"url": f"{BASE}/form"}})
        t.ok("asked a third time", until(lambda: agents().get("state") == "asking"), agents())
        waiter = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        waiter.settimeout(5)
        waiter.connect(AGENT_SOCK)
        waiter.sendall(b'{"do":"hello","client":"waiter"}\n')
        t.ok("another one waits its turn", until(lambda: [x["state"] for x in agents().get("sessions", [])]
                                                 == ["asking", "waiting"]), agents())
        agents("deny")
        x, err = said("open_tab", {}, c.answer(n))
        t.ok("Don't Allow: refused", err and code(x) == "not_allowed", x)
        t.ok("and nothing opened", not any(t_["url"].endswith("/form") and t_["bench"] and not t_["url"].startswith(BASE + "/done")
                                           and t_["id"] not in tabs_before for t_ in sv.cmd({"do": "tabs"})["tabs"]))
        t.ok("Don't Allow refuses that one alone: the one waiting is asked at once",
             until(lambda: [(x["client"], x["state"]) for x in agents().get("sessions", [])]
                   == [("waiter", "asking")]), agents())
        x, err = c.tool("list_tabs")
        t.ok("Don't Allow: the refused one can't ask again straight away", err and code(x) == "not_now", x)
        until(lambda: agents("draw").get("drawn") is True)
        time.sleep(0.7)
        agents("click", on="denyAll")
        heard = waiter.recv(4096)
        waiter.close()
        t.ok("Don't Allow All: refused", b'"not_allowed"' in heard and agents().get("connected") is False, heard)

        # ---- L5: a question walked away from isn't asked again straight away
        time.sleep(11)
        d = Client("leaver"); clients.append(d)
        d.send("tools/call", {"name": "list_tabs", "arguments": {}})
        t.ok("L5: asked", until(lambda: agents().get("state") == "asking"), agents())
        d.close()
        t.ok("L5: gone with its client", until(lambda: agents().get("connected") is False), agents())
        other = raw_connect()
        t.ok("L5: and no new question straight after", code(other) == "not_now", other)

        # ---- L1: nothing it asked for runs after Stop
        time.sleep(11)
        # ---- a client that says nothing doesn't keep the only place
        with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as silent:
            silent.connect(AGENT_SOCK)
            t.ok("silent: connected", until(lambda: agents().get("connected") is True, 2), agents())
            t.ok("silent: let go within a few seconds", until(lambda: agents().get("connected") is False, 8), agents())

        with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as c:
            c.settimeout(30)
            c.connect(AGENT_SOCK)
            c.sendall(b'{"do":"hello","client":"burst","n":0}\n')
            until(lambda: agents().get("state") == "asking")
            agents("allow")
            reader = c.makefile("rb")
            json.loads(reader.readline())
            c.sendall(b"".join(json.dumps({"do": "open", "url": f"{BASE}/burst?{i}", "n": i + 1}).encode() + b"\n"
                               for i in range(20)))
            for _ in range(3):
                json.loads(reader.readline())
            agents("stop")
            burst = lambda: sum(1 for x in sv.cmd({"do": "tabs"})["tabs"] if "/burst" in x["url"])
            at_stop = burst()
            time.sleep(5)
            t.ok("L1: what was queued didn't run after Stop", burst() == at_stop and at_stop < 20, (at_stop, burst()))

        # ---- L5: its window closing ends it
        time.sleep(11)
        # #1910: with Search not in front (a hidden probe's windows are never
        # key), the window you were last in, not the first one.
        sv.cmd({"do": "windows", "action": "new"})
        time.sleep(1)
        sv.cmd({"do": "windows", "action": "front", "n": 2})
        e = Client("window"); clients.append(e)
        e.send("tools/call", {"name": "list_tabs", "arguments": {}})
        t.ok("L5: asked in the window last in front", until(lambda: agents().get("state") == "asking"), agents())
        sv.cmd({"do": "windows", "action": "close", "n": 2})
        t.ok("L5: the window closed, the question is gone", until(lambda: agents().get("connected") is False), agents())
        e.close()


        # ---- several agents at once: each asked in turn, each in its own
        # tabs, each stopped and let go on its own
        time.sleep(11)
        agents("forget")
        sv.cmd({"do": "space", "action": "go", "index": 1}); time.sleep(1)
        one = Client("claude-code"); clients.append(one)
        two = Client("codex"); clients.append(two)
        n1 = one.send("tools/call", {"name": "open_tab", "arguments": {"url": f"{BASE}/form?one"}})
        t.ok("several: the first is asked", until(lambda: agents().get("client") == "Claude Code"
                                                  and agents().get("state") == "asking"), agents())
        n2 = two.send("tools/call", {"name": "open_tab", "arguments": {"url": f"{BASE}/form?two"}})
        t.ok("several: the second waits, one question at a time",
             until(lambda: [s["state"] for s in agents().get("sessions", [])] == ["asking", "waiting"]), agents())
        agents("allow")
        opened1, err1 = said("open_tab", {}, one.answer(n1))
        t.ok("several: the first is let in, its tab opens", not err1 and opened1["url"].endswith("?one"), opened1)
        t.ok("several: then the second is asked", until(lambda: agents().get("client") == "Codex"
                                                        and agents().get("state") == "asking"), agents())
        agents("allow", tabs=True)
        opened2, err2 = said("open_tab", {}, two.answer(n2))
        t.ok("several: the second is let in, its own tab opens", not err2 and opened2["url"].endswith("?two"), opened2)
        st = agents("draw")
        t.ok("several: both allowed, each with a Stop drawn",
             [(s["client"], s["state"], s["pillDrawn"]) for s in st.get("sessions", [])]
             == [("Claude Code", "allowed", True), ("Codex", "allowed", True)], st)

        # Each drives its own tab at the same time.
        results = {}

        def drive(who, client, page, name):
            out = []
            for _ in range(3):
                read, err = client.tool("read_page", page=page)
                field = node(read, "textbox", "Name") if not err else None
                typed, err = client.tool("type", element=field["element"], text=name) if field else ({}, True)
                out.append(not err and typed.get("verified") is True)
            results[who] = out

        threads = [threading.Thread(target=drive, args=("one", one, opened1["page"], "Ada")),
                   threading.Thread(target=drive, args=("two", two, opened2["page"], "Grace"))]
        for th in threads: th.start()
        for th in threads: th.join(90)
        t.ok("several: both drive their own tabs at once", results.get("one") == [True] * 3
             and results.get("two") == [True] * 3, results)
        listed1, _ = one.tool("list_tabs")
        listed2, _ = two.tool("list_tabs")
        urls1 = [p["url"] for p in listed1.get("tabs", [])]
        urls2 = [p["url"] for p in listed2.get("tabs", [])]
        t.ok("several: the first sees only its own tab", urls1 == [f"{BASE}/form?one"], listed1)
        t.ok("several: the second, with your tabs, sees yours but never the other agent's",
             any(u.endswith("/yours") for u in urls2) and not any(u.endswith("?one") for u in urls2)
             and any(u.endswith("?two") for u in urls2), listed2)

        # Stop one: the other goes on.
        agents("stop", client="Claude Code")
        x, err = one.tool("list_tabs")
        t.ok("several: Stop on one stops it", err and code(x) == "stopped", x)
        x, err = two.tool("read_page", page=opened2["page"])
        t.ok("several: and leaves the other working", not err and agents().get("sessions", [{}])[0].get("client") == "Codex"
             and len(agents()["sessions"]) == 1, (x, agents()))
        x, err = one.tool("list_tabs")
        t.ok("several: no new question straight after the Stop", err and code(x) == "not_now", x)
        one.close()

        # Idle is each one's own: the quiet one is let go, the busy one kept.
        time.sleep(11)
        three = Client("claude-code"); clients.append(three)
        n3 = three.send("tools/call", {"name": "list_tabs", "arguments": {}})
        t.ok("several: asked again", until(lambda: agents().get("state") == "asking"), agents())
        agents("allow")
        said("list_tabs", {}, three.answer(n3))
        agents("idle", after=1, letGo=4)
        end = time.time() + 7
        while time.time() < end:
            three.tool("list_tabs")
            time.sleep(0.5)
        st = agents()
        t.ok("several: the quiet one let go, the busy one kept",
             [s["client"] for s in st.get("sessions", [])] == ["Claude Code"], st)
        agents("idle")
        x, err = three.tool("list_tabs")
        t.ok("several: the busy one still works", not err, x)
        two.close()

        # No cap: more come in, one asked, the rest waiting their turn.
        held = []
        try:
            for i in range(5):
                s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
                s.connect(AGENT_SOCK)
                s.sendall(json.dumps({"do": "hello", "client": f"extra {i}"}).encode() + b"\n")
                held.append(s)
            t.ok("several: six connected, none turned away, one question up",
                 until(lambda: [x["state"] for x in agents().get("sessions", [])]
                       == ["allowed", "asking"] + ["waiting"] * 4), agents())
            until(lambda: agents("draw").get("drawn") is True)
            time.sleep(0.7)
            agents("click", on="denyAll")
            t.ok("several: Don't Allow All, clicked, refuses the one asked and every one waiting, never the allowed one",
                 until(lambda: [(x["client"], x["state"]) for x in agents().get("sessions", [])]
                       == [("Claude Code", "allowed")]), agents())
            other = raw_connect()
            t.ok("several: and nobody new for a few seconds", code(other) == "not_now", other)
        finally:
            for s in held: s.close()
        # Counted only while someone is connected, as all of `agents`.
        before = agents().get("announced")
        agents("stop")
        x, err = three.tool("list_tabs")
        t.ok("several: Stop for all stops every one", err and code(x) == "stopped" and agents().get("connected") is False, x)
        three.close()

        # ---- Allow Once, and Allow Until It Quits
        time.sleep(11)
        folder, launcher = make_launcher()

        def call(client):
            return client.send("tools/call", {"name": "list_tabs", "arguments": {}})

        def asked():
            return until(lambda: agents().get("state") == "asking") and agents().get("auto") is False

        def kept():
            return [(e["client"], e["process"]) for e in agents().get("kept", [])]

        try:
            # Once: idle, let go, asked again.
            f = Client("claude-code"); clients.append(f)
            n = call(f)
            t.ok("once: asked", asked(), agents())
            t.ok("once: announced, with Search behind", agents().get("announced") == before + 1, agents())
            t.ok("once: the longer yes is offered, whoever signed it", agents("draw").get("offersKeep") is True
                 and agents().get("keepDrawn") is True, agents())
            agents("allow")
            said("list_tabs", {}, f.answer(n))
            t.ok("once: nobody kept", kept() == [] and agents().get("auto") is False, agents())
            agents("idle", after=1, letGo=4)
            t.ok("idle: the line says so, and the dot goes",
                 until(lambda: agents().get("busy") is False and agents().get("marked") == [], 5), agents())
            t.ok("idle: let go after a while", until(lambda: agents().get("connected") is False, 8), agents())
            n = call(f)
            t.ok("once: after idle the next call asks again rather than taking it for Stop", asked(), agents())

            # Until it quits: a fresh click on that button, and no other.
            until(lambda: agents("draw").get("keepDrawn") is True)
            time.sleep(0.7)
            agents("click", on="keep", stale=True)
            agents("click", on="keep", outside=True)
            t.ok("keep: a stale click, or one beside it, does nothing", agents().get("state") == "asking" and kept() == [], agents())
            agents("click", on="tabs")
            agents("click", on="keep")
            listed, err = said("list_tabs", {}, f.answer(n))
            t.ok("keep: allowed, with your tabs this time as ticked", not err and agents().get("seesTabs") is True, agents())
            t.ok("keep: for the harness, which started it", kept() == [("Claude Code", os.getpid())], agents().get("kept"))
            count, admissions = agents().get("announced"), agents().get("admissions")
            t.ok("idle: let go again", until(lambda: agents().get("connected") is False, 8), agents())
            agents("idle")
            listed, err = f.tool("list_tabs")
            st = agents("draw")
            t.ok("keep: after idle it is let back in without asking", not err and st.get("state") == "allowed"
                 and st.get("auto") is True and st.get("admissions") == admissions + 1 and st.get("justAdmitted") is True, (listed, st))
            t.ok("keep: nothing announced for it", st.get("announced") == count, st)
            t.ok("keep: without your tabs", st.get("seesTabs") is False and all(p["mine"] for p in listed.get("tabs", [])), listed)
            t.ok("keep: its card and Stop show, never over the page", st.get("pillDrawn") is True and st.get("overPage") is False, st)
            f.tool("disconnect")

            # Three clients of one running program at once: one question.
            agents("forget")
            three = [Client("claude-code") for _ in range(3)]; clients.extend(three)
            ns = [call(c) for c in three]
            t.ok("keep: three at once, one asked and two waiting",
                 until(lambda: sorted(s["state"] for s in agents().get("sessions", [])) == ["asking", "waiting", "waiting"]), agents())
            agents("allow", keep=True)
            got = [said("list_tabs", {}, c.answer(n))[1] for c, n in zip(three, ns)]
            t.ok("keep: and that one yes is for all three", got == [False] * 3
                 and sorted(s["auto"] for s in agents().get("sessions", [])) == [False, True, True], agents())
            for c in three: c.tool("disconnect"); c.close()
            until(lambda: agents().get("connected") is False)

            # Another client of the same running program: in too.
            g = Client("claude-code"); clients.append(g)
            x, err = g.tool("list_tabs")
            t.ok("keep: its next client is let in", not err and agents().get("auto") is True, agents())
            g.tool("disconnect"); g.close()

            # Another name, or the same name from another program: asked.
            i = Client("codex"); clients.append(i)
            n = call(i)
            t.ok("keep: another name is asked", asked(), agents())
            i.close()
            time.sleep(11)
            j = Client("claude-code", via=launcher); clients.append(j)
            n = call(j)
            t.ok("keep: the same name from another program is asked", asked(), agents())
            agents("allow", keep=True)
            said("list_tabs", {}, j.answer(n))
            t.ok("keep: two running programs, each its own", kept() == [("Claude Code", os.getpid()), ("Claude Code", j.p.pid)],
                 agents().get("kept"))

            # Stop takes back that one's yes, and any under its name.
            agents("stop", client="Claude Code")
            x, err = j.tool("list_tabs")
            t.ok("keep: stopped, and it hears so", err and code(x) == "stopped", x)
            t.ok("keep: Stop takes back its yes, and the others under its name", kept() == [], agents().get("kept"))
            time.sleep(11)
            n = call(j)
            t.ok("keep: after Stop it is asked", asked(), agents())
            agents("allow")
            said("list_tabs", {}, j.answer(n))
            j.tool("disconnect")
            n = call(j)
            t.ok("keep: Allow Once after that gives nothing back", asked(), agents())
            agents("allow", keep=True)
            said("list_tabs", {}, j.answer(n))
            j.tool("disconnect"); j.close()

            # The same program opened again is another one.
            k = Client("claude-code", via=launcher); clients.append(k)
            n = call(k)
            t.ok("keep: the program opened again is asked", asked(), agents())
            agents("deny")
            said("list_tabs", {}, k.answer(n))
            k.close()

            # A space of another profile: asked, nothing moves; told no, the
            # yes for this profile goes too.
            time.sleep(11)
            n = call(f)
            t.ok("keep: after that Stop, this one is asked too", asked(), agents())
            agents("allow", keep=True)
            said("list_tabs", {}, f.answer(n))
            f.tool("disconnect")
            t.ok("keep: and kept again", kept() == [("Claude Code", os.getpid())], agents().get("kept"))
            sv.cmd({"do": "profile", "action": "new", "name": "Other"}); time.sleep(0.8)
            here = sv.cmd({"do": "profile"}).get("window")
            q = Client("claude-code", flags=["--profile", "Other"]); clients.append(q)
            n = call(q)
            t.ok("keep: a space of another profile is asked", asked(), agents())
            t.ok("keep: the question names that profile", "Other" in agents().get("askedFor", ""), agents())
            agents("deny")
            out, err = said("list_tabs", {}, q.answer(n))
            t.ok("keep: refused, it stays where it was", err and code(out) == "not_allowed"
                 and sv.cmd({"do": "profile"}).get("window") == here, out)
            t.ok("keep: a no takes back what that program had", ("Claude Code", os.getpid()) not in kept(), agents().get("kept"))
            q.close()

            # On a space that isn't there: answered as Don't Allow.
            time.sleep(11)
            r = Client("claude-code", flags=["--space", "Nowhere"]); clients.append(r)
            n = call(r)
            t.ok("keep: a space that isn't there is asked", asked(), agents())
            agents("allow", keep=True)
            out, err = said("list_tabs", {}, r.answer(n))
            t.ok("keep: on a space that isn't there, refused and nothing kept",
                 err and code(out) == "not_allowed" and ("Claude Code", os.getpid()) not in kept(), (out, agents().get("kept")))
            r.close()

            # Ask Again, in Settings, and File › Stop Agent for everyone.
            for how in ("forget", "stop"):
                time.sleep(11)
                n = call(f)
                t.ok(f"keep: {how}: asked", asked(), agents())
                agents("allow", keep=True)
                said("list_tabs", {}, f.answer(n))
                f.tool("disconnect")
                t.ok(f"keep: {how}: kept, and not connected", ("Claude Code", os.getpid()) in kept()
                     and until(lambda: agents().get("connected") is False), agents())
                agents(how)
                t.ok(f"keep: {how}: taken back", kept() == [], agents().get("kept"))
            n = call(f)
            t.ok("keep: and asked", asked(), agents())
            agents("allow", keep=True)
            said("list_tabs", {}, f.answer(n))
            f.tool("disconnect"); f.close()
        finally:
            subprocess.run(["rm", "-rf", folder])

        # ---- a space asked for: named in the question, gone to only once allowed;
        # one that isn't there answered as Don't Allow, after the question
        time.sleep(11)
        sv.cmd({"do": "space", "action": "new", "name": "Errands"}); time.sleep(0.5)
        sv.cmd({"do": "space", "action": "go", "index": 1}); time.sleep(1)
        first = sv.cmd({"do": "space"}).get("current")
        t.ok("space: the first space on screen before", first != "Errands", first)
        s = Client("spaces", flags=["--space", "errands"]); clients.append(s)
        n = s.send("tools/call", {"name": "open_tab", "arguments": {"url": f"{BASE}/form"}})
        t.ok("space: the question is up", until(lambda: agents().get("state") == "asking"), agents())
        t.ok("space: the question names the space", "Errands" in agents().get("askedFor", ""), agents())
        t.ok("space: nothing moves while asking", sv.cmd({"do": "space"}).get("current") == first)
        agents("allow")
        opened, err = said("open_tab", {}, s.answer(n))
        t.ok("space: allowed, it goes there and its tab opens there", not err and opened["url"].endswith("/form")
             and sv.cmd({"do": "space"}).get("current") == "Errands", opened)
        s.close()
        t.ok("space: let go", until(lambda: agents().get("connected") is False), agents())
        sv.cmd({"do": "space", "action": "go", "index": 1}); time.sleep(1)
        for flags in (["--space", "Nowhere"], ["--profile", "Nobody"]):
            time.sleep(11)
            s = Client("spaces", flags=flags); clients.append(s)
            n = s.send("tools/call", {"name": "list_tabs", "arguments": {}})
            t.ok(f"space: {flags[1]} isn't there, and is still asked", until(lambda: agents().get("state") == "asking"), agents())
            agents("allow")
            out, err = said("list_tabs", {}, s.answer(n))
            t.ok(f"space: {flags[1]}, allowed, is answered as Don't Allow", err and code(out) == "not_allowed"
                 and sv.cmd({"do": "space"}).get("current") == first, out)
            s.close()

        # ---- L4: search-mcp won't speak to a socket that isn't Search's
        fake_world = f"agent-fake-{os.getpid()}"
        fake = f"{os.path.expanduser('~')}/Library/Application Support/Search ({fake_world})"
        try:
            os.makedirs(f"{fake}/Agent", mode=0o700)
            open(f"{fake}/Agent/agent.sock", "w").close()
            p = subprocess.Popen([str(ROOT / "search-mcp"), "--world", fake_world], stdin=subprocess.PIPE,
                                 stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True)
            lines = [{"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {"clientInfo": {"name": "x"}}},
                     {"jsonrpc": "2.0", "id": 2, "method": "tools/call", "params": {"name": "list_tabs", "arguments": {}}}]
            out, _ = p.communicate("".join(json.dumps(m) + "\n" for m in lines), timeout=20)
            said_ = json.loads(json.loads(out.splitlines()[1])["result"]["content"][0]["text"])
            t.ok("L4: a file that isn't a socket is refused", code(said_) == "not_search", said_)
        finally:
            subprocess.run(["rm", "-rf", fake])

        # ---- the setting off: the socket goes
        agents("off")
        t.ok("turned off: the socket goes", until(lambda: not os.path.exists(AGENT_SOCK)))
        t.ok("turned off: everyone allowed is forgotten", agents().get("kept") == [], agents().get("kept"))
    finally:
        try:
            agents("forget")
        except Exception:
            pass
        for c in clients:
            c.close()
        t.done()
        sv.finish()
    sys.exit(1 if t.failed else 0)


if __name__ == "__main__":
    main()
