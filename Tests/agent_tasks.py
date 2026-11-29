#!/usr/bin/env python3
"""Three everyday agent tasks, timed and counted, the way a user compared
Search with another browser's command line (Codex CLI, loopback pages):

    read a delivery time on a page
    follow a link and read a code on the next page
    fill four fields and verify a local receipt

Build first (`./build.sh`), then `python3 Tests/agent_tasks.py [-v] [--json FILE]`.
A hidden probe Search in a world of its own (SEARCH_PROBE, as
Tests/agent_control.py starts it), spoken to through ./search-mcp (or the one
SEARCH_MCP names, to measure an older one) as a coding agent would, on the
pages of Tests/agent_pages.py. Each task is done every way the tools on hand
allow: as Codex did with 1.0.22 (open_tab, read_page, a handle per step),
the lean way (the outline actions return, find_in_page, fill), and in one
call (run), when there is one.

Counted per task: tool calls, bytes and tokens of what the tools hand back
(o200k_base through tiktoken when it is installed, else characters / 4), the
tokens of what was asked, and wall time of the calls (median of REPEAT runs,
verification calls included, closing the tab not). The bucket of requests
Search takes at once (AgentPace: 8, then 5 a second) is let fill between
runs, as it would between an agent's turns. Also: what one default read of a
180-section manual costs, and how its answer is reached cheaply.
"""

import json
import os
import re
import statistics
import subprocess
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import agent_pages  # noqa: E402
import split_view as sv  # noqa: E402

sv.use("agent-tasks")
ROOT = Path(__file__).resolve().parents[1]
MCP = os.environ.get("SEARCH_MCP") or str(ROOT / "search-mcp")
AGENT_SOCK = f"{sv.SUPPORT}/Agent/agent.sock"
BASE = agent_pages.serve()
REPEAT = int(os.environ.get("REPEAT", "5"))

try:
    import tiktoken  # noqa: E402

    ENC = tiktoken.get_encoding("o200k_base")

    def tokens(text):
        return len(ENC.encode(text))

    COUNTED = "o200k_base"
except Exception:  # noqa: BLE001
    def tokens(text):
        return (len(text) + 3) // 4

    COUNTED = "chars/4"


class Client:
    def __init__(self):
        self.p = subprocess.Popen([MCP, "--world", sv.W], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                  stderr=subprocess.DEVNULL, text=True, start_new_session=True)
        self.n = 0
        self.calls = []
        init = self.rpc("initialize", {"protocolVersion": "2025-06-18", "capabilities": {},
                                       "clientInfo": {"name": "codex-mcp-client"}})
        self.instructions = init.get("instructions", "")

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

    def tool(self, name, /, counted=True, **args):
        began = time.perf_counter()
        out = self.rpc("tools/call", {"name": name, "arguments": args})
        ms = (time.perf_counter() - began) * 1000
        text = "".join(c.get("text", "") for c in out["content"] if c["type"] == "text")
        if counted:
            self.calls.append({"tool": name, "bytes": len(text.encode()), "tokens": tokens(text),
                               "asked": tokens(name + json.dumps(args)), "ms": ms})
        try:
            return json.loads(text), bool(out.get("isError"))
        except ValueError:
            return text, bool(out.get("isError"))

    def close(self):
        try:
            self.p.stdin.close()
            self.p.wait(5)
        except Exception:  # noqa: BLE001
            self.p.kill()


def node(read, role, name):
    return next(n for n in read["nodes"] if n["role"] == role and n["name"].startswith(name))


def handle(text, words):
    for line in text.splitlines():
        if words in line and "[p" in line:
            return "p" + line.split("[p", 1)[1].split("]", 1)[0]
    raise AssertionError(f"no line says {words!r} in:\n{text}")


def said(x):
    return x if isinstance(x, str) else json.dumps(x, ensure_ascii=False)


DELIVERY = "Tuesday 3 December"
CODE = "K7-4Q2X"
PEOPLE = {"name": "Ada Lovelace", "email": "ada@example.org", "street": "12 St James's Square", "city": "London"}


# ---- as Codex did with 1.0.22: open, read everything, a handle per step

def delivery_read(c):
    x, _ = c.tool("open_tab", url=f"{BASE}/product")
    r, _ = c.tool("read_page", page=x["page"])
    assert DELIVERY in said(r), r
    return x["page"]


def code_read(c):
    x, _ = c.tool("open_tab", url=f"{BASE}/start")
    r, _ = c.tool("read_page", page=x["page"])
    c.tool("click", element=node(r, "link", "Show my pickup code")["element"])
    r, _ = c.tool("read_page", page=x["page"])
    assert CODE in said(r), r
    return x["page"]


def form_read(c):
    x, _ = c.tool("open_tab", url=f"{BASE}/checkout")
    r, _ = c.tool("read_page", page=x["page"])
    for label, key in (("Full name", "name"), ("Email", "email"), ("Street address", "street"), ("City", "city")):
        c.tool("type", element=node(r, "textbox", label)["element"], text=PEOPLE[key])
    c.tool("click", element=node(r, "button", "Place order")["element"])
    r, _ = c.tool("read_page", page=x["page"])
    assert "R-20481" in said(r) and "London" in said(r), r
    return x["page"]


# ---- the lean way: the outline actions hand back, find_in_page, fill

def delivery_lean(c):
    x, _ = c.tool("open_tab", url=f"{BASE}/product", look=False)
    f, _ = c.tool("find_in_page", page=x["page"], words="delivered")
    assert DELIVERY in said(f), f
    return x["page"]


def code_lean(c):
    x, _ = c.tool("open_tab", url=f"{BASE}/start", look=False)
    f, _ = c.tool("find_in_page", page=x["page"], words="pickup code")
    y, _ = c.tool("click", element=handle(f["found"], "pickup code"))
    if CODE not in said(y):
        y, _ = c.tool("read_section", page=x["page"], section="main")
    assert CODE in said(y), y
    return x["page"]


def form_lean(c):
    x, _ = c.tool("open_tab", url=f"{BASE}/checkout")
    o = x["outline"]
    fields = {handle(o, '"Full name"'): PEOPLE["name"], handle(o, '"Email"'): PEOPLE["email"],
              handle(o, '"Street address"'): PEOPLE["street"], handle(o, '"City"'): PEOPLE["city"]}
    y, err = c.tool("fill", page=x["page"], fields=fields, then=handle(o, '"Place order"'), look=False)
    f, _ = c.tool("find_in_page", page=x["page"], words="Order R-")
    assert not err and "London" in said(f), (y, f)
    return x["page"]


# ---- one call

def delivery_run(c):
    y, err = c.tool("run", steps=[{"open": f"{BASE}/product"}, {"read": "css:#delivery strong"}])
    assert not err and DELIVERY in said(y), y
    return y["page"]


def code_run(c):
    y, err = c.tool("run", steps=[{"open": f"{BASE}/start"}, {"click": "Show my pickup code"}, {"read": "css:#code"}])
    assert not err and CODE in said(y), y
    return y["page"]


def form_run(c):
    y, err = c.tool("run", steps=[
        {"open": f"{BASE}/checkout"},
        {"fill": {"Full name": PEOPLE["name"], "Email": PEOPLE["email"], "Street address": PEOPLE["street"],
                  "City": PEOPLE["city"]}},
        {"click": "Place order"},
        {"read": "css:#receipt"},
    ])
    assert not err and "R-20481" in said(y) and "London" in said(y), y
    return y["page"]


TASKS = [
    ("read a delivery time", {"1.0.22 way": delivery_read, "lean": delivery_lean, "run": delivery_run}),
    ("follow a link, read a code", {"1.0.22 way": code_read, "lean": code_lean, "run": code_run}),
    ("fill 4 fields, verify receipt", {"1.0.22 way": form_read, "lean": form_lean, "run": form_run}),
]
ARDIA = {"read a delivery time": (349, 1, 66), "follow a link, read a code": (570, 1, 66),
         "fill 4 fields, verify receipt": (742, 1, 73)}


def measure(c, f):
    laps = []
    for _ in range(REPEAT):
        time.sleep(2)  # the request bucket full again, as between an agent's turns
        c.calls = []
        page = f(c)
        laps.append(list(c.calls))
        c.tool("close_tab", counted=False, page=page)
    calls = laps[-1]
    return {
        "calls": len(calls),
        "bytes": sum(x["bytes"] for x in calls),
        "tokens": sum(x["tokens"] for x in calls),
        "asked": sum(x["asked"] for x in calls),
        "ms": round(statistics.median(sum(x["ms"] for x in lap) for lap in laps)),
        "ms_min": round(min(sum(x["ms"] for x in lap) for lap in laps)),
        "steps": [(x["tool"], x["tokens"], round(x["ms"])) for x in calls],
    }


def manual(c, tools):
    out = {}
    x, _ = c.tool("open_tab", counted=False, url=f"{BASE}/manual", look=False)
    p = x["page"]
    c.calls = []
    c.tool("read_page", page=p)
    out["read_page default"] = {k: c.calls[-1][k] for k in ("bytes", "tokens")}
    c.tool("read_page", page=p, max_nodes=0, max_text=256)
    out["read_page max_nodes:0 max_text:256"] = {k: c.calls[-1][k] for k in ("bytes", "tokens")}
    if "find_in_page" in tools:
        f, _ = c.tool("find_in_page", page=p, words="reset the controller")
        out["find_in_page"] = {k: c.calls[-1][k] for k in ("bytes", "tokens")}
        out["find_in_page"]["answer"] = "12 seconds" in said(f)
    if "run" in tools:
        y, _ = c.tool("run", steps=[{"read": "page", "page": p, "match": r"hold the reset button for ([^.]+)"}])
        out["run read+match"] = {k: c.calls[-1][k] for k in ("bytes", "tokens")}
        out["run read+match"]["answer"] = "12 seconds" in said(y)
    c.tool("close_tab", counted=False, page=p)
    return out


def main():
    report = {"counted": COUNTED, "mcp": MCP}
    c = None
    try:
        sv.setup(agents=True)
        sv.launch()
        for _ in range(100):
            if os.path.exists(AGENT_SOCK):
                break
            time.sleep(0.1)
        c = Client()
        listed = c.rpc("tools/list")["tools"]
        tools = {t["name"] for t in listed}
        report["tool list"] = {"tools": len(listed), "tokens": tokens(json.dumps(listed) + c.instructions)}
        n = c.send("tools/call", {"name": "list_tabs", "arguments": {}})
        for _ in range(100):
            if sv.cmd({"do": "agents"}).get("state") == "asking":
                break
            time.sleep(0.1)
        sv.cmd({"do": "agents", "action": "allow"})
        c.answer(n)
        x, _ = c.tool("open_tab", counted=False, url=f"{BASE}/product")
        c.tool("close_tab", counted=False, page=x["page"])
        for title, ways in TASKS:
            row = report.setdefault("tasks", {}).setdefault(title, {})
            for way, f in ways.items():
                if way == "run" and "run" not in tools or way == "lean" and "fill" not in tools:
                    continue
                row[way] = measure(c, f)
        report["manual"] = manual(c, tools)
    finally:
        if c:
            try:
                c.tool("disconnect", counted=False)
            except Exception:  # noqa: BLE001
                pass
            c.close()
        sv.finish()
    print(f"tokens counted as {COUNTED}; tool list {report['tool list']['tokens']} tokens, "
          f"{report['tool list']['tools']} tools; median of {REPEAT}")
    for title, row in report["tasks"].items():
        a = ARDIA[title]
        print(f"\n{title}   (Ardia, M4 Max: {a[0]} ms, {a[1]} call, {a[2]} tokens)")
        for way, r in row.items():
            print(f"  {way:11} {r['calls']:2} calls {r['bytes']:6} B {r['tokens']:5} tok (asked {r['asked']:3})"
                  f" {r['ms']:5} ms (min {r['ms_min']})")
            if "-v" in sys.argv:
                for s in r["steps"]:
                    print(f"      {s[0]:14} {s[1]:6} tok {s[2]:5} ms")
    print("\na 180-section manual:")
    for k, v in report["manual"].items():
        print(f"  {k:36} {v['bytes']:6} B {v['tokens']:6} tok" + (f"  answer: {v['answer']}" if "answer" in v else ""))
    if "--json" in sys.argv:
        Path(sys.argv[sys.argv.index("--json") + 1]).write_text(json.dumps(report, indent=1))


if __name__ == "__main__":
    main()
