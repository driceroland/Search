#!/usr/bin/env python3
"""A coding agent's click on a button whose label the page draws again as
the press takes the focus from a field (developer.apple.com/contact's Send
message did nothing; the form went only with Enter).

Build first (`./build.sh`), then `python3 Tests/agent_click_redrawn_label.py`.
A hidden probe Search in a world of its own with "Let coding agents use
Search" on, spoken to through ./search-mcp as Tests/agent_control.py does,
on pages served from 127.0.0.1. Nothing leaves the Mac: the forms only say
they were sent.

Checked: text typed into the message, then a real click on Send message,
sends the form once, on a page that leaves the button alone and on one that
puts a new text node in its label when the message loses the focus, as
Apple's React form does on every blur (WebKit gives no click to a press
whose text is gone when it ends). A click that does arrive isn't doubled.
"""

import json
import subprocess
import sys
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("agent-click-label")
MCP = str(Path(__file__).resolve().parent.parent / "search-mcp")

FORM = """<!doctype html><html><head><title>form</title></head><body>
<h1 id="said">waiting</h1>
<form id="F">
  <textarea id="msg" aria-label="Message"></textarea>
  <button type="submit" style="font-size:20px;padding:12px 40px"><span id="label">Send message</span></button>
</form>
<script>
var sent = 0;
document.getElementById('F').addEventListener('submit', function (e) {
  e.preventDefault(); sent++; document.getElementById('said').textContent = 'SENT ' + sent;
});
%s
</script></body></html>"""
REDRAW = """document.getElementById('msg').addEventListener('focusout', function () {
  var l = document.getElementById('label'); l.replaceChild(document.createTextNode('Send message'), l.firstChild);
});"""
PAGES = {"/still": FORM % "", "/redrawn": FORM % REDRAW}


class Page(BaseHTTPRequestHandler):
    def do_GET(self):
        body = PAGES.get(self.path)
        self.send_response(200 if body else 404)
        self.send_header("Content-Type", "text/html")
        self.end_headers()
        self.wfile.write((body or "").encode())

    def log_message(self, *a):
        pass


class Client:
    def __init__(self):
        self.p = subprocess.Popen([MCP, "--world", sv.W], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                  stderr=subprocess.DEVNULL, text=True, start_new_session=True)
        self.n = 0
        self.rpc("initialize", {"protocolVersion": "2025-06-18", "capabilities": {}, "clientInfo": {"name": "claude-code"}})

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

    def tool(self, name, **args):
        out = self.rpc("tools/call", {"name": name, "arguments": args})
        text = "".join(c.get("text", "") for c in out["content"] if c["type"] == "text")
        return json.loads(text), bool(out.get("isError"))

    def close(self):
        try:
            self.p.stdin.close()
            self.p.wait(5)
        except Exception:
            self.p.kill()


def node(read, role, name):
    return next((n for n in read["nodes"] if n["role"] == role and n.get("name") == name), None)


def main():
    srv = ThreadingHTTPServer(("127.0.0.1", 0), Page)
    threading.Thread(target=srv.serve_forever, daemon=True).start()
    base = f"http://127.0.0.1:{srv.server_port}"
    t = sv.T()
    a = None
    try:
        sv.setup(agents=True)
        sv.launch()
        a = Client()
        n = a.send("tools/call", {"name": "open_tab", "arguments": {"url": f"{base}/still"}})
        for _ in range(100):
            if sv.cmd({"do": "agents", "action": "state"}).get("state") == "asking":
                break
            time.sleep(0.1)
        sv.cmd({"do": "agents", "action": "allow"})
        a.answer(n)
        for path in PAGES:
            a.tool("navigate", page="p1", url=base + path)
            a.tool("wait_for", page="p1", text="waiting")
            r, _ = a.tool("read_page", page="p1")
            x, err = a.tool("type", element=node(r, "textbox", "Message")["element"], text="hello")
            t.ok(f"{path}: the message typed", not err, x)
            r, _ = a.tool("read_page", page="p1")
            x, err = a.tool("click", element=node(r, "button", "Send message")["element"])
            t.ok(f"{path}: the click went through", not err, x)
            x, err = a.tool("wait_for", page="p1", text="SENT", timeout=3)
            t.ok(f"{path}: a real click on Send message sends the form", not err and x.get("met"), x)
            time.sleep(0.5)
            r, _ = a.tool("read_page", page="p1")
            t.ok(f"{path}: sent once, not twice", node(r, "heading", "SENT 1") is not None,
                 [n_.get("name") for n_ in r["nodes"] if n_["role"] == "heading"])
        a.tool("close_tab", page="p1")
    finally:
        if a:
            a.close()
        sv.finish()
        srv.shutdown()
    t.done()
    sys.exit(1 if t.failed else 0)


if __name__ == "__main__":
    main()
