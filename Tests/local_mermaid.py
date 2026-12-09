#!/usr/bin/env python3
"""Check the diagrams in a packaged Search.app after `./build.sh debug`.

Run `python3 -B Tests/local_mermaid.py`. Uses the hidden Markdown UI harness;
screenshots and Bench timings go under .build/MarkdownLab/mermaid/.
"""
import json
import os
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from threading import Thread
from time import perf_counter

import local_markdown as md


def loaded_figures(count, tail):
    def matches(state):
        dom = state.get("dom", {})
        return dom.get("images") == count and dom.get("tail", "").endswith(tail)
    result = md.mounted("sample", matches, interval=0.025)
    assert matches(result), result
    return result["dom"]


def edit_samples(file, pictures=0):
    original = file.read_bytes()
    md.edit_mode(True)
    state = md.mounted("state", lambda r: r.get("focusedEditor"))
    assert state.get("focusedEditor") or md.probe("focus")["focused"]
    samples = []
    additions = []
    for i in range(5):
        marker = f"Edit number {i}"
        additions.append("\n\n" + marker)
        start = perf_counter()
        md.probe("append", text=additions[-1])
        inserted = perf_counter()
        loaded_figures(pictures, marker)
        samples.append({"insertMs": round(1000 * (inserted - start), 2),
                        "liveDOMMs": round(1000 * (perf_counter() - start), 2)})
    assert file.read_bytes() == original
    assert md.probe("save")["handled"]
    assert not md.probe("state")["dirty"]
    assert file.read_bytes() == original + "".join(additions).encode()
    return samples


def fence(source):
    return "```mermaid\n" + source + "\n```"


def over_limit_and_live_repair(fixtures):
    note = fixtures / "many.md"
    lines = [fence(f"flowchart LR\nA[Station {i}] --> B[Review]") for i in range(7)]
    lines += ["```mermaid\nflowchart LR\nA[Latest] --> B"]
    original = "# Many fences\n\n" + "\n\n".join(lines)
    note.write_text(original)
    tab = md.opened(note)
    assert loaded_figures(8, "A[Latest] --> B")["figures"] == 8
    md.edit_mode(True)
    assert md.mounted("state", lambda r: r.get("focusedEditor"))["focusedEditor"]
    assert loaded_figures(8, "A[Latest] --> B")["figures"] == 8
    results = []
    for addition, pictures, tail, count in [
        ("\nB -->", 7, "B -->", 8),
        (" C[Repaired]", 8, "B --> C[Repaired]", 8),
        ("\n```\n\n" + fence("flowchart LR\nA[Over budget] --> B"), 8, "A[Over budget] --> B", 9),
    ]:
        md.probe("append", text=addition)
        dom = loaded_figures(pictures, tail)
        assert dom["figures"] == count and dom["disclosures"] == pictures, dom
        results.append(dom)
        original += addition
    assert "Over budget" not in note.read_text()
    assert md.probe("save")["handled"] and note.read_bytes() == original.encode()
    md.bench("split", action="close", id=tab)
    reopened = md.opened(note)
    assert loaded_figures(8, "A[Over budget] --> B")["figures"] == 9
    md.bench("split", action="close", id=reopened)
    return results


def run(out, origin):
    md.sv.setup(**{"markdown.local": True})
    fixtures = Path(md.sv.SUPPORT, "markdown-fixtures")
    fixtures.mkdir(parents=True)
    md.sv.launch()
    md.bench("ui", look="light", sidebar=False)
    md.bench("resize", width=1180, height=940, steps=1)
    plain = fixtures / "plain.md"
    plain.write_text("# Plain note\n\nNo fences.")
    md.opened(plain)
    assert md.mounted("page", lambda r: r.get("heading") == "Plain note")["heading"] == "Plain note"
    result = {"binarySHA256": md.binary_sha256(), "plain": edit_samples(plain)}
    note = fixtures / "release.md"
    flow = "flowchart LR\nA[Review] -->|Approved| B{Publish?}"
    malformed = "flowchart TD\nend"
    sequence = "sequenceDiagram\nAlice->>Bob: Draft\nBob-->>Alice: Ready"
    link = f'flowchart LR\nA --> B\nclick A "{origin}/diagram-link"'
    fences = "\n\n".join(map(fence, (flow, malformed, sequence, link)))
    note.write_text(f"# Release checklist\n\n{fences}\n\n![Offline image]({origin}/remote-image)\n\nAfter diagrams.")
    start = perf_counter()
    md.opened(note)
    assert md.mounted("page", lambda r: r.get("heading") == "Release checklist", 0.01)["heading"] == "Release checklist"
    result["openToTextMs"] = round(1000 * (perf_counter() - start), 2)
    dom = loaded_figures(2, "After diagrams.")
    assert dom["figures"] == 4 and dom["disclosures"] == 2 and dom["errors"] == 1, dom
    page = md.probe("page")
    result["openToDiagramsMs"] = round(1000 * (perf_counter() - start), 2)
    assert malformed in page["text"] and link in page["text"] and "After diagrams." in page["text"]
    assert flow not in page["text"] and sequence not in page["text"], page
    result["page"] = page
    for look in ("light", "dark"):
        md.bench("ui", look=look, sidebar=False)
        assert md.mounted("page", lambda r: r.get("dark") == (look == "dark"))["dark"] == (look == "dark")
        result[look] = md.bench("picture", path=str(out / f"{look}.png"))
    result["withDiagrams"] = edit_samples(note, pictures=2)
    result["mutations"] = over_limit_and_live_repair(fixtures)
    control = md.bench("split", action="open", url=origin + "/control")["resultID"]
    assert md.mounted("page", lambda r: "Loopback control" in r.get("text", ""))["text"].strip() == "Loopback control"
    md.bench("split", action="close", id=control)
    assert all(check["pass"] for check in md.checks)
    return result


if __name__ == "__main__":
    md.sv.use(f"markdown-ui-mermaid-{os.getpid()}")
    out = md.sv.ROOT / ".build" / "MarkdownLab" / "mermaid" / str(os.getpid())
    out.mkdir(parents=True)
    requests = []
    class Handler(BaseHTTPRequestHandler):
        def log_message(self, *_): pass

        def do_GET(self):
            requests.append(self.path)
            self.send_response(200)
            self.send_header("Content-Type", "text/html")
            self.end_headers()
            self.wfile.write(b"<h1>Loopback control</h1>")

    try:
        with ThreadingHTTPServer(("127.0.0.1", 0), Handler) as server:
            thread = Thread(target=server.serve_forever, daemon=True)
            thread.start()
            try:
                result = run(out, f"http://127.0.0.1:{server.server_port}")
            finally:
                server.shutdown()
                thread.join()
        assert "/control" in requests and "/diagram-link" not in requests and "/remote-image" not in requests, requests
        result["loopbackRequests"] = requests
        (out / "results.json").write_text(json.dumps(result, indent=2))
    except BaseException:
        md.checks.append({"pass": False})
        raise
    finally:
        md.cleanup()
    print(f"Packaged Mermaid preview passed: {out}")
