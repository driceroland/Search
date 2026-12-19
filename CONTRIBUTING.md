# Contributing

This is a small, mostly-solo project, reviewed the same way it's written. Contributions are welcome, but a few things make one land faster.

## Before writing code

For anything beyond a small fix, open an issue first describing what you want to change and why. It saves a rewritten pull request later if the direction doesn't fit.

## New features: off until someone turns them on

Search stays small by default. Anything new that changes how the browser
looks or behaves — spaces, groups, a visible address bar, a new panel — is:

- **minimal**: the smallest version that does the job, in the app's own quiet style;
- **optional, and off by default**: someone who never asks for it never sees it;
- **findable**: a switch in Settings, and a mention in the welcome screens if it's a big one, so people know it's there to turn on.

Fixes and things every browser is expected to do (Tab moving between a form's fields, ⌘1–⌘9) don't need a switch. Before building a bigger feature, look at how other browsers do it and read what people asked for on its issue; [ROADMAP.md](ROADMAP.md) lists where each request came from.

## Where things are tracked

- [ROADMAP.md](ROADMAP.md), live at [searchbrowser.app/roadmap](https://searchbrowser.app/roadmap): every idea and report, from issues, pull requests, emails and X, with where it stands — being built, in the next version, next, or not planned. Maintainers keep it with `./ideas`.
- [CHANGELOG.md](CHANGELOG.md): what has changed since the last version. A pull request that fixes or adds something also adds its line under **Unreleased** (and takes its item off the roadmap), so the next update's notes write themselves.

## What tends to get merged

- **Small, focused changes.** One thing per pull request, easy to read start to finish.
- **No new dependencies.** The whole point of this app is staying small; a browser this size doesn't need a package for something Foundation or WebKit already does.
- **Matches the existing style.** Comments here explain *why*, not *what the next line does* — read a couple of existing files before adding a new one. No force-unwraps on anything that can plausibly fail (a network response, a file read, a keychain lookup).
- **Builds clean.** `swift build` with zero warnings you introduced.

## Swift code quality

From the repository root, install the same SwiftLint and SwiftFormat releases
as CI into `.build/swift-tools` (no extra Swift package dependencies):

```sh
scripts/install-swift-tools
export PATH="$PWD/.build/swift-tools:$PATH"
```

```sh
swiftlint lint --quiet          # check safety, correctness and maintainability
swiftformat --lint .            # check formatting without modifying files
swiftformat Sources/Search/Fold.swift  # format a file you are editing
```

Both checks run on pull requests and on `main`. Formatting uses four spaces,
same-line opening braces, a 120-column wrapping target, and an explicit list
of layout rules. SwiftLint checks unsafe optional access, delegate ownership,
notification observers, collection operations and function complexity, among
other rules. CI treats lint warnings as errors. See the [Swift API Design
Guidelines](https://www.swift.org/documentation/api-design-guidelines/) and
[Airbnb Swift Style Guide](https://swift.airbnb.tech/) for the underlying
principles.

The initial SwiftLint baseline and SwiftFormat snapshot allow the existing
code to be improved incrementally. SwiftLint flags new violations, and
SwiftFormat checks new or edited files in full. Keep incidental formatting
changes reviewable and remove resolved baseline entries when cleaning up a
file. Changes to the formatter rules or tool versions should include an
explicit review of the snapshot. Avoid adding new suppressions simply to
make CI pass.

## What doesn't

- Rewrites of things that already work, for style reasons alone.
- Anything that phones home, adds analytics, or changes what leaves the app over the network — see the [privacy page](https://searchbrowser.app/privacy) for what that boundary currently is.
- Vendoring Chromium or any other engine. This is a WebKit browser on purpose.
- A real key or token anywhere: in code, a test, an issue, a pull request or a pasted log. Tests use keys that are obviously made up. `gitleaks git --pre-commit --staged` with the repo's `.gitleaks.toml` catches most of them before a commit; it is worth running as a pre-commit hook.

## Review

Pull requests are reviewed by Drice, usually with Claude Code doing a first pass on the diff before a human look. That means a review can be fast even when nobody's watching the repo in real time, but it isn't a guarantee of a same-day answer — this isn't anyone's full-time job. Pinging a stale PR after a couple of weeks is completely fine.

## Reporting a bug

Open an issue with: what you did, what you expected, what happened instead, and your macOS version. A crash log, if there is one, lives at `~/Library/Application Support/Search/crash.log` — it only ever stays on your Mac unless you paste it into the issue yourself.

### A tab sometimes stays blank for several seconds

If you can still switch tabs while a new or waking tab waits, try the same page in Safari on the same network. One possible cause is **Auto proxy discovery**. When macOS looks for a proxy and the lookup times out, WebKit can spend seconds waiting before it asks for the page. An immediate retry can be fast because macOS remembers the failed lookup for a while.

Check [System Settings › Network › your connection › Details › Proxies](https://support.apple.com/guide/mac-help/change-proxy-settings-on-mac-mchlp2591/mac). Changes here affect every app using that network service. On a work or school network, check with the administrator first.

If Auto proxy discovery is on and you know the network doesn't need it, turn it off briefly and try several fresh tabs over a few minutes. Restore the original setting afterwards.

If you report a delay, include roughly how long the page stayed blank, whether it happened in a new or waking tab and what happened in Safari. Leave out private addresses and raw network logs.
