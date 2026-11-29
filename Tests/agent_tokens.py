#!/usr/bin/env python3
"""What an agent pays to use Search: tokens, round trips and time, measured.

Build first (`./build.sh`), then `python3 Tests/agent_tokens.py [--json FILE]`.
A hidden probe Search in a world of its own (SEARCH_PROBE, as
Tests/agent_control.py starts it), spoken to through ./search-mcp as a coding
agent would, on the four pages of Tests/agent_pages.py: an article to read, a
form to fill and send, a link to find in a list of results, and a page drawn
by its own script. Each task is done twice where it can be: the way the
tools first asked for (read_page after every step), and the lean way
(outline_page, find_in_page, read_section, fill, actions that look).

Tokens are counted as characters / 4 of what each tool hands back, the text
an agent's model reads; a picture is counted as Claude counts one
(width × height / 750). The tool list an agent is given once, at the start,
is counted too. Nothing is asserted but that each task ends where it
should: this is a measurement, kept so the next change can be measured the
same way.
"""

import json
import os
import statistics
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import agent_pages  # noqa: E402
import split_view as sv  # noqa: E402

sv.use("agent-tokens")
ROOT = Path(__file__).resolve().parents[1]
AGENT_SOCK = f"{sv.SUPPORT}/Agent/agent.sock"
BASE = agent_pages.serve()

import subprocess  # noqa: E402


class Client:
    def __init__(self):
        self.p = subprocess.Popen([str(ROOT / "search-mcp"), "--world", sv.W], stdin=subprocess.PIPE,
                                  stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True,
                                  start_new_session=True)
        self.n = 0
        self.calls = []
        init = self.rpc("initialize", {"protocolVersion": "2025-06-18", "capabilities": {},
                                       "clientInfo": {"name": "claude-code"}})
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

    def tool(self, name, /, **args):
        began = time.perf_counter()
        out = self.rpc("tools/call", {"name": name, "arguments": args})
        ms = (time.perf_counter() - began) * 1000
        return self.record(name, args, out, ms)

    def record(self, name, args, out, ms):
        chars, image = 0, 0
        for c in out["content"]:
            if c["type"] == "text":
                chars += len(c["text"])
            elif c["type"] == "image":
                import base64
                import struct
                png = base64.b64decode(c["data"])
                w, h = struct.unpack(">II", png[16:24])
                image += w * h // 750
        # What the model reads of the call itself: its name and arguments.
        asked = len(name) + len(json.dumps(args))
        self.calls.append({"tool": name, "chars": chars, "tokens": chars // 4 + image, "image": image,
                           "asked": asked // 4, "ms": round(ms)})
        content = out["content"]
        if len(content) == 1 and content[0]["type"] == "text":
            try:
                return json.loads(content[0]["text"]), bool(out.get("isError"))
            except ValueError:
                return content[0]["text"], bool(out.get("isError"))
        return content, bool(out.get("isError"))

    def close(self):
        try:
            self.p.stdin.close()
            self.p.wait(5)
        except Exception:
            self.p.kill()


def node(read, role, name):
    return next((n for n in read["nodes"] if n["role"] == role and n["name"].startswith(name)), None)


def handle(outline, words):
    """The handle on the outline's line that says these words."""
    text = outline if isinstance(outline, str) else outline.get("outline") or outline.get("found") or ""
    for line in text.splitlines():
        if words in line and "[" in line:
            return line.split("[", 1)[1].split("]", 1)[0]
    raise AssertionError(f"no line says {words!r} in:\n{text}")


def text_of(x):
    return json.dumps(x, ensure_ascii=False) if not isinstance(x, str) else x


# ---- the tasks, the way the tools first asked for

def read_article_full(c):
    x, _ = c.tool("open_tab", url=f"{BASE}/article")
    p = x["page"]
    r, _ = c.tool("read_page", page=p, **WHOLE)
    assert "Part 5" in r["text"]
    c.tool("close_tab", page=p)


def fill_form_full(c):
    x, _ = c.tool("open_tab", url=f"{BASE}/form")
    p = x["page"]
    r, _ = c.tool("read_page", page=p, **WHOLE)
    for name, value in (("First name", "Ada"), ("Last name", "Lovelace"), ("Email", "ada@example.org"),
                        ("Password", "correct-horse-1")):
        c.tool("type", element=node(r, "textbox", name)["element"], text=value)
    c.tool("click", element=node(r, "radio", "Pro")["element"])
    c.tool("click", element=node(r, "checkbox", "I accept")["element"])
    c.tool("click", element=node(r, "button", "Create account")["element"])
    r, _ = c.tool("read_page", page=p, **WHOLE)
    assert "Welcome Ada" in r["text"], r
    c.tool("close_tab", page=p)


def find_link_full(c):
    x, _ = c.tool("open_tab", url=f"{BASE}/results?q=webkit")
    p = x["page"]
    r, _ = c.tool("read_page", page=p, **WHOLE)
    c.tool("click", element=node(r, "link", "WebKit content worlds")["element"])
    r, _ = c.tool("read_page", page=p, **WHOLE)
    assert "content worlds" in r["title"], r
    c.tool("close_tab", page=p)


def app_full(c):
    x, _ = c.tool("open_tab", url=f"{BASE}/app")
    p = x["page"]
    c.tool("wait_for", page=p, role="button", name="Add task")
    r, _ = c.tool("read_page", page=p, **WHOLE)
    c.tool("type", element=node(r, "textbox", "New task")["element"], text="Buy milk")
    c.tool("click", element=node(r, "button", "Add task")["element"])
    r, _ = c.tool("read_page", page=p, **WHOLE)
    assert "Buy milk" in r["text"], r
    c.tool("close_tab", page=p)


# ---- the same, the lean way

def read_article_lean(c):
    x, _ = c.tool("open_tab", url=f"{BASE}/article", look=False)
    p = x["page"]
    r, _ = c.tool("read_section", page=p, section="main", max_chars=20000)
    assert "Part 5" in text_of(r), r
    c.tool("close_tab", page=p)


def fill_form_lean(c):
    x, _ = c.tool("open_tab", url=f"{BASE}/form")
    p = x["page"]
    o = x["outline"]
    fields = {handle(o, '"First name"'): "Ada", handle(o, '"Last name"'): "Lovelace",
              handle(o, '"Email"'): "ada@example.org", handle(o, '"Password"'): "correct-horse-1",
              handle(o, '"Country"'): "Japan", handle(o, 'radio "Pro"'): True, handle(o, '"I accept'): True}
    y, err = c.tool("fill", page=p, fields=fields, submit=True)
    assert not err and "Welcome Ada" in text_of(y), y
    c.tool("close_tab", page=p)


def find_link_lean(c):
    x, _ = c.tool("open_tab", url=f"{BASE}/results?q=webkit", look=False)
    p = x["page"]
    f, _ = c.tool("find_in_page", page=p, words="content worlds")
    y, _ = c.tool("click", element=handle(f, "content worlds"))
    assert "content worlds" in y["title"], y
    c.tool("close_tab", page=p)


def app_lean(c):
    x, _ = c.tool("open_tab", url=f"{BASE}/app", look=False)
    p = x["page"]
    w, _ = c.tool("wait_for", page=p, role="button", name="Add task", look=True)
    o = w["outline"]
    y, err = c.tool("fill", page=p, fields={handle(o, '"New task"'): "Buy milk"}, then=handle(o, '"Add task"'))
    assert not err and "Buy milk" in text_of(y), y
    c.tool("close_tab", page=p)


TASKS = [
    ("read an article", read_article_full, read_article_lean),
    ("fill a form and send it", fill_form_full, fill_form_lean),
    ("find a result and open it", find_link_full, find_link_lean),
    ("add a task in a script-drawn app", app_full, app_lean),
]


def per_page(c):
    """What one look at each page costs, tool by tool."""
    out = {}
    for path in ("article", "form", "results?q=webkit", "app"):
        x, _ = c.tool("open_tab", url=f"{BASE}/{path}", look=False) if lean else c.tool("open_tab", url=f"{BASE}/{path}")
        p = x["page"]
        if path == "app":
            c.tool("wait_for", page=p, role="button", name="Add task")
        row = {}
        for name, args in (("read_page", {}), ("read_page full", {"full": True}), ("read_page text:false", {"text": False}),
                           ("outline_page", {}), ("read_section", {}), ("screenshot", {})):
            if name.split()[0] not in tools:
                continue
            c.tool(name.split()[0], page=p, **args)
            row[name] = c.calls[-1]["tokens"]
        out[path.split("?")[0]] = row
        c.tool("close_tab", page=p)
    return out


def run(c, which):
    out = {}
    for title, full, slim in TASKS:
        f = full if which == "full" else slim
        laps = []
        for _ in range(REPEAT):
            c.calls = []
            f(c)
            laps.append(list(c.calls))
        calls = laps[-1]
        out[title] = {
            "calls": len(calls),
            "tokens": sum(x["tokens"] for x in calls),
            "asked": sum(x["asked"] for x in calls),
            "ms": round(statistics.median(sum(x["ms"] for x in lap) for lap in laps)),
            "steps": [(x["tool"], x["tokens"], x["ms"]) for x in calls],
        }
    return out


REPEAT = 3
tools = set()
# The read_page way as it first was: everything, which read_page now gives
# only when asked (full: true).
WHOLE = {}
lean = False


def main():
    global tools, lean
    report = {}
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
        lean = {"outline_page", "fill"} <= tools
        if "run" in tools:
            WHOLE["full"] = True
        report["tool list tokens"] = (len(json.dumps(listed)) + len(c.instructions)) // 4
        report["tools"] = sorted(tools)
        # The question in the window, answered as a test run can.
        n = c.send("tools/call", {"name": "list_tabs", "arguments": {}})
        for _ in range(100):
            if sv.cmd({"do": "agents"}).get("state") == "asking":
                break
            time.sleep(0.1)
        sv.cmd({"do": "agents", "action": "allow"})
        c.answer(n)
        # One warm-up, so the first page's process start isn't counted.
        x, _ = c.tool("open_tab", url=f"{BASE}/article")
        c.tool("close_tab", page=x["page"])
        report["per page"] = per_page(c)
        report["tasks, read_page way"] = run(c, "full")
        if lean:
            report["tasks, lean way"] = run(c, "slim")
    finally:
        if c:
            try:
                c.tool("disconnect")
            except Exception:
                pass
            c.close()
        sv.finish()
    print(f"tool list: {report['tool list tokens']} tokens, {len(report['tools'])} tools")
    print("\nper page (tokens of one call):")
    for page, row in report["per page"].items():
        print(f"  {page:8} " + "  ".join(f"{k}={v}" for k, v in row.items()))
    for way in ("tasks, read_page way", "tasks, lean way"):
        if way not in report:
            continue
        print(f"\n{way}:")
        for title, r in report[way].items():
            print(f"  {title:34} {r['calls']:2} calls {r['tokens']:6} tokens {r['ms']:5} ms")
            if "-v" in sys.argv:
                for s in r["steps"]:
                    print(f"      {s[0]:14} {s[1]:6} tok {s[2]:5} ms")
    if "--json" in sys.argv:
        Path(sys.argv[sys.argv.index("--json") + 1]).write_text(json.dumps(report, indent=1))


if __name__ == "__main__":
    main()
