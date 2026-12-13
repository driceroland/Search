#!/usr/bin/env python3
"""Restart real, hidden Search windows with isolated settings and session files.

Build with ./build.sh, then run python3 Tests/fresh_window_matrix.py.
"""
import json
import subprocess
import sys
from pathlib import Path

import split_view as sv


def url(name):
    return f"{sv.BASE}/{name}"


def action(kind, window=1, **fields):
    return sv.cmd({"do": kind, "window": window, **fields})


def open_tab(window, name):
    return sv.sp("open", window=window, url=url(name))["resultID"]


def state(window):
    return sv.sp("state", window=window)


def windows(**fields):
    return sv.cmd({"do": "windows", **fields})["windows"]


def make_group(window, name, *members, folded=False):
    action("group", window, id=members[0], new=True, name=name)
    for member in members[1:]:
        action("group", window, id=member, name=name)
    action("group", window, name=name, colour=2)
    if folded:
        action("group", window, name=name, fold=True)
    return groups(window)


def groups(window):
    tabs = {tab["id"]: tab["url"] for tab in state(window)["tabs"]}
    return [{**group, "tabs": [tabs[tab] for tab in group["tabs"]]}
            for group in action("group", window)["groups"]]


def on_blank(window):
    row = state(window)
    return any(tab["id"] == row["activeID"] and tab["blank"] for tab in row["tabs"])


def restart(fresh, link=None):
    sv.quit()
    records = json.loads(Path(sv.SUPPORT, "windows.json").read_text())
    set_pref("start.fresh", fresh)
    sv.launch(link=link)
    return records


def set_pref(key, value):
    subprocess.run(["defaults", "write", sv.SUITE, key, "-bool", str(value).lower()], check=True)


def independent(t, fresh, sidebar):
    sv.setup(sidebar=sidebar, splitView=True, **{"tabs.mirror": False})
    sv.launch()
    pin = open_tab(1, "shared-pin")
    action("pin", id=pin)
    windows(action="new")
    a = open_tab(2, "group-first")
    b = open_tab(2, "group-second")
    pair = sv.sp("pair", window=2, id=b, **{"with": a}, side="right")["splits"][0]
    sv.sp("fraction", window=2, split=pair["id"], fraction=0.3)
    going = open_tab(2, "loose")
    keep = open_tab(2, "named")
    sv.sp("name", window=2, id=keep, name="Reference")
    sv.sp("pair", window=2, id=keep, **{"with": going}, side="right")
    expected = make_group(2, "Planning", a, folded=True)
    shy = sv.sp("private", window=2)["activeID"]
    action("go", 2, id=shy, url=url("private"))
    sv.sp("select", window=2, id=keep)

    windows(action="new")
    named_only = open_tab(3, "named-only")
    sv.sp("name", window=3, id=named_only, name="Notes")
    windows(action="new")
    open_tab(4, "loose-only")
    windows(action="new")  # Shared pins alone don't reopen another window.

    records = restart(fresh)
    t.ok("quit wrote five regular windows and no private URL", len(records) == 5 and
         url("private") not in json.dumps(records), len(records))
    live = windows()
    t.ok("restored exactly the qualifying windows", len(live) == (3 if fresh else 5),
         [w["tabs"] for w in live])
    if len(live) < 3:
        return
    t.ok("shared pin restored in every window", all(url("shared-pin") in w["tabs"] for w in live))
    t.ok("the group and its two tabs survived in order", expected[0]["tabs"] == [url("group-first"), url("group-second")]
         and groups(2) == expected, groups(2))
    row = state(2)
    layout = row["splits"]
    t.ok("the group's split keeps its fraction; the partial split disappears only on fresh start",
         len(layout) == (1 if fresh else 2) and abs(layout[0]["fraction"] - 0.3) < 0.01, layout)
    t.ok("the named tab survives either way; the loose tab only in Continue mode",
         url("named") in live[1]["tabs"] and (url("loose") in live[1]["tabs"]) == (not fresh), live[1]["tabs"])
    t.ok("named-only window survives", url("named-only") in live[2]["tabs"], live[2]["tabs"])
    t.ok("the private tab does not come back", not any(url("private") in w["tabs"] for w in live))
    t.ok("only the fresh run starts on a New Tab page", on_blank(2) == fresh)


def parked(t):
    sv.setup(spaces=True)
    sv.launch()
    action("space", action="new", name="Work")
    action("space", action="go", index=1)
    windows(action="new")
    action("space", 2, action="go", index=2)
    a = open_tab(2, "parked-a")
    b = open_tab(2, "parked-b")
    expected = make_group(2, "Parked", a, b, folded=True)
    action("space", 2, action="go", index=1)
    open_tab(2, "current-loose")
    restart(True)
    live = windows()
    t.ok("a group in an offscreen Space qualifies its window", len(live) == 2, live)
    if len(live) != 2:
        return
    t.ok("window opens in its last Space, on a New Tab page", live[1]["space"] == "Personal" and on_blank(2))
    t.ok("the current Space's loose tab is gone", url("current-loose") not in live[1]["tabs"])
    action("space", 2, action="go", index=2)
    t.ok("switching Space shows both group members and original group metadata", groups(2) == expected, groups(2))
    t.ok("the parked Space opens on a New Tab page too", on_blank(2))
    action("space", 2, action="go", index=1)
    restart(True)
    action("space", 2, action="go", index=2)
    t.ok("the parked group is still intact after a second fresh start", len(windows()) == 2 and groups(2) == expected)


def mirrored(t, one_live_page):
    sv.setup(**{"tabs.mirror": True, "tabs.livePages": one_live_page})
    sv.launch()
    windows(action="new")
    a = open_tab(1, "shared-a")
    b = open_tab(1, "shared-b")
    open_tab(1, "shared-loose")
    folded = make_group(1, "Shared", a, b, folded=True)
    expanded = groups(2)
    t.ok("before quit, both windows share the group but keep their own fold",
         len(folded) == len(expanded) == 1 and folded[0] == {**expanded[0], "collapsed": True}
         and expanded[0]["collapsed"] is False, (folded, expanded))
    restart(True)
    live = windows()
    t.ok("both mirrored windows with the group return", len(live) == 2, live)
    if len(live) != 2:
        return
    t.ok("the group and its window-local fold states survive", groups(1) == folded and groups(2) == expanded)
    want = [url("shared-a"), url("shared-b")]
    t.ok("each window has one copy of each grouped tab and no loose tab",
         all([u for u in w["tabs"] if u] == want for w in live), [w["tabs"] for w in live])
    t.ok("both windows have a new blank tab in front", on_blank(1) and on_blank(2))


def small_window_launch(t):
    sv.setup(**{"links.little": True})
    sv.launch()
    windows(action="new")
    member = open_tab(2, "side-group")
    open_tab(2, "last-time-only")
    expected = make_group(2, "Still here", member)
    restart(True, link=url("launch-link"))
    t.ok("external link opens in its own small window",
         url("launch-link") in action("little", what="look")["littles"])
    sv.quit()
    sv.launch()
    live = windows()
    t.ok("a quit from the small-window launch still leaves the group for the next start",
         len(live) == 2 and groups(2) == expected and url("last-time-only") not in live[1]["tabs"], live)


def profiles(t, merged, head_has_group=True):
    sv.setup(spaces=True, **{"profiles.oneWindow": merged})
    sv.launch()
    personal = open_tab(1, "personal")
    personal_group = make_group(1, "Projects", personal, folded=True)
    profile = action("profile", action="new", name="Office")
    if merged:
        action("space", action="go", index=2)
    else:
        action("profile", action="window", name="Office")
    work = open_tab(2, "office")
    open_tab(2, "office-loose")
    office_group = make_group(2, "Projects", work) if head_has_group else []
    if head_has_group:
        t.ok("same group name is separate in each profile before quit",
             personal_group[0]["id"] != office_group[0]["id"])
    restart(True)
    live = windows()
    t.ok("both profiles' windows with retained tabs come back", [w["profile"] for w in live] == ["Personal", "Office"], live)
    if len(live) != 2:
        return
    t.ok("groups with the same name keep their separate memberships and IDs",
         groups(1) == personal_group and groups(2) == office_group, [groups(1), groups(2)])
    office = live[1]
    t.ok("Office's tabs stay in Office's WebKit store", (url("office") in office["tabs"]) == head_has_group
         and url("office-loose") not in office["tabs"]
         and all(store.lower() == profile["id"].lower() for store in office["stores"])
         and url("office") not in live[0]["tabs"])
    t.ok("merged windows keep their active profile; separate windows stay separate",
         (live[0]["merge"] and live[0]["merge"] == office["merge"] and live[0]["tucked"] and not office["tucked"])
         if merged else all(not w["merge"] and not w["tucked"] for w in live), live)


def stale_profile_record(t):
    sv.setup(spaces=True)
    sv.launch()
    office = action("profile", action="new", name="Office")
    action("profile", action="window", name="Office")
    tab = open_tab(2, "office")
    expected = make_group(2, "Current", tab, folded=True)
    sv.quit()
    path = Path(sv.SUPPORT, "windows.json")
    records = json.loads(path.read_text())
    records[1]["rows"][office["home"]]["groups"][0]["name"] = "Older copy"
    # A window frame was recorded before the last session write, and Search
    # went away before another windows.json save. Keep the profile file newer.
    path.write_text(json.dumps(records))
    t.ok("the per-Space file has newer group data than the frame snapshot",
         sv.session(office["home"])["groups"][0]["name"] == "Current")
    set_pref("start.fresh", True)
    sv.launch()
    if len(windows()) == 1:
        action("profile", action="window", name="Office")
    t.ok("the older frame snapshot does not replace the newer profile session",
         groups(2) == expected, groups(2))
    t.ok("the newer group remains in the authoritative file",
         sv.session(office["home"])["groups"][0]["name"] == "Current")


def stale_mirrored_record(t, mirrors_on_restart):
    sv.setup(**{"tabs.mirror": True})
    sv.launch()
    windows(action="new")
    tab = open_tab(1, "ungrouped-last")
    make_group(1, "Old group", tab)
    sv.quit()
    path = Path(sv.SUPPORT, "session.json")
    current = json.loads(path.read_text())
    saved = json.loads(Path(sv.SUPPORT, "windows.json").read_text())
    twin = current["tabs"][0]["twinID"]
    other = saved[1]["rows"][sv.FIRST_SPACE]["tabs"][0]
    t.ok("both files held a grouped copy of the same twin",
         other["twinID"] == twin and bool(other["groupID"]))
    current["tabs"][0].pop("groupID")
    current["groups"] = []
    path.write_text(json.dumps(current))
    set_pref("start.fresh", True)
    set_pref("tabs.mirror", mirrors_on_restart)
    sv.launch()
    live = windows()
    t.ok("the old snapshot cannot bring the loose tab back into the primary window",
         url("ungrouped-last") not in live[0]["tabs"] and not groups(1), live)
    if mirrors_on_restart:
        t.ok("the old mirrored copy cannot qualify a window", len(live) == 1, live)
    else:
        t.ok("with mirroring off, the group's independent copy still qualifies its window",
             len(live) == 2 and groups(2)[0]["tabs"] == [url("ungrouped-last")], live)


def profile_file_owner(t):
    sv.setup(spaces=True)
    sv.launch()
    office = action("profile", action="new", name="Office")
    action("profile", action="window", name="Office")
    pin = open_tab(2, "office-pin")
    action("pin", 2, id=pin)
    windows(action="front", n=2)
    windows(action="new")
    action("mute", 2, id=pin)
    member = open_tab(3, "office-project")
    expected = make_group(3, "Project", member)
    restart(True)
    live = windows()
    t.ok("secondary Office window cannot take the file from the original owner",
         [(w["profile"], w["files"]) for w in live] == [("Personal", True), ("Office", True), ("Office", False)], live)
    t.ok("Office's owner keeps its window-local mute state",
         any(entry["url"] == url("office-pin") and entry["muted"] for entry in sv.session(office["home"])["tabs"]))
    t.ok("the other Office window still keeps its own group and members", len(live) == 3 and groups(3) == expected)


def missing_profile_file(t):
    sv.setup(spaces=True)
    sv.launch()
    profile = action("profile", action="new", name="Office")
    action("profile", action="window", name="Office")
    member = open_tab(2, "saved-in-frame")
    open_tab(2, "loose-in-frame")
    expected = make_group(2, "Recoverable", member)
    sv.quit()
    Path(sv.SUPPORT, f"session-{profile['home']}.json").unlink()
    set_pref("start.fresh", True)
    sv.launch()
    live = windows()
    t.ok("missing profile file can still be restored from its window record",
         len(live) == 2 and groups(2) == expected and url("loose-in-frame") not in live[1]["tabs"], live)


def merged_owner_chain(t):
    sv.setup(spaces=True, **{"profiles.oneWindow": True})
    sv.launch()
    windows(action="new")
    member = open_tab(2, "independent-personal-group")
    expected = make_group(2, "Independent", member)
    action("profile", action="new", name="Office")
    action("space", action="go", index=2)
    open_tab(3, "office-loose")
    before = windows()
    t.ok("the file owner is tucked behind Office, outside the window with the group",
         len(before) == 3 and before[0]["files"] and before[0]["tucked"]
         and before[0]["merge"] == before[2]["merge"] and before[2]["profile"] == "Office"
         and not before[1]["merge"], before)
    restart(True)
    live = windows()
    t.ok("the retained group keeps its file owner and that owner's visible merged profile",
         len(live) == 3 and live[0]["tucked"] and live[0]["files"]
         and live[0]["merge"] == live[2]["merge"] and live[2]["profile"] == "Office"
         and not live[2]["tucked"] and on_blank(3), live)
    t.ok("the independent Personal window keeps its own group", len(live) >= 2 and groups(2) == expected)


if __name__ == "__main__":
    cases = {
        "fresh-sidebar": lambda t: independent(t, True, True),
        "fresh-strip": lambda t: independent(t, True, False),
        "continue-sidebar": lambda t: independent(t, False, True),
        "continue-strip": lambda t: independent(t, False, False),
        "parked": parked,
        "mirrored": lambda t: mirrored(t, False),
        "mirrored-live-pages": lambda t: mirrored(t, True),
        "small-window-launch": small_window_launch,
        "profiles": lambda t: profiles(t, False),
        "merged-profiles": lambda t: profiles(t, True),
        "merged-loose-head": lambda t: profiles(t, True, False),
        "stale-profile": stale_profile_record,
        "stale-mirror": lambda t: stale_mirrored_record(t, True),
        "stale-mirror-off": lambda t: stale_mirrored_record(t, False),
        "profile-file-owner": profile_file_owner,
        "missing-profile-file": missing_profile_file,
        "merged-owner-chain": merged_owner_chain,
    }
    test = sv.T()
    for name in sys.argv[1:] or cases:
        print(f"— {name}", flush=True)
        sv.use(f"fm-{name}")
        try:
            cases[name](test)
        finally:
            sv.finish()
    test.done()
    sys.exit(1 if test.failed else 0)
