"""Regenerate the Windows parity tables from the Search v1.0.30 release."""
import argparse
import json
from pathlib import Path
import re
import subprocess
import sys
from collections import Counter, defaultdict

ROOT = Path(__file__).resolve().parents[1]
BASELINE = "da77e7424f61bd56fe908bc0b00d6252b0d87868"
BEGIN = "<!-- windows-parity:begin -->"
END = "<!-- windows-parity:end -->"
AUDIT = ROOT / "WINDOWS-PARITY.md"
MANIFEST = ROOT / "scripts/windows_parity.json"
README = ROOT / "README.Mac.md"

VERIFIED = "Verified"
PARTIAL = "Partial"
PENDING = "Open"
PLATFORM = "macOS only"
STATUSES = (VERIFIED, PARTIAL, PENDING, PLATFORM)
EXPRESSION_FILES = {"SpotifyPlayer": "Spotify", "SpotifyRowStyle": "Prefs"}
SETTINGS_SOURCE = "Sources/Search/SettingsIndex.swift"


def git(*args):
    return subprocess.check_output(["git", *args], cwd=ROOT, encoding="utf-8")


def settings():
    source = git("show", f"{BASELINE}:{SETTINGS_SOURCE}")
    groups_code, items_code = source.split("static let items: [SettingsItem] = ([", 1)
    groups = dict(re.findall(r'\.init\(id: "([^"]+)", page: \.(\w+),', groups_code))
    items_code = items_code.split("] as [SettingsItem]).filter(offered)", 1)[0]
    starts = list(re.finditer(r'\.init\(id: ("[^"]+"|[\w.]+), group: "([^"]+)",', items_code))
    output = {}
    for index, match in enumerate(starts):
        key, group = match.groups()
        if key.startswith('"'):
            key = json.loads(key)
        else:
            owner, member = key.split(".")
            filename = EXPRESSION_FILES.get(owner, owner)
            swift = git("show", f"{BASELINE}:Sources/Search/{filename}.swift")
            value = re.search(rf'\bstatic let {member} = "([^"]+)"', swift)
            if value is None:
                raise ValueError(f"Unable to resolve {key}")
            key = value[1]
        end = starts[index + 1].start() if index + 1 < len(starts) else len(items_code)
        title = re.search(r'title: ("(?:[^"\\]|\\.)*")', items_code[match.end():end])
        if title is None or key in output:
            raise ValueError(f"Missing title or duplicate setting {key}")
        output[key] = (groups[group], json.loads(title[1]))
    return output


def inventory():
    return [path for path in git("ls-tree", "-r", "--name-only", BASELINE).splitlines()
            if path.endswith(".swift")]


def all_entries(keys, evidence, label):
    missing = set(evidence).difference(keys)
    if missing:
        raise ValueError(f"Unknown {label} identifiers: {sorted(missing)}")
    output = {}
    for name in keys:
        status, note = evidence.get(name, [PENDING, ""])
        if status not in STATUSES or (status != PENDING and not note.strip()):
            raise ValueError(f"Invalid evidence for {name}")
        output[name] = (status, note)
    return output


def area(file):
    parts = file.split("/")
    return "/".join(parts[:2]) if len(parts) > 2 and parts[0] in {"Sources", "Tests"} else (
        parts[0] if file != "Package.swift" else "Package manifest"
    )


def stats(entries):
    counts = Counter(status for status, _ in entries)
    credited = counts[VERIFIED]
    applicable = credited + counts[PARTIAL] + counts[PENDING]
    percentage = f"{100 * credited / applicable:.1f}%" if applicable else "—"
    available = f"{100 * (credited + counts[PARTIAL]) / applicable:.1f}%" if applicable else "—"
    return (credited, counts[PARTIAL], counts[PENDING], counts[PLATFORM], available, percentage)


def table(headers, rows):
    def row(values):
        return "| " + " | ".join(str(value).replace("|", r"\|") for value in values) + " |"
    return "\n".join([row(headers), row(["---"] * len(headers)), *(row(values) for values in rows)])


SUMMARY = ("Scope", "Verified", "Partial", "Open", "macOS only", "Windows coverage", "Verified parity")
DETAIL = ("Status", "Parity", "Windows implementation or evidence")


def details(entry):
    status, note = entry
    credit = "100%" if status == VERIFIED else "—" if status == PLATFORM else "0%"
    return status, credit, note or "—"


def link(path):
    return f"[{path}]({path})"


def report():
    evidence = json.loads(MANIFEST.read_text(encoding="utf-8"))
    swift = all_entries(inventory(), evidence["swift"], "Swift file")
    settings_list = settings()
    prefs = all_entries(settings_list, evidence["settings"], "setting")
    if len(swift) != 1020 or len(prefs) != 291:
        raise ValueError(f"The release inventory changed unexpectedly: {len(swift)} Swift files, {len(prefs)} settings")
    users = all_entries(evidence["features"], evidence["features"], "feature")
    sections = defaultdict(list)
    for path, state in swift.items():
        sections[area(path)].append(state)
    settings_by_page = defaultdict(list)
    for key, state in prefs.items():
        settings_by_page[settings_list[key][0]].append(state)
    overall = table(SUMMARY, [
        ("Swift application, build, and plugin files", *stats(entry for name, entry in swift.items() if not name.startswith("Tests/"))),
        ("Swift regression and test support files", *stats(entry for name, entry in swift.items() if name.startswith("Tests/"))),
        ("All v1.0.30 Swift files", *stats(swift.values())),
        ("v1.0.30 Settings index", *stats(prefs.values())),
        ("User-facing features", *stats(users.values())),
    ])
    short = "\n\n".join([
        "## Windows parity",
        overall,
        "**Windows coverage** includes partial implementations. **Verified parity** counts complete Windows equivalents with test evidence. macOS-only entries remain listed and stay outside both percentages.",
        "[See every Swift file, setting, and tracked feature](WINDOWS-PARITY.md).",
    ])
    long = "\n\n".join([
        "# Windows parity for Search v1.0.30",
        f"Baseline `{BASELINE}`. The file list comes from the release tree, and the settings list comes from its Settings index. Windows work can satisfy several Swift files, so coverage measures behavior per upstream file.",
        "**Verified** requires a Windows equivalent and matching test evidence. **Partial** records a working subset. **Open** records work without a verified equivalent. **macOS only** records Apple-specific behavior covered by the platform exclusions. A partial item counts toward Windows coverage and earns no verified credit.",
        "Regenerate this report and the summary in [README.Mac.md](README.Mac.md#windows-parity) with `python scripts/windows_parity.py`. Record implementation and test evidence in [the parity manifest](scripts/windows_parity.json).",
        "## Totals", overall,
        "## Swift file coverage by target",
        table(SUMMARY, [(group, *stats(entries)) for group, entries in sorted(sections.items())]),
        "## User-facing features",
        table(("Feature", *DETAIL), [(name, *details(entry)) for name, entry in users.items()]),
        "## Settings by page",
        table(SUMMARY, [(page, *stats(entries)) for page, entries in sorted(settings_by_page.items())]),
        "## Settings inventory",
        table(("Setting", "Page", "ID", *DETAIL), [
            (title, page, f"`{key}`", *details(prefs[key]))
            for key, (page, title) in settings_list.items()
        ]),
        "## Swift file inventory",
        table(("Swift file", *DETAIL), [(link(file), *details(state)) for file, state in swift.items()]),
    ])
    readme = README.read_text(encoding="utf-8")
    if readme.count(BEGIN) != 1 or readme.count(END) != 1:
        raise ValueError("README.Mac.md must contain one pair of Windows parity markers")
    prefix, tail = readme.split(BEGIN, 1)
    _, suffix = tail.split(END, 1)
    return {README: f"{prefix}{BEGIN}\n{short}\n{END}{suffix}", AUDIT: long + "\n"}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="fail if the checked-in tables differ")
    args = parser.parse_args()
    outputs = report()
    if args.check:
        stale = [file.name for file, contents in outputs.items()
                 if not file.exists() or file.read_text(encoding="utf-8") != contents]
        if stale:
            print("Regenerate: " + ", ".join(stale), file=sys.stderr)
            return 1
    else:
        for file, contents in outputs.items():
            file.write_text(contents, encoding="utf-8", newline="\n")
    return 0


if __name__ == "__main__":
    sys.exit(main())
