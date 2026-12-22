#!/usr/bin/env python3
"""GitHub's pull request inbox as a live folder (GitHubPRs.swift), in a
hidden probe.

Build first (`./build.sh`), then `python3 Tests/github_live_folder.py`. The
API is split_view.py's own local server (/search/issues); nothing leaves
the Mac and nothing is shown. A token is put in memory through the bench,
as a test run keeps it, and the two searches are merged newest first.
"""
import subprocess
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("github-live")
t = sv.T()


def pf(**f): return sv.cmd({"do": "pinfolder", **f})


def live(st, name="GitHub Pull Requests"):
    return next((f for f in st.get("folders", []) if f["name"] == name), None)


try:
    sv.setup(sidebar=True)
    subprocess.run(["defaults", "write", sv.SUITE, "github.testAPI", "-string", sv.BASE])
    sv.launch()
    a = sv.page("a"); sv.page("front")
    pf(action="on"); pf(action="pin", id=a)

    # Without a token no folder is made, and the reason names the token.
    try:
        pf(action="live", url="https://github.com/pulls/inbox")
        t.ok("without a token: refused, no folder made", False, "it was made")
    except RuntimeError as e:
        t.ok("without a token: refused, and it says why", "GitHub token" in str(e), str(e))

    pf(action="github", token="probe-token")
    st = pf(action="live", url="https://github.com/pulls/inbox")
    folder = live(st)
    t.ok("the inbox URL makes a live folder", folder is not None, st.get("folders"))
    t.ok("its feed is GitHub's inbox", folder and folder["feed"] == "https://github.com/pulls/inbox", folder)
    rows = (folder or {}).get("items", [])
    titles = [i[0] for i in rows]
    links = [i[1] for i in rows]
    states = [i[2] for i in rows]
    roles = [i[3] for i in rows]
    t.ok("the searches merged once each, reviews before attention",
         titles == ["Fix the inbox", "Shared PR", "Assigned PR", "Your PR", "Mentioned PR"], titles)
    t.ok("each goes to its pull request page",
         links == ["https://github.com/o/r/pull/2", "https://github.com/o/r/pull/3",
                   "https://github.com/o/r/pull/5", "https://github.com/o/r/pull/4",
                   "https://github.com/o/r/pull/6"], links)
    t.ok("each keeps its open or draft state", states == ["open", "draft", "open", "open", "open"], states)
    t.ok("each keeps why it is in the inbox",
         roles == ["review", "review", "assigned", "authored", "involved"], roles)
    flat = [str(x) for x in st.get("lines") or []]
    t.ok("its pull requests are drawn under it", any("'item'" in x and "Fix the inbox" in x for x in flat), flat)

    st = pf(action="move", id=a, folder="GitHub Pull Requests")
    t.ok("a pin can't go in it: it stays at the top", ["a", None] in (st.get("saved") or []), st.get("saved"))

    st = pf(action="openitem", name="GitHub Pull Requests", title="Your PR")
    t.ok("a pull request opens in a tab, not as a pin", st.get("front") == {"pinned": False}, st.get("front"))

    # Forgotten token: refresh fails, the pull requests already read stay.
    pf(action="github")
    st = pf(action="refresh", name="GitHub Pull Requests")
    folder = live(st)
    titles = [i[0] for i in (folder or {}).get("items", [])]
    t.ok("a refresh without a token says so and keeps its pulls",
         folder and folder.get("failed") is True
         and titles == ["Fix the inbox", "Shared PR", "Assigned PR", "Your PR", "Mentioned PR"], folder)
finally:
    t.done(); sv.finish()
sys.exit(1 if t.failed else 0)
