#!/bin/bash
# savannah: Search with patches on top. This keeps the patches small, marked
# and easy to carry onto each new Search (see PATCHES.md).
#
#   ./savannah.sh footprint   what savannah changes in Search's own files,
#                             file by file, against the Search last merged
#                             (the working tree, committed or not)
#   ./savannah.sh untagged    every change in Search's files with no
#                             [savannah] mark on it or around it (a
#                             `[savannah] begin` … `end` block): each one is
#                             a patch nobody will recognise at the next merge
#   ./savannah.sh merge       fetch Search (the `upstream` remote), merge its
#                             main on a branch of its own, merge-search-<version>,
#                             and list what conflicts, with PATCHES.md's rule
#   ./savannah.sh test [flt]  build SearchTests (skipping DevTools) and run
#                             Savannah's unit tests (or <flt>) in parallel
#   ./savannah.sh test-all    run the full SearchTests suite in parallel
#
# Search's files are everything outside what savannah adds: the Savannah/
# and savannah/ folders, PATCHES.md, SAVANNAH.md, CHANGELOG-savannah.md,
# README-Search.md (Search's README, copied), AGENTS.md, CLAUDE.md, this
# script, and the icon.
set -euo pipefail
cd "$(dirname "$0")"

UPSTREAM_REMOTE="${SAVANNAH_UPSTREAM:-upstream}"
UPSTREAM_BRANCH="$UPSTREAM_REMOTE/main"

# Savannah's own files: never counted as changes to Search.
OURS=(
  ':!Sources/Search/Savannah' ':!Tests/SearchTests/Savannah' ':!Tests/savannah'
  ':!PATCHES.md' ':!SAVANNAH.md' ':!README-Search.md' ':!CHANGELOG-savannah.md' ':!AGENTS.md' ':!CLAUDE.md'
  ':!savannah.sh' ':!Icon/AppIcon.icon' ':!Icon/AppIcon.icns'
)

UPSTREAM_URL="https://github.com/driceroland/Search.git"

# The Search savannah's changes are counted against: the one being merged
# while a merge is under way (its conflicts still being settled, before
# its commit), else the last one merged.
base() {
  if git rev-parse --verify -q MERGE_HEAD >/dev/null; then
    git rev-parse MERGE_HEAD
    return
  fi
  git rev-parse --verify -q "$UPSTREAM_BRANCH" >/dev/null || {
    echo "no $UPSTREAM_BRANCH: git remote add $UPSTREAM_REMOTE $UPSTREAM_URL && git fetch $UPSTREAM_REMOTE" >&2
    exit 1
  }
  git merge-base HEAD "$UPSTREAM_BRANCH"
}

# A fresh clone has only savannah's remote: Search's must be added once.
has_upstream() {
  git remote get-url "$UPSTREAM_REMOTE" >/dev/null 2>&1 || {
    echo "no remote called $UPSTREAM_REMOTE. Add Search once, then merge again:" >&2
    echo "  git remote add $UPSTREAM_REMOTE $UPSTREAM_URL" >&2
    exit 1
  }
}

# Files new to Search's folders and not yet added to git: the working tree
# counts them too, as a diff from nothing.
untracked() {
  git ls-files --others --exclude-standard -z -- . "${OURS[@]}" \
    | while IFS= read -r -d '' path; do git diff --no-index "$@" /dev/null "$path" || true; done
}

# Search's files as the working tree has them against `base`: tracked
# changes and untracked files alike.
changes() {
  local from="$1"; shift
  git diff "$@" "$from" -- . "${OURS[@]}"
  untracked "$@"
}

footprint() {
  local from; from="$(base)"
  echo "savannah's changes to Search's files, against $(git log -1 --format='%h %s' "$from"):"
  changes "$from" --numstat \
    | awk '{ t += $1 + $2; n++; printf "%6s +%-5s -%-5s %s\n", $1 + $2, $1, $2, $3 }' \
    | sort -rn
  changes "$from" --numstat \
    | awk '{ t += $1 + $2; n++ } END { printf "%d lines in %d files\n", t, n }'
}

untagged() {
  local from; from="$(base)"
  # Each added line needs its own [savannah], or a `[savannah] begin` …
  # `[savannah] end` block of the file around it (blank lines go with their
  # hunk). What a hunk only deletes needs a mark in the hunk, or a block
  # around the place it was.
  changes "$from" -U0 | python3 -c '
import sys, re, subprocess
file = None; hunk = None; span = None; lines = []; bad = 0; blocks = {}; at = 0
def regions(path):
    if path not in blocks:
        try: text = open(path, encoding="utf-8", errors="replace").read()
        except OSError: text = ""
        found, start = [], None
        for n, l in enumerate(text.splitlines(), 1):
            if "[savannah] begin" in l: start = n
            elif "[savannah] end" in l and start is not None: found.append((start, n)); start = None
        blocks[path] = found
    return blocks[path]
def inside(n):
    return any(s <= n <= e for s, e in regions(file))
def done():
    global bad
    if hunk is None: return
    marked = any("[savannah]" in l for _, l in lines)
    added = [(n, l) for n, l in lines if l.startswith("+")]
    if added:
        loose = [(n, l) for n, l in added
                 if "[savannah]" not in l and not inside(n) and (l[1:].strip() or not marked)]
    else:
        loose = [] if marked or inside(span[0]) or inside(span[0] + 1) else lines
    if not loose: return
    bad += 1
    print(f"{file}:{loose[0][0] or hunk}")
    for _, l in loose[:6]: print("    " + l[:120])
    if len(loose) > 6: print(f"    … {len(loose) - 6} more")
for raw in sys.stdin:
    line = raw.rstrip("\n")
    if line.startswith("diff --git"):
        done(); hunk = None; lines = []
    elif hunk is None and line.startswith("+++ "):
        # A header only before the first hunk: inside one, "+++" is an added line.
        file = line[6:] if line.startswith("+++ b/") else line[4:]
    elif line.startswith("@@"):
        done(); lines = []
        m = re.match(r"@@ -\d+(?:,\d+)? \+(\d+)(?:,(\d+))?", line)
        start = int(m.group(1)); count = int(m.group(2) or 1)
        hunk = str(start); span = (start, start + max(count, 1) - 1); at = start
    elif hunk is not None and line.startswith("+"):
        lines.append((at, line)); at += 1
    elif hunk is not None and line.startswith("-"):
        lines.append((0, line))
done()
print(f"{bad} change(s) without a [savannah] mark" if bad else "every change to Search is marked [savannah]")
sys.exit(1 if bad else 0)
'
}

merge() {
  [ -z "$(git status --porcelain)" ] || { echo "commit or stash first: the working tree isn't clean" >&2; exit 1; }
  has_upstream
  git fetch "$UPSTREAM_REMOTE"
  local version; version="$(git show "$UPSTREAM_BRANCH:VERSION" | tr -d '[:space:]')"
  local branch="merge-search-$version"
  git switch -c "$branch"
  if git merge --no-ff --no-edit "$UPSTREAM_BRANCH" -m "Merge Search $version (upstream main) into savannah"; then
    echo "merged Search $version on $branch with no conflicts"
  else
    echo
    echo "conflicts, on $branch:"
    git diff --name-only --diff-filter=U | sed 's/^/  /'
    echo
    echo "PATCHES.md says which patch each one is and how to keep it. The rule:"
    echo "Search's code wins only where it does the same thing as ours, and better."
    echo "Then: swift build, swift test, ./savannah.sh untagged (it counts against"
    echo "the Search being merged until the merge is committed), and commit."
  fi
}

test_savannah() {
  local filter="${1:-}"
  if [ -z "$filter" ]; then
    filter="$(grep -hE '^(final class|struct) [A-Za-z0-9_]+Tests' Tests/SearchTests/Savannah/*.swift \
      | sed -E 's/^(final class|struct) ([A-Za-z0-9_]+).*/\2/' \
      | paste -sd '|' -)"
  fi
  swift build --target SearchTests
  swift test --skip-build --parallel --filter "$filter"
}

test_all() {
  if [ "$#" -gt 0 ]; then
    swift test --parallel --filter "$1"
  else
    swift test --parallel
  fi
}

case "${1:-}" in
  footprint) footprint ;;
  untagged) untagged ;;
  merge) merge ;;
  test) shift; test_savannah "${1:-}" ;;
  test-all) shift; test_all "$@" ;;
  *) sed -n '2,/^set -euo/p' "$0" | sed '$d' | sed 's/^# \{0,1\}//'; exit 1 ;;
esac
