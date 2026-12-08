#!/usr/bin/env python3
"""Check the diagrams in a packaged Search.app after `./build.sh debug`.

Run `python3 -B Tests/local_mermaid.py`. Uses the hidden Markdown UI harness;
screenshots and Bench timings go under .build/MarkdownLab/mermaid/.
"""
import json
import os
from pathlib import Path
from time import perf_counter

import local_markdown as md


def edit_samples():
    md.edit_mode(True)
    state = md.mounted("state", lambda r: r.get("focusedEditor"))
    assert state.get("focusedEditor") or md.probe("focus")["focused"]
    samples = []
    for i in range(5):
        marker = f"Edit number {i}"
        start = perf_counter()
        md.probe("append", text="\n\n" + marker)
        inserted = perf_counter()
        page = md.mounted("page", lambda r: marker in r.get("text", ""), interval=0.01)
        assert marker in page["text"]
        samples.append({"insertMs": round(1000 * (inserted - start), 2),
                        "liveDOMMs": round(1000 * (perf_counter() - start), 2)})
    md.probe("save")
    assert not md.probe("state")["dirty"]
    return samples


def run(out):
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
    result = {"binarySHA256": md.binary_sha256(), "plain": edit_samples()}
    note = fixtures / "release.md"
    flow = "flowchart LR\nA[Review] -->|Approved| B{Publish?}"
    malformed = "flowchart TD\nend"
    sequence = "sequenceDiagram\nAlice->>Bob: Draft\nBob-->>Alice: Ready"
    link = 'flowchart LR\nA --> B\nclick A "https://example.invalid"'
    fences = "\n\n".join("```mermaid\n" + block + "\n```" for block in (flow, malformed, sequence, link))
    note.write_text("# Release checklist\n\n" + fences + "\n\nAfter diagrams.")
    start = perf_counter()
    md.opened(note)
    assert md.mounted("page", lambda r: r.get("heading") == "Release checklist", 0.01)["heading"] == "Release checklist"
    result["openToTextMs"] = round(1000 * (perf_counter() - start), 2)
    page = md.mounted("page", lambda r: "Couldn’t render" in r.get("text", ""), 0.01)
    result["openToDiagramsMs"] = round(1000 * (perf_counter() - start), 2)
    assert malformed in page["text"] and link in page["text"] and "After diagrams." in page["text"]
    assert flow not in page["text"] and sequence not in page["text"], page
    result["page"] = page
    for look in ("light", "dark"):
        md.bench("ui", look=look, sidebar=False)
        assert md.mounted("page", lambda r: r.get("dark") == (look == "dark"))["dark"] == (look == "dark")
        result[look] = md.bench("picture", path=str(out / f"{look}.png"))
    result["withDiagrams"] = edit_samples()
    assert all(check["pass"] for check in md.checks)
    (out / "results.json").write_text(json.dumps(result, indent=2))


if __name__ == "__main__":
    md.sv.use(f"markdown-ui-mermaid-{os.getpid()}")
    out = md.sv.ROOT / ".build" / "MarkdownLab" / "mermaid" / str(os.getpid())
    out.mkdir(parents=True)
    try:
        run(out)
    except BaseException:
        md.checks.append({"pass": False})
        raise
    finally:
        md.cleanup()
    print(f"Packaged Mermaid preview passed: {out}")
