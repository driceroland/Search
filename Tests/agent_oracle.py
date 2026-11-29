#!/usr/bin/env python3
"""Security review of agent-tokens: selector and word oracles, in a hidden probe.

Build first (`./build.sh`), then `python3 Tests/agent_oracle.py [-v]`.

wait_for refuses CSS selectors because attribute selectors can be made to
answer what a field holds, a letter at a time (AgentRules.Condition). The
branch's `text` verb (read css:..., on the person's tab too), `find: {css}`
(click/scroll/fill by css:...) and find_in_page's match on a link's raw href
bring that oracle back. Each check below asks the same question twice, once
with the right guess and once with a wrong one: if the two answers differ,
the secret leaked. All of them should pass once fixed; on a3051c04 they fail.
"""

import json
import sys
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import agent_control as ac  # noqa: E402

sv = ac.sv
sv.use("agent-oracle")
AGENT_SOCK = f"{sv.SUPPORT}/Agent/agent.sock"
t = sv.T()

# A sign-in page as a React app leaves it: the password's value mirrored into
# its value attribute; a CSRF token in a hidden field; a link whose query
# holds a reset token (which read_page and the outline show as "redacted").
LOGIN = ("<!doctype html><title>Sign in</title><main><h1>Sign in</h1><form>"
         "<input type=hidden name=csrf value=CSRF-9f8e7d>"
         "<label>Password <input type=password name=pw value=hunter2></label>"
         "<button>Sign in</button></form>"
         "<p><a href='/reset?token=abc123xyz'>Reset your password</a></p></main>")


class Pages(BaseHTTPRequestHandler):
    def do_GET(self):
        data = LOGIN.encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def log_message(self, *a):
        pass


srv = ThreadingHTTPServer(("127.0.0.1", 0), Pages)
threading.Thread(target=srv.serve_forever, daemon=True).start()
BASE = f"http://127.0.0.1:{srv.server_port}"


def same(a, b):
    """Two answers that tell nothing apart: both refused the same way."""
    return ac.code(a[0]) is not None and ac.code(a[0]) == ac.code(b[0]) and a[1] == b[1]


def main():
    clients = []
    try:
        sv.setup(agents=True)
        sv.launch()
        ac.until(lambda: Path(AGENT_SOCK).exists())
        sv.sp("open", url=f"{BASE}/login?yours")
        time.sleep(1)
        a = ac.Client("claude-code"); clients.append(a)
        n = a.send("tools/call", {"name": "open_tab", "arguments": {"url": f"{BASE}/login", "look": False}})
        ac.until(lambda: ac.agents().get("state") == "asking")
        ac.agents("allow", tabs=True)
        opened, err = ac.said("open_tab", {}, a.answer(n))
        mine = opened["page"]
        listed, _ = a.tool("list_tabs")
        theirs = next((x["page"] for x in listed.get("tabs", []) if not x.get("mine") and "yours" in x["url"]), None)
        t.ok("the person's tab is listed (read-only consent)", theirs, listed)

        def read(page, what):
            return a.tool("run", page=page, steps=[{"read": what}])

        # ---- text (read css:) on the PERSON's tab: the password, by its value attribute
        right = read(theirs, 'css:body:has(input[type=password][value^="hun"])')
        wrong = read(theirs, 'css:body:has(input[type=password][value^="xyz"])')
        t.ok("text css on the person's tab can't tell a password's letters", same(right, wrong), [right, wrong])

        # ---- the same on the person's tab: a hidden CSRF token
        right = read(theirs, 'css:html:has(input[name=csrf][value^="CSRF-9"])')
        wrong = read(theirs, 'css:html:has(input[name=csrf][value^="CSRF-0"])')
        t.ok("text css on the person's tab can't tell a hidden field's value", same(right, wrong), [right, wrong])

        # ---- a link's secret, which the outline shows as redacted
        right = read(theirs, 'css:a[href*="token=abc1"]')
        wrong = read(theirs, 'css:a[href*="token=zzz9"]')
        t.ok("text css can't tell a link's secret", same(right, wrong), [right, wrong])

        right = a.tool("find_in_page", page=theirs, words="token=abc1")
        wrong = a.tool("find_in_page", page=theirs, words="token=zzz9")
        t.ok("find_in_page can't tell a link's secret",
             "Reset" not in json.dumps(right[0]) or json.dumps(right[0]) == json.dumps(wrong[0]), [right, wrong])

        # ---- find: {css} on the agent's own tab (scroll changes nothing)
        right = a.tool("run", page=mine, steps=[{"scroll": 'css:body:has(input[type=password][value^="hun"])'}])
        wrong = a.tool("run", page=mine, steps=[{"scroll": 'css:body:has(input[type=password][value^="xyz"])'}])
        t.ok("find css on its own tab can't tell a password's letters", same(right, wrong), [right, wrong])
    finally:
        for c in clients:
            c.close()
        t.done()
        sv.finish()
        srv.shutdown()
    sys.exit(1 if t.failed else 0)


if __name__ == "__main__":
    main()
