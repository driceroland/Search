#!/usr/bin/env python3
"""A coding agent's sticky notes (set_note, get_note, search_notes, delete_note:
AgentNotes.swift),
in a hidden probe.

Build first (`./build.sh`), then `python3 Tests/agent_notes.py [-v]`. As
Tests/agent_control.py does: the build started hidden in a world of its own
with "Let coding agents use Search" on, spoken to through ./search-mcp, the
question answered through the bench's `agents` verb. What the person's tab
shows of its notes is read through the bench's `notes` verb.

Checked: Use Sticky Notes off, refused; on, the first call still asks in the
window; a domain alone writes the site's note and a full address the page's,
both shown on the person's tab, with the keys the stickies use; written
again, replaced; www. and a scheme on a domain are the same site; Search's
own pages, an empty note and one too long refused, nothing written; a note
with a picture keeps it, the words added at its end, and refused when
together they'd be too long. get_note: a domain gives the site's note, a
page's address its own and its site's, with a picture counted, never sent;
refused while notes are off. search_notes: by words in a note's text or its
address, every word, a scope, a limit and how many more, all with no words.
delete_note: the one note there, a page's
leaving its site's, a note with a picture too, gone from the person's tab;
nothing there said as deleted: false.
"""

import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import agent_control as ac  # noqa: E402  (its Client, its world's harness)

sv = ac.sv
sv.use("agent-notes")
AGENT_SOCK = f"{sv.SUPPORT}/Agent/agent.sock"
t = sv.T()


def notes(tab, action="state", **f):
    return sv.cmd({"do": "notes", "id": tab, "action": action, **f})


def first(client, **args):
    """The first call, which asks in the window: allowed there."""
    n = client.send("tools/call", {"name": "set_note", "arguments": args})
    asked = ac.until(lambda: ac.agents().get("state") == "asking")
    ac.agents("allow")
    out = ac.said("set_note", args, client.answer(n))
    return asked, out


def main():
    clients = []
    try:
        # ---- off: refused, and said why
        sv.setup(agents=True)
        sv.launch()
        ac.until(lambda: Path(AGENT_SOCK).exists())
        a = ac.Client("claude-code"); clients.append(a)
        t.ok("set_note is listed", "set_note" in {x["name"] for x in a.rpc("tools/list")["tools"]})
        asked, (x, err) = first(a, url="example.com", note="hello")
        t.ok("off: the first call asks in the window", asked)
        t.ok("off: refused as notes_off", err and ac.code(x) == "notes_off" and "Sticky Notes" in x["error"]["hint"], x)
        for verb in ("get_note", "delete_note", "search_notes"):
            x, err = a.tool(verb, url="example.com")
            t.ok(f"off: {verb} refused as notes_off", err and ac.code(x) == "notes_off", x)
        a.close(); clients.clear()
        sv.finish()

        # ---- on
        sv.setup(agents=True, **{"notes.on": True})
        sv.launch()
        ac.until(lambda: Path(AGENT_SOCK).exists())
        one = sv.page("one")
        time.sleep(1)
        a = ac.Client("claude-code"); clients.append(a)

        asked, (x, err) = first(a, url="127.0.0.1", note="the whole site")
        t.ok("on: the first call asks in the window", asked)
        t.ok("a domain alone: the site's note, created",
             not err and x.get("note") == "created" and x.get("scope") == "site" and x.get("key") == "127.0.0.1", x)
        t.ok("…with a link to the site", x.get("link") == "https://127.0.0.1", x)
        st = notes(one)
        t.ok("…shown on the person's tab of that site", st["site"] == "the whole site" and st["siteKey"] == "127.0.0.1", st)

        x, err = a.tool("set_note", url=f"{sv.BASE}/one", note="just this page")
        t.ok("a full address: that page's note, created", not err and x.get("note") == "created" and x.get("scope") == "page", x)
        t.ok("…with a link to the page", x.get("link") == f"{sv.BASE}/one", x)
        st = notes(one)
        t.ok("…shown on that page, beside the site's", st["page"] == "just this page" and st["site"] == "the whole site", st)
        t.ok("…its title the tab's", any(n["scope"] == "page" and n["title"] == "one" for n in st["listed"]), st["listed"])

        x, err = a.tool("set_note", url=f"{sv.BASE}/one", note="written again\nover two lines")
        t.ok("written again: replaced", not err and x.get("note") == "replaced", x)
        t.ok("…and shown", notes(one)["page"] == "written again\nover two lines")
        x, err = a.tool("set_note", url=f"{sv.BASE}/one", note="written again\nover two lines")
        t.ok("the same words: unchanged", not err and x.get("note") == "unchanged", x)

        x, err = a.tool("set_note", url="example.com", note="for example")
        t.ok("a site not open anywhere", not err and x.get("note") == "created" and x.get("key") == "example.com", x)
        x, err = a.tool("set_note", url="https://www.example.com/", note="for example, again")
        t.ok("www. and a scheme: the same site, replaced",
             not err and x.get("note") == "replaced" and x.get("key") == "example.com", x)
        listed = notes(one)["listed"]
        t.ok("…one note for it in the list",
             [n["text"] for n in listed if n["scope"] == "site" and n["title"] == "example.com"] == ["for example, again"], listed)
        count = notes(one)["count"]

        # ---- get_note
        x, err = a.tool("get_note", url="www.example.com")
        t.ok("get_note, a domain: the site's note only",
             not err and x.get("site", {}).get("text") == "for example, again" and "page" not in x, x)
        x, err = a.tool("get_note", url=f"{sv.BASE}/one")
        t.ok("get_note: each note with its link",
             x["page"]["link"] == f"{sv.BASE}/one" and x["site"]["link"] == "https://127.0.0.1", x)
        t.ok("get_note, a page: its own note and its site's",
             not err and x["page"]["text"] == "written again\nover two lines" and x["site"]["text"] == "the whole site"
             and x["site"]["key"] == "127.0.0.1", x)
        x, err = a.tool("get_note", url=f"{sv.BASE}/nowhere")
        t.ok("get_note, a page with none of its own: null, the site's still", not err and x["page"] is None
             and x["site"]["text"] == "the whole site", x)
        x, err = a.tool("get_note", url="search://settings")
        t.ok("get_note: Search's own pages refused", err and ac.code(x) == "refused_address", x)

        # ---- refused, nothing written
        for url, code in (("search://settings", "refused_address"), ("file:///etc/hosts", "refused_address"),
                          ("mailto:a@b.c", "refused_address"), ("", "bad_request")):
            x, err = a.tool("set_note", url=url, note="no")
            t.ok(f"{url or 'no url'}: {code}", err and ac.code(x) == code, x)
        x, err = a.tool("set_note", url=f"{sv.BASE}/one", note="   \n ")
        t.ok("an empty note is refused, not a delete", err and ac.code(x) == "empty_note", x)
        x, err = a.tool("set_note", url=f"{sv.BASE}/one", note="x" * 4001)
        t.ok("a note too long is refused", err and ac.code(x) == "too_long" and "4,000" in x["error"]["message"], x)
        st = notes(one)
        t.ok("…nothing written by any of them", st["page"] == "written again\nover two lines" and st["count"] == count, st)

        # ---- a note with a picture: kept, the words added at its end
        two = sv.page("two")
        time.sleep(1)
        notes(two, "show", scope="page"); time.sleep(0.6)
        notes(two, "paste", text="mine"); time.sleep(0.3)
        notes(two, "paste", picture=[400, 200]); time.sleep(0.9)
        notes(two, "close", scope="page"); time.sleep(0.6)
        st = notes(two)
        t.ok("the person's note on page two has a picture", st["pagePictures"] == 1 and st["page"].startswith("mine"), st)
        x, err = a.tool("set_note", url=f"{sv.BASE}/two", note="added by the agent")
        t.ok("set on it: appended, and said why", not err and x.get("note") == "appended" and "pictures" in x.get("why", ""), x)
        st = notes(two)
        t.ok("…the picture kept, the words at its end",
             st["pagePictures"] == 1 and st["page"].startswith("mine") and st["page"].endswith("\nadded by the agent"), st)
        before = st["page"]
        x, err = a.tool("set_note", url=f"{sv.BASE}/two", note="y" * 3995)
        t.ok("together too long: refused", err and ac.code(x) == "too_long" and "together" in x["error"]["message"], x)
        st = notes(two)
        t.ok("…nothing written", st["page"] == before and st["pagePictures"] == 1, st)
        x, err = a.tool("get_note", url=f"{sv.BASE}/two")
        t.ok("get_note: the picture counted, its words given",
             not err and x["page"]["pictures"] == 1 and x["page"]["text"] == before, x)

        # ---- search_notes
        x, err = a.tool("search_notes")
        t.ok("search_notes with no words: every note, newest first",
             not err and x.get("found") == 4 and x["notes"][0]["key"].endswith("/two"), x)
        x, err = a.tool("search_notes", query="AGAIN")
        t.ok("by a note's words, any case",
             not err and sorted(n["text"] for n in x["notes"]) == ["for example, again", "written again\nover two lines"], x)
        x, err = a.tool("search_notes", query="example.com")
        t.ok("by its address", not err and [n["key"] for n in x["notes"]] == ["example.com"], x)
        t.ok("…with its link", x["notes"] and x["notes"][0].get("link") == "https://example.com", x)
        x, err = a.tool("search_notes", query="again example")
        t.ok("every word must match", not err and [n["text"] for n in x["notes"]] == ["for example, again"], x)
        x, err = a.tool("search_notes", query="again", scope="page")
        t.ok("a scope", not err and [n["scope"] for n in x["notes"]] == ["page"], x)
        x, err = a.tool("search_notes", limit=1)
        t.ok("a limit, and how many more", not err and len(x["notes"]) == 1 and x["found"] == 4 and "3 more" in x["more"], x)
        x, err = a.tool("search_notes", query="nothing like this")
        t.ok("nothing found: an empty list", not err and x["found"] == 0 and x["notes"] == [], x)
        x, err = a.tool("search_notes", scope="everywhere")
        t.ok("a scope that isn't one is refused", err and ac.code(x) == "bad_request", x)

        # ---- delete_note
        x, err = a.tool("delete_note", url=f"{sv.BASE}/one")
        t.ok("delete_note, a page: deleted, and what it said",
             not err and x.get("deleted") is True and x.get("was") == "written again\nover two lines", x)
        st = notes(one)
        t.ok("…gone from the person's tab, the site's note stays", st["page"] is None and st["site"] == "the whole site", st)
        x, err = a.tool("delete_note", url=f"{sv.BASE}/one")
        t.ok("deleted again: nothing there, said as deleted: false", not err and x.get("deleted") is False, x)
        x, err = a.tool("delete_note", url=f"{sv.BASE}/two")
        t.ok("a note with a picture: deleted too", not err and x.get("deleted") is True and x.get("pictures") == 1, x)
        t.ok("…gone", notes(two)["page"] is None)
        x, err = a.tool("delete_note", url="127.0.0.1")
        t.ok("a domain: the site's note deleted", not err and x.get("deleted") is True and x.get("scope") == "site", x)
        t.ok("…gone from the person's tab", notes(one)["site"] is None)
        x, err = a.tool("delete_note", url="mailto:a@b.c")
        t.ok("delete_note: other schemes refused", err and ac.code(x) == "refused_address", x)
    finally:
        for c in clients:
            c.close()
        t.done()
        sv.finish()
    sys.exit(1 if t.failed else 0)


if __name__ == "__main__":
    main()
