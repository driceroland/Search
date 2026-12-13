#!/usr/bin/env python3
"""Exercise the packaged app through its hidden split_view/Bench harness.

Run `python3 -B Tests/local_markdown.py` after `SEARCH_DEV=1 ./build.sh debug`.
Add `--measure` for a separate run measuring footprint and Bench round trips.
The picker supplies Cancel before presenting. No desktop screenshot, keys,
clicks, pasteboard or Finder interaction. Evidence: .build/MarkdownLab/ui/.
"""

import hashlib
import json
import os
import subprocess
import sys
import time
import traceback
from pathlib import Path
from urllib.parse import unquote, urlsplit

sys.dont_write_bytecode = True
import split_view as sv

TITLE = "Estuary survey"
SOURCE = """# Estuary survey

At low tide, the **eastern channel** splits along the gravel shelf.
The morning crew logged three stations before the water turned.

## Station readings

| Station | Depth | Bottom |
| --- | ---: | --- |
| Alder | 2.4 m | Gravel |
| Willow | 1.8 m | Sand |
| Heron | 3.1 m | Silt |

## Field notes

- Repeat the transect at dusk.
- Record water temperature and salinity.

> A café on the quay marks the end of the transect.

```swift
let readings = [2.4, 1.8, 3.1]
```
"""
ADDITION = "\nEvening sample: 13 °C — clear water.  \n"
OUT = sv.ROOT / ".build" / "MarkdownLab" / "ui"
checks = []
shots = {}


def check(name, condition, **details):
    checks.append({"name": name, "pass": bool(condition), **details})
    print(f"  {'ok' if condition else 'FAIL'}  {name}", flush=True)
    if not condition:
        print(f"      {details}")


def binary_sha256():
    digest = hashlib.sha256()
    with (Path(sv.APP) / "Contents/MacOS/Search").open("rb") as binary:
        for chunk in iter(lambda: binary.read(1048576), b""):
            digest.update(chunk)
    return digest.hexdigest()


def bench(verb, **args):
    reply = sv.cmd({"do": verb, **args})
    if reply.get("onScreen"):
        raise RuntimeError(f"hidden probe's screen guard: {reply['onScreen']}")
    return reply


def probe(action, **args):
    return bench("local-markdown", action=action, **args)


def opened(path):
    return bench("split", action="open", url=path.as_uri())["resultID"]


def at_file(state, path):
    address = urlsplit(state["address"])
    return address.scheme == "file" and Path(unquote(address.path)) == path


def mounted(action, predicate, interval=0.1):
    """A new tab can exist before SwiftUI installs its editor or WebKit loads."""
    deadline = time.monotonic() + 8
    while True:
        try:
            result = probe(action)
        except RuntimeError as error:
            if "no mounted web view" not in str(error):
                raise
            result = {}
        if predicate(result) or time.monotonic() >= deadline:
            return result
        time.sleep(interval)


def appearance(look, width):
    bench("ui", look=look, sidebar=False)
    size = bench("resize", width=width, height=760, steps=1)["size"]
    state = mounted("state", lambda r: r["appearance"] == look)
    check(f"{width} pt window, {look} appearance", size[0] == width and state["appearance"] == look, size=size)


def screenshot(name):
    path = run_dir / (name + ".png")
    reply = bench("picture", path=str(path))
    check(f"{name}: PNG written", path.is_file() and path.read_bytes()[:8] == b"\x89PNG\r\n\x1a\n", pixels=reply["pixels"])
    shots[name] = reply


def edit_mode(on):
    reply = probe("editing", on=on)
    check(f"{'Edit' if on else 'Preview'} mode control pressed", reply["pressed"], control=reply["control"])


def inspect_screenshots():
    """Recognize fixture text in the saved pixels, independently of the DOM.
    A chrome-only PNG (or a perfectly sized empty WebKit layer) must fail.
    """
    if not shots:
        return
    swift = """
import AppKit
import Vision
var readings: [String: [String]] = [:]
for path in CommandLine.arguments.dropFirst() {
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    let url = URL(fileURLWithPath: path)
    try VNImageRequestHandler(url: url).perform([request])
    readings[url.deletingPathExtension().lastPathComponent] = request.results?.compactMap {
        $0.topCandidates(1).first?.string
    } ?? []
}
print(String(decoding: try JSONEncoder().encode(readings), as: UTF8.self))
"""
    result = subprocess.run(["xcrun", "swift", "-", *(r["saved"] for r in shots.values())],
                            input=swift, capture_output=True, text=True, check=True, timeout=120)
    for name, lines in json.loads(result.stdout).items():
        shots[name]["ocr"] = lines
        text = " ".join(lines).casefold()
        check(f"{name}: fixture body visible in pixels",
              TITLE.lower() in text and "station readings" in text and "alder" in text,
              recognized=lines)


def run(enabled):
    prefs = {"links.little.tabs": enabled}
    if not enabled:
        prefs["markdown.local"] = False
    sv.setup(**prefs)
    fixtures = Path(sv.SUPPORT, "markdown-fixtures")
    fixtures.mkdir(parents=True)
    md = fixtures / "survey.md"
    txt = fixtures / "survey.txt"
    original = SOURCE.encode()
    changed = (SOURCE + ADDITION).encode()
    md.write_bytes(original)
    txt.write_bytes(original)
    sv.launch()
    state = probe("state")
    if state["world"] != sv.W or Path(state["home"]) != Path(sv.SUPPORT):
        raise RuntimeError("probe store does not match the harness")
    check(f"markdown.local = {enabled}", state["enabled"] == enabled)
    tab = opened(md)
    state = mounted("state", lambda r: at_file(r, md) and r["document"] == enabled)
    check(f".md routing with switch {'on' if enabled else 'off'}",
          state["document"] == enabled and at_file(state, md), state=state)
    if not enabled:
        raw = mounted("page", lambda r: "# " + TITLE in r.get("text", ""))
        check("disabled .md shows raw markup", not raw.get("heading") and "# " + TITLE in raw.get("text", ""), page=raw)
        return

    check("opened exact file in clean preview", state.get("url") == str(md) and state.get("dirty") is False
          and state.get("editing") is False and state.get("text") == SOURCE)
    check("preview starts at reading width", not state["fullWidth"])
    check("clean Markdown Preview offers File > Save As…", probe("file-menu")["available"])
    for look, width, full in [("dark", 1180, True), ("light", 1180, False),
                              ("dark", 700, True), ("light", 700, False)]:
        appearance(look, width)
        check(f"{width}: Full Width checkbox pressed", probe("width")["pressed"])
        page = mounted("page", lambda r: r.get("heading") == TITLE and r.get("dark") == (look == "dark")
                       and r.get("fullWidth") == full)
        check(f"{look} {width}: rendered Markdown", page.get("heading") == TITLE and page.get("table") == 4
              and page.get("dark") == (look == "dark") and page.get("fullWidth") == full, page=page)
        gutter = min(32, max(16, page["viewport"] * .03))
        available = page["viewport"] - 2 * gutter
        expected = available if full else min(708, available)
        check(f"{look} {width}: centered column with the expected width and no horizontal page overflow",
              abs(page["width"] - expected) < 1 and abs(page["left"] - page["right"]) < 1
              and page["scrollWidth"] == page["viewport"], page=page)
        screenshot(f"preview-{look}-{width}")

    appearance("light", 960)
    page = mounted("page", lambda r: r.get("viewport") == 960)
    check("the reading column stays 708 px across wider windows",
          abs(page["width"] - 708) < 1 and abs(page["left"] - page["right"]) < 1, page=page)
    appearance("light", 700)

    edit_mode(True)
    state = mounted("state", lambda r: r.get("editor") == SOURCE and r.get("focusedEditor"))
    check("Edit focuses the mounted source NSTextView", state.get("editor") == SOURCE and state.get("focusedEditor"),
          responder=state.get("responder"), fieldShowing=state.get("fieldShowing"))
    if not state.get("focusedEditor"):
        probe("focus")
    probe("append", text=ADDITION)
    state = probe("state")
    check("native edit changes buffer only", state.get("editor") == SOURCE + ADDITION and state["dirty"]
          and md.read_bytes() == original)
    check("narrow Edit mounts only the source", state.get("sourceFrame") and "previewFrame" not in state)
    screenshot("source-light-700")
    appearance("dark", 1180)
    page = mounted("page", lambda r: "Evening sample" in r.get("text", ""))
    check("wide Edit mounts the live draft preview", "Evening sample" in page.get("text", ""))
    before = probe("state")
    for more in [False, True]:
        divider = probe("divider", moreSource=more)
        target = divider["position"]
        after = mounted("state", lambda r: abs(r.get("sourceFrame", [0, 0])[1] - target) <= 2)
        check(f"native divider gives source {target} pt", divider["moved"]
              and abs(after["sourceFrame"][1] - target) <= 2
              and abs(after["previewFrame"][0] - target) <= 2
              and abs(after["previewFrame"][1] - before["previewFrame"][1]) > 50,
              sourceBefore=before["sourceFrame"], sourceAfter=after["sourceFrame"],
              previewBefore=before["previewFrame"], previewAfter=after["previewFrame"])
        before = after
    check("divider preserves draft and editor focus", after["focusedEditor"] and after["dirty"]
          and after["text"] == after["editor"] == SOURCE + ADDITION and md.read_bytes() == original)
    probe("undo")
    state = mounted("state", lambda r: r.get("editor") == SOURCE and r["text"] == SOURCE)
    check("undo returns source to opened text", state.get("editor") == SOURCE and state["text"] == SOURCE,
          actualModel=state.get("text"), actualEditor=state.get("editor"), dirty=state.get("dirty"))
    probe("redo")
    state = probe("state")
    check("redo restores the edit", state.get("editor") == SOURCE + ADDITION and state["dirty"])
    mounted("page", lambda r: "Evening sample" in r.get("text", ""))
    screenshot("source-dark-1180")

    original_id = state["tabID"]
    other = opened(txt)
    raw = mounted("page", lambda r: "# " + TITLE in r.get("text", ""))
    state = probe("state")
    check(".txt stays raw with Markdown enabled", at_file(state, txt) and not state["document"]
          and not raw.get("heading") and "# " + TITLE in raw.get("text", ""), page=raw)
    check("ordinary text tab has no Markdown Save As… command", not probe("file-menu")["available"])
    prior_tabs = bench("windows")["windows"][0]["ids"]
    delivered = bench("windows", action="link", url=md.as_uri())["windows"]
    state = mounted("state", lambda r: r.get("editor") == SOURCE + ADDITION)
    check("external delivery reuses the original dirty tab and editor", other != tab and state.get("tabID") == original_id
          and state.get("editor") == state.get("text") == SOURCE + ADDITION and state["dirty"] and state["editing"]
          and len(delivered) == 1 and set(delivered[0]["ids"]) == set(prior_tabs),
          before=prior_tabs, after=[w["ids"] for w in delivered], active=state.get("tabID"))
    probe("setting", enabled=False)
    bench("windows", action="link", url=md.as_uri())
    state = mounted("state", lambda r: at_file(r, md) and not r["document"])
    plain = mounted("page", lambda r: "# " + TITLE in r.get("text", ""))
    check("external delivery after disabling opens raw text instead of reusing the draft",
          at_file(state, md) and not state["document"] and "# " + TITLE in plain.get("text", ""))
    bench("split", action="close", id=bench("split", action="state")["activeID"])
    probe("setting", enabled=True)
    bench("windows", action="link", url=md.as_uri())
    state = mounted("state", lambda r: r.get("editor") == SOURCE + ADDITION)
    check("re-enabling returns to the same dirty draft", state.get("tabID") == original_id
          and state.get("editor") == SOURCE + ADDITION and state["dirty"] and md.read_bytes() == original)
    edit_mode(False)
    page = mounted("page", lambda r: "Evening sample" in r.get("text", ""))
    check("Preview renders unsaved changes", "Evening sample" in page.get("text", "") and md.read_bytes() == original)
    edit_mode(True)
    state = mounted("state", lambda r: r.get("editor") == SOURCE + ADDITION and r.get("focusedEditor"))
    check("back to Edit keeps unsaved source", state.get("editor") == SOURCE + ADDITION)
    check("Edit in a wide window focuses the source editor", state.get("focusedEditor"),
          responder=state.get("responder"), fieldShowing=state.get("fieldShowing"))
    if not state.get("focusedEditor"):
        probe("focus")
        state = probe("state")
    for action, shortcut in [("cancel-close", "⌘W"), ("cancel-reload", "⌘R")]:
        reply = probe(action)
        after = probe("state")
        check(f"{shortcut} on dirty tab: Cancel keeps the same draft and focus",
              reply["handled"] and reply["dialogs"] == [f"Save changes to “{md.name}”?"]
              and after.get("tabID") == state["tabID"] and after.get("editor") == SOURCE + ADDITION
              and after["dirty"] and after["focusedEditor"] == state["focusedEditor"] and md.read_bytes() == original,
              routing=reply, sameTab=after.get("tabID") == state["tabID"], sameEditorText=after.get("editor") == SOURCE + ADDITION,
              focusBefore=state["focusedEditor"], focusAfter=after.get("focusedEditor"), dirty=after.get("dirty"))
    before = sorted(p.name for p in fixtures.iterdir())
    for action, name in [("cancel", "⇧⌘S"), ("menu-cancel", "File > Save As…")]:
        reply = probe(action)
        state = probe("state")
        if action == "menu-cancel":
            check("File > Save As… advertises ⇧⌘S", reply["key"] == "s" and reply["commandShift"], menu=reply)
        check(f"{name}: Cancel keeps draft, tab and files", reply["handled"] and reply["dialogs"] == ["Save Markdown As"]
              and state["tabID"] == original_id and state["dirty"] and state.get("editor") == SOURCE + ADDITION and state["url"] == str(md)
              and md.read_bytes() == original and sorted(p.name for p in fixtures.iterdir()) == before, picker=reply)
    reply = probe("save")
    actual = md.read_bytes()
    check("⌘S writes exact UTF-8 bytes and clears dirty", reply["handled"] and not reply["dialogs"]
          and not probe("state")["dirty"] and actual == changed,
          expectedSHA256=hashlib.sha256(changed).hexdigest(), actualSHA256=hashlib.sha256(actual).hexdigest())
    probe("append", text="Toolbar save.\n")
    edit_mode(False)
    reply = probe("toolbar-save")
    saved = changed + b"Toolbar save.\n"
    state = mounted("state", lambda r: not r["dirty"])
    check("Preview toolbar Save writes the dirty draft", reply["pressed"] and not state["dirty"] and md.read_bytes() == saved)
    # Leave a failed save in the probe: closing a dirty document could prompt.
    if probe("state")["dirty"]:
        return
    bench("split", action="close", id=tab)
    new_tab = opened(md)
    state = mounted("state", lambda r: r.get("text", "").encode() == saved)
    check("freshly reopened tab reads saved bytes", new_tab != tab and state.get("url") == str(md)
          and not state.get("dirty") and state.get("text", "").encode() == saved)
    check("the .txt fixture was never changed", txt.read_bytes() == original)


def measure():
    # Reuse the repo's proc_pid_rusage / process responsibility sampler.
    # Its module initializes its own defaults for standalone runs.
    packaged_app = sv.APP
    from mem_at_rest import group
    sv.use(f"markdown-ui-{os.getpid()}")
    sv.APP = packaged_app
    data = {"method": "Hidden debug Search; four snapshots after 1 s idle. phys_footprint bytes via "
            "mem_at_rest.group, limited to the probe PID and its responsible/descendant WebContent processes. "
            "GPU, networking and unrelated applications excluded. Times are wall-clock Bench round trips "
            "through to matching live DOM text, sampled every 25 ms; no GPU-present timing.",
            "binarySHA256": binary_sha256(), "memory": [], "openToDOMms": [], "edit": []}
    try:
        sv.setup(**{"markdown.local": True})
        fixtures = Path(sv.SUPPORT, "markdown-fixtures")
        fixtures.mkdir(parents=True)
        sv.launch()
        bench("ui", sidebar=False)
        bench("resize", width=1180, height=760, steps=1)
        pid, = set(sv.pids()) & sv.started
        for n in range(6):
            if n:
                title = f"Survey {n}"
                text = SOURCE.replace(TITLE, title) + "\n" + ("\n" + SOURCE.split("## Station readings", 1)[1]) * 12
                file = fixtures / f"survey-{n}.md"
                file.write_text(text)
                started = time.perf_counter()
                opened(file)
                page = mounted("page", lambda r: r.get("heading") == title, interval=0.025)
                if page.get("heading") != title:
                    raise RuntimeError("timed document did not render")
                data["openToDOMms"].append(round((time.perf_counter() - started) * 1000, 2))
                data["fixtureBytes"] = file.stat().st_size
            if n in (0, 1, 3, 5):
                time.sleep(1)
                procs, _ = group(int(pid))
                processes = [{"pid": p, "bytes": size, "name": name} for p, size, name in procs
                             if p == int(pid) or "WebContent" in name]
                data["memory"].append({"markdownTabs": n, "processes": processes, "total": sum(p["bytes"] for p in processes)})
        edit_mode(True)
        state = mounted("state", lambda r: r.get("focusedEditor"))
        data["automaticEditorFocus"] = state.get("focusedEditor")
        if not state.get("focusedEditor") and not probe("focus")["focused"]:
            raise RuntimeError("timing requires a focused editor")
        for sample in range(5):
            marker = f"Sample number {sample}"
            started = time.perf_counter()
            probe("append", text="\n" + marker)
            inserted = time.perf_counter()
            page = mounted("page", lambda r: marker in r.get("text", ""), interval=0.025)
            if marker not in page.get("text", ""):
                raise RuntimeError("live preview did not update")
            data["edit"].append({"insertRoundTripMs": round((inserted - started) * 1000, 2),
                                 "insertToLiveDOMms": round((time.perf_counter() - started) * 1000, 2)})
        probe("save")
        if probe("state")["dirty"]:
            raise RuntimeError("measurement fixture failed to save")
    except Exception:
        check("performance run completed", False, error=traceback.format_exc())
    finally:
        (run_dir / "measurements.json").write_text(json.dumps(data, indent=2))
        cleanup()
    print(json.dumps(data, indent=2))


def cleanup():
    # Do not ask a potentially dirty tab to quit and put up a real alert on
    # a failure. Only this run's own PID and socket qualify.
    if any(not c["pass"] for c in checks):
        for pid in set(sv.pids()) & sv.started:
            subprocess.run(["kill", "-KILL", pid], check=False)
        sv.wipe()
    else:
        sv.finish()


if __name__ == "__main__":
    run_dir = OUT / f"{time.strftime('%Y%m%d-%H%M%S')}-{os.getpid()}"
    run_dir.mkdir(parents=True)
    if sys.argv[1:] == ["--measure"]:
        measure()
        print(run_dir / "measurements.json")
        sys.exit(0 if all(c["pass"] for c in checks) else 1)
    sv.use(f"markdown-ui-{os.getpid()}")
    for enabled in [False, True]:
        try:
            run(enabled)
        except Exception:
            check(f"completed scenario (enabled={enabled})", False, error=traceback.format_exc())
        finally:
            cleanup()
    try:
        inspect_screenshots()
    except Exception:
        check("read screenshot content", False, error=traceback.format_exc())
    report = run_dir / "results.json"
    report.write_text(json.dumps({"binarySHA256": binary_sha256(), "checks": checks, "screenshots": shots},
                                 ensure_ascii=False, indent=2))
    print(f"{sum(c['pass'] for c in checks)}/{len(checks)} passed; {report}")
    sys.exit(0 if all(c["pass"] for c in checks) else 1)
