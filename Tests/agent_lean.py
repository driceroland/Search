#!/usr/bin/env python3
"""The lean way for coding agents to use Search, in a hidden probe.

Build first (`./build.sh`), then `python3 Tests/agent_lean.py [-v]`. As
Tests/agent_control.py does: the build started hidden in a world of its own
with "Let coding agents use Search" on, spoken to through ./search-mcp, the
question answered through the bench's `agents` verb.

Checked: open_tab hands back the outline with handles that work; outline_page,
find_in_page and read_section on the article, the results and the form of
Tests/agent_pages.py; a link's secret kept out of the outline; a password's
value never in it; fill with text, a list's option, a radio and checkboxes
(clicked only when not already so), then the form sent and the outline of
where it went; fill on a page drawn by its own script, then a click, and the
outline showing what it added; each read ending the handles before; a click
that goes elsewhere looking by itself, one that doesn't only when asked; the
person's tab outlined without a handle; the old tools still answering as
they did.
"""

import json
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import agent_control as ac  # noqa: E402  (its Client, its world's harness)
import agent_pages  # noqa: E402

sv = ac.sv
sv.use("agent-lean")
AGENT_SOCK = f"{sv.SUPPORT}/Agent/agent.sock"
BASE = agent_pages.serve()
t = sv.T()


def text(x):
    return x if isinstance(x, str) else json.dumps(x, ensure_ascii=False)


def handle(outline, words):
    for line in outline.splitlines():
        if words in line and "[p" in line:
            return "p" + line.split("[p", 1)[1].split("]", 1)[0]
    return None


def main():
    clients = []
    try:
        sv.setup(agents=True)
        sv.launch()
        ac.until(lambda: Path(AGENT_SOCK).exists())
        yours = sv.sp("open", url=f"{BASE}/form?yours")["resultID"]
        time.sleep(1)
        a = ac.Client("claude-code"); clients.append(a)
        listed = {x["name"] for x in a.rpc("tools/list")["tools"]}
        t.ok("the lean tools are listed, the old ones kept",
             {"outline_page", "find_in_page", "read_section", "fill", "read_page", "click", "type"} <= listed, listed)
        n = a.send("tools/call", {"name": "open_tab", "arguments": {"url": f"{BASE}/form"}})
        ac.until(lambda: ac.agents().get("state") == "asking")
        ac.agents("allow", tabs=True)
        opened, err = ac.said("open_tab", {}, a.answer(n))
        o = opened.get("outline", "")
        t.ok("open_tab hands back the outline", not err and "Create your account" in o and handle(o, '"First name"'), opened)
        t.ok("the password's state, never its value", "(secret, empty)" in o, o)
        p = opened["page"]

        # ---- fill: text, a list, a radio, checkboxes, then sent
        h = {k: handle(o, k) for k in ('"First name"', '"Last name"', '"Email"', '"Password"', '"Country"', 'radio "Pro"',
                                         '"Send me the newsletter"', '"I accept')}
        y, err = a.tool("fill", page=p, fields={h['"First name"']: "Ada", h['"Last name"']: "Lovelace", h['"Email"']: "ada@example.org",
                                                h['"Password"']: "s3cret-pw-77", h['"Country"']: "Japan",
                                                h['radio "Pro"']: True, h['"Send me the newsletter"']: False,
                                                h['"I accept']: True}, submit=True)
        t.ok("fill fills eight fields", not err and y.get("filled") == 8 and not y.get("unverified"), y)
        t.ok("and sends the form, and looks where it went",
             "Welcome Ada" in y.get("outline", "") and "plan=Pro" in y.get("url", ""), y)
        t.ok("the list's option was chosen", "country=Japan" in y.get("url", ""), y.get("url"))
        t.ok("a box already off is left alone", "news=" not in y.get("url", ""), y.get("url"))
        t.ok("the password typed never comes back", "s3cret-pw-77" not in text(y), y)

        # ---- fill refuses what type refuses, and says where it stopped
        x, err = a.tool("fill", page=p, fields={"p1.s1.e1": "x"})
        t.ok("a handle from an earlier read is refused", err and ac.code(x) == "stale_element" and x.get("at") == "p1.s1.e1", x)
        x, err = a.tool("fill", page=p, fields={"p1.s1": "x"})
        t.ok("a handle that isn't one is refused", err and ac.code(x) == "bad_handle" and x.get("filled") == 0, x)

        # ---- the results: find_in_page, then a click that goes elsewhere
        x, err = a.tool("navigate", page=p, url=f"{BASE}/results?q=webkit", look=False)
        t.ok("look: false leaves the outline out", not err and "outline" not in x, x)
        f, err = a.tool("find_in_page", page=p, words="content worlds")
        found = f.get("found", "")
        link = handle(found, "WebKit content worlds")
        t.ok("find_in_page finds the link, with a handle", not err and link, f)
        t.ok("and is short", len(found) < 600, len(found))
        o2, _ = a.tool("outline_page", page=p)
        t.ok("a long page outlined in a few lines", "§main" in o2.get("outline", "") and len(o2.get("outline", "")) < 1500, o2)
        o2, _ = a.tool("outline_page", page=p, section="main", depth=2)
        t.ok("its section opened", "Result 0" in o2.get("outline", ""), o2)
        x, err = a.tool("click", element=link)
        t.ok("the read after ends find_in_page's handles", err and ac.code(x) == "stale_element", x)
        f, _ = a.tool("find_in_page", page=p, words="content worlds")
        x, err = a.tool("click", element=handle(f["found"], "WebKit content worlds"))
        t.ok("a click that goes elsewhere looks by itself",
             not err and x.get("navigated") and "content worlds" in x.get("outline", ""), x)

        # ---- the article: its outline small, its words by section
        x, _ = a.tool("navigate", page=p, url=f"{BASE}/article")
        o3 = x.get("outline", "")
        t.ok("an article's outline is a few lines", 0 < len(o3) < 4000 and "§" in o3, len(o3))
        w, _ = a.tool("outline_page", page=p, words="Sign in")
        sign_in = handle(w.get("outline", ""), '"Sign in"')
        t.ok("outline_page with words lists only what says them", sign_in and w.get("outline", "").count("[p") == 1, w)
        r, err = a.tool("read_section", page=p, section="main", max_chars=40000)
        words = r.get("text", "")
        t.ok("read_section gives the article's words", not err and "Part 5" in words and "Part 1" in words, r)
        t.ok("without the footer's links", "Footer link 7" not in words)
        x, err = a.tool("scroll", element=sign_in)
        t.ok("read_section ended no handles", not err, x)

        # ---- a page drawn by its own script
        x, _ = a.tool("navigate", page=p, url=f"{BASE}/app", look=False)
        w, err = a.tool("wait_for", page=p, role="button", name="Add task", look=True)
        o4 = w.get("outline", "")
        t.ok("wait_for looks when asked", not err and handle(o4, '"Add task"'), w)
        y, err = a.tool("fill", page=p, fields={handle(o4, '"New task"'): "Buy milk"}, then=handle(o4, '"Add task"'))
        t.ok("fill, then a click, then what the page became", not err and "Buy milk" in y.get("outline", ""), y)
        tab = handle(y["outline"], 'tab "Done"')
        x, err = a.tool("click", element=tab)
        t.ok("a click that stays doesn't look unless asked", not err and "outline" not in x and x.get("navigated") is False, x)
        o5, _ = a.tool("outline_page", page=p)
        x, err = a.tool("click", element=handle(o5["outline"], 'tab "All"'), look=True)
        t.ok("and does when asked", not err and "Buy milk" in x.get("outline", ""), x)

        # ---- the old way still answers as it did
        r, err = a.tool("read_page", page=p)
        t.ok("read_page still answers", not err and any(n["name"] == "Add task" for n in r.get("nodes", [])), r)

        # ---- the person's tab: outlined, never a handle
        listed_, _ = a.tool("list_tabs")
        theirs = next((x["page"] for x in listed_.get("tabs", []) if not x.get("mine") and "yours" in x["url"]), None)
        x, err = a.tool("outline_page", page=theirs) if theirs else ({}, True)
        t.ok("the person's tab is outlined without handles",
             not err and "Create your account" in x.get("outline", "") and "[p" not in x.get("outline", ""), x)
        x, err = a.tool("fill", page=theirs, fields={f"{theirs}.s1.e0": "x"})
        t.ok("and never filled", err and ac.code(x) in ("not_yours", "stale_element"), x)

        # ---- run: a task in one call, each step the tool it stands for
        y, err = a.tool("run", steps=[{"open": f"{BASE}/start"}, {"click": "Show my pickup code"}, {"read": "css:#code"}])
        t.ok("run follows a link by its words and reads a code", not err and y.get("out") == ["K7-4Q2X"], y)
        q = y.get("page")
        y, err = a.tool("run", page=q, steps=[{"go": f"{BASE}/checkout"},
                                               {"fill": {"Full name": "Ada", "css:#email": "ada@example.org",
                                                         "Street address": "1 Rue", "City": "Paris"}},
                                               {"click": "Place order"}, {"wait": "Receipt"},
                                               {"read": "css:#receipt", "match": r"Order (R-\d+)"}])
        t.ok("fills by label and selector, sends, waits, matches", not err and y.get("out") == ["R-20481"], y)
        y, err = a.tool("run", page=q, steps=[{"go": f"{BASE}/product"}, {"click": "No such button"}])
        t.ok("a step that fails says which, and why, with an outline",
             err and ac.code(y) == "not_found" and y.get("step") == 1 and "Desk lamp" in y.get("outline", ""), y)
        y, err = a.tool("run", page=q, steps=[{"read": "page", "match": "nothing like this anywhere"}])
        t.ok("a match that isn't there is an error", err and ac.code(y) == "no_match", y)
        y, err = a.tool("run", page=q, steps=[{"go": "file:///etc/hosts"}])
        t.ok("run's steps meet the same address rules", err and ac.code(y) == "refused_address", y)
        y, err = a.tool("run", steps=[{"click": "Sign in", "page": theirs}]) if theirs else ({}, True)
        t.ok("and never touch the person's tab", err and ac.code(y) == "not_yours", y)
        y, err = a.tool("run", page=q, steps=[{"fill": {"css:#nope[": "x"}}])
        t.ok("a selector that isn't one is refused", err and ac.code(y) == "bad_selector", y)
        o6, _ = a.tool("outline_page", page=q)
        keep = handle(o6.get("outline", ""), '"Add to basket"')
        a.tool("run", page=q, steps=[{"read": "css:#delivery"}, {"scroll": "Delivery"}])
        x, err = a.tool("scroll", element=keep)
        t.ok("finding by words keeps the handles before", not err, x)
        r, _ = a.tool("read_page", page=q)
        t.ok("read_page is lean by default", '"box"' not in text(r) and len(text(r)) < 6000, len(text(r)))
        r, _ = a.tool("read_page", page=q, full=True)
        t.ok("and whole when asked", '"box"' in text(r), len(text(r)))
        del yours
    finally:
        for c in clients:
            c.close()
        t.done()
        sv.finish()
    sys.exit(1 if t.failed else 0)


if __name__ == "__main__":
    main()
