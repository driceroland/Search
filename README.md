# Search

A small, fast, quiet web browser for the Mac, by [Office Commun](https://officecommun.com).

![Search, with its tabs down the left and a page taking the rest of the window](.github/screenshot.png)

**[Download for macOS →](https://searchbrowser.app)** · macOS 14 or later · free · 10–11 MB download

Or with [Homebrew](https://brew.sh): `brew install --cask search-browser`

Installed it from `driceroland/tap/search` before? Nothing to change: both casks install the same signed app, and Search updates itself.

---

## What it is

Search is a browser with nothing in the way. A row of tabs — down the left, or across the top if you prefer — and the page. There is no toolbar, no start page, no sidebar of suggestions, no account to sign into, nothing that wants your attention. You type an address or a few words in one field and you are on the page.

It uses **WebKit**, the engine already inside every Mac (it is what Safari runs on). The app takes up about 19 MB on Apple silicon and 21 MB on Intel Macs. There is no second copy of Chromium to download, update and keep in memory.

It was built by a design studio that spends its whole day in a browser and was tired of the ones that had become products. This one is a tool.

## What it does

- **One field.** Type an address to open a page or a few words to search. Search completes addresses from your history. To see suggestions as you type, turn on **Suggestions from your search engine** in Settings.
- **Tabs that stay out of the way.** Pin the pages you keep open all day and they shrink to a letter or their icon. Tabs from your last session come back instantly and cost nothing until you click them. `⌘K` lists your open tabs by name.
- **Keep an important site running.** Enable Keep selected sites awake in Settings › Tabs, then choose Keep This Site Awake in the site card. It prevents sleeping and automatic closure, even under memory pressure, at the cost of more memory. Private choices last only in that tab; manual closing still works.
- **Up to four pages side by side.** Drag a tab onto a page or press `⌥⌘N` to split it. Choose Tabs › Add Page to Split View to add another pane. Drag a divider to resize the panes. The outline shows which page receives keyboard commands.
- **Reading mode.** `⇧⌘R` strips a page down to the article.
- **Hide anything, for good.** `⇧⌘H`, then click a cookie banner, a newsletter overlay, a rail of "related" nonsense — it goes, and it is still gone on that site next time, before the page has drawn a single frame.
- **An ad blocker that runs before the page.** Third-party trackers and ad networks are stopped at the network level, so there is nothing to render and nothing to slow down. On by default, off per site if something breaks.
- **Video that follows you.** `⇧⌘P` lifts the video out of the page into a small window that stays above everything, including other apps.
- **Passwords, in your keychain.** Search offers to save a sign-in once it has actually worked, and offers your saved accounts, and the Mac's passkeys for the site, under the field when you click it — the way Safari does, never filling anything on its own. Everything lives in the macOS keychain, encrypted by the system, readable only by Search. Bring yours in from Chrome, Arc, Dia, Brave or Edge in one click; nothing leaves the Mac. Keep them in Apple's Passwords app instead? Turn it on in Settings › Passwords and its accounts and verification codes come up under their box too.
- **Verification codes from Messages.** Focus the verification field in a regular HTTPS tab. If macOS offers a recent code, click it to fill the field or press Esc to dismiss the suggestion. A site can mask a code with dots, just like a password; an explicit `one-time-code` field still gets code suggestions. Off unless you turn it on in **Settings › Passwords › Fill in sign-ins › Offer codes from Messages**. For SMS, the text must arrive in Messages on your Mac. Search doesn’t read your conversations.
- **Light, dark, or the Mac's own.** The frame and the pages follow.
- **A wall behind the blank tab, if you like.** Settings › Themes paints it with a scenic mural, a pack of stickers, a colour, a gradient or a picture of your own, in light and dark, drawn once and kept so it costs nothing while you browse. Off until you choose one.
- **Bookmarks, history and downloads.** Each has a searchable panel. Choose Bookmarks › Show Bookmarks, press `⌘Y` for history or `⇧⌘J` for downloads.
- **Chrome extensions, without Chrome.** Paste a Chrome Web Store link in Settings › Extensions, or open the extension's page in Search and press Add. It runs on WebKit's own extension engine — the one Safari uses — and where Chrome has APIs WebKit doesn't (bookmarks, history, downloads, side panel, offscreen documents, fonts, notifications, speech, OAuth sign-in), Search fills them in itself. They live behind the puzzle button; pin the ones you use often. Building your own? Load its folder as an unpacked extension and press Reload after each change, as in Chrome's developer mode. macOS 15.4 or later.
- **Updates itself, quietly.** Search checks for updates at launch and about once an hour while open. When it downloads an update, it verifies that Office Commun signed it and installs it for the next launch. Nothing restarts on its own.

## What it doesn't do

On purpose:

- No extension you have to install to feel at home. Blocking ads, hiding clutter, reading mode, picture-in-picture and passwords are built in; extensions are there for everything else.
- No account and no cloud of ours. Your history and passwords are on your Mac and nowhere else. Sync with iCloud keeps your open tabs, pins, spaces, bookmarks and a few settings in your own iCloud, end to end encrypted: on for a new install once you leave the welcome, where its switch is, and off for a Search you had before until you turn it on.
- No telemetry, no analytics, no crash reports sent anywhere. The table below covers optional features such as search suggestions, iCloud sync and Handoff.

## Privacy, concretely

| What | Where it is | Who can read it |
|---|---|---|
| Passwords | The macOS login keychain, as ordinary keychain items tagged `Search` | Search, signed by Office Commun. Any other app triggers the system's permission dialog. |
| History, bookmarks, open tabs, hidden elements | Small JSON files in `~/Library/Application Support/Search/` | You. |
| Cookies and site data | WebKit's own store for the app | The sites that set them, as in any browser. |
| Extensions | Unpacked in `~/Library/Application Support/Search/Extensions/`, their data in WebKit's extension store. With **Separate extensions by profile** on, other profiles use their own stores and folders under `ProfileExtensions/`. | Each extension, within the permissions you accepted when adding it. |
| News by email, the iPhone beta | Only if you type your email and press Join or Ask (the What's New card, the welcome, Settings › About): one HTTPS POST to searchbrowser.app with the address, where you pressed (`app-whats-new`, `app-welcome`, `app-settings`), which Mac download you have and, if ticked, that you want the iPhone beta. Your Mac keeps two yes/no flags, never the address. See `OptIn.swift`. | Office Commun, to send those emails through Resend; every one has a link to stop them, and hello@searchbrowser.app removes the address. |
| Sync with iCloud | While it is on (Settings › General; on for a new install from the moment you leave the welcome, off for a Search you had before until you turn it on): open tabs, pins, spaces, bookmarks, your search engine (and its suggestions address) and look, in Search's own zone of your private iCloud database, their contents end to end encrypted. Never private tabs, history, passwords, cookies or sign-ins. See `SYNC.md` and `ICloudSync.swift`. | You, on your devices signed in to your Apple Account. Not Office Commun: there is no server of ours. |
| Handoff | While it is on (Settings › General; on for a new install from the moment you leave the welcome, off for a Search you had before until you turn it on): the address and title of the page in front, handed to macOS, which offers it to your iPhone, iPad and other Macs. Never a private tab. See `Handoff.swift`. | Your devices signed in to your Apple Account, through Apple's Handoff. |
| Search suggestions | Off by default. When enabled, Search sends partial searches as you type, except in private tabs. It filters out text that looks like a web address, file path, email address or secret key. See [EngineSuggest.swift](Sources/Search/EngineSuggest.swift). | Your search engine’s suggestions service. |

A **private tab** (`⇧⌘N`) has its own cookie jar and leaves nothing behind when it closes.

Apps you allow in System Settings › Privacy & Security › Automation can read the address and title of your tabs with AppleScript, a small window's page included, and the name of the space and profile each window is in; private tabs are never shown, and a window with one in front shows neither name.

## Keyboard

These are the defaults. You can change menu shortcuts in Settings › Keyboard & Mouse › Shortcuts.

| | |
|---|---|
| `⌘N` new window · `⇧⌘W` close window | `⇧⌘N` new private tab |
| `⌘L` address · `⌘K` switch tab · `⌘T` new tab · `⌘W` close · `⇧⌘T` reopen | `⌘[` `⌘]` back, forward · `⇧⌘[` `⇧⌘]` previous, next tab · `⌘1`–`⌘9` jump |
| `⇧⌘S` tabs down the left or across the top · `⌘S` fold the sidebar away · `⇧⌘B` bookmark this page | `⇧⌘R` reading mode · `⇧⌘P` float the video · `⇧⌘H` hide something · `⇧⌘U` what is hidden here |
| `⌘F` find · `⌘D` duplicate tab · `⇧⌘C` copy address · `⇧⌘V` paste and go | `⌘Y` history · `⇧⌘J` downloads · `⌘,` settings · `⌥⌘L` passwords |

Space keys (Control+1–9 by default) and the modifier used to peek at a link can be changed in Settings › Shortcuts while those features are enabled.

`⌘R` reloads the page; `⌥⌘R` reloads it from origin, checking everything cached with the site again, as Safari's Reload Page From Origin, which is also in a right-click on the reload button.

Hold Control and press `Tab` to move through the tab switcher. Add Shift to go back. On a page, `Tab` moves between links and form fields.

In Split View, `⌃⌘←` and `⌃⌘→` move focus left and right. `⌘W` closes the focused tab. Press `⌥⌘N` again or choose Tabs › Separate Split Tabs to keep all the pages open as separate tabs.

---

## For developers

### Why the source is here

So anyone can read exactly what a browser handling their passwords and history is doing, build it themselves, or fix something that bothers them. The browser has about 169,000 lines of Swift in [Sources/Search](Sources/Search), with one file per concern and no dependencies beyond what Apple ships with macOS.

### Building it

- macOS 14 or later, Xcode 16 / Swift 6 toolchain
- `swift build --product Search` builds the browser. `swift run Search` builds and launches it from the Swift package.
- `./build.sh` — assembles a real, double-clickable `Search.app` in `build/`, ad-hoc signed so it runs on your own Mac. `SEARCH_DEV=1 ./build.sh` makes it a dev build, on a yellow icon and named for its branch (`Search-split-view` from `claude/split-view-4a6927`), so it's never mistaken for an installed Search or for another worktree's build; `SEARCH_FEATURE=name` picks the name. It shares the installed app's settings and its bundle id, so while both run, a link from another app may land in either.

A build you make yourself won't be notarized or carry Office Commun's Developer ID, so the first launch needs a right-click → Open (or an allow in System Settings → Privacy & Security). That's expected — it's the same thing that happens with any app that isn't from the App Store or a notarized DMG. Your own build also keeps its passwords apart from a signed Search's: the keychain tells the two apart by their signatures.

`./build.sh release dmg` also makes `Search.dmg` / `Search.zip`. `./build.sh release ship` additionally notarizes and staples — that step needs a Developer ID certificate and Apple credentials, so it only really does anything for Office Commun's own releases.

### How it's put together

- **SwiftUI** for everything drawn, **AppKit** for the handful of things SwiftUI doesn't reach on macOS (the window's title bar, dragging the window by an empty part of the tab row), **WKWebView** for pages.
- One `Tab` per page. Search creates web views lazily so it can restore a session without loading every page at launch. WebKit can share a content process across pages.
- The ad blocker is a `WKContentRuleList` compiled once at launch and enforced inside WebKit's networking, before a request is made — zero cost at run time, unlike a JavaScript blocker.
- Hidden elements are a per-site list of selectors injected as a stylesheet at document start, so nothing is ever seen appearing and vanishing.
- Every colour is a light/dark pair in `Design.swift`, resolved by the window's appearance; nothing else in the code knows which mode it is in.
- Extensions run on `WKWebExtension` (macOS 15.4+). `Crx.swift` fetches an extension from the Chrome Web Store's public update address and checks the CRX3 signature against the extension's id before anything is unpacked. `Extensions.swift` is the browser's side of WebKit's contract — tabs, the window, permissions, popups. `ExtensionShims.swift` adds, at install, a small script to the extension's worker, pages and content scripts: it defines the Chrome APIs WebKit lacks — `userScripts`, `privacy`, `browsingData`, `sessions`, the old FileSystem API and more — as calls answered natively by Search, and mends the places where WebKit behaves differently from Chrome: replies from pages that don't answer, listeners added after a worker starts, workers WebKit loses track of, members and constants it leaves out. Extension pages are served from `chrome-extension://<id>/`, the address they have in Chrome, so servers and sites recognise them. `./bench ext-*` drives all of it from the shell against a test run. `ExtensionNative.swift` speaks Chrome's native messaging to hosts registered in Chrome's `NativeMessagingHosts` folders.
- `Sources/Search/` is one file per concern: `Vault.swift` is the keychain, `Shield.swift` the ad blocker, `Curtain.swift` the hidden elements, `Session.swift` what comes back at launch, `Updater.swift` the update, `Bench.swift` the test socket, and so on. There's no framework of its own to learn first.

### Testing it without closing it

Turn on **Settings › About › Developer › Let a script drive Search** and click **Copy Token**. Paste the token when the shell's `read` waits for input, then press Return. A fresh token is needed after restarting Search or turning the bench off and on. Test runs (`./bench --test` or `./bench --world NAME`) use their own sockets and need no token.

```sh
read -rs SEARCH_BENCH_TOKEN
export SEARCH_BENCH_TOKEN
tab_id=$(./bench open https://example.com)
./bench wait "$tab_id"                # until it has loaded
./bench text "$tab_id"                # the page's text
./bench shot "$tab_id" out.png        # a picture of it
./bench click "$tab_id" a             # follow the link on example.com
./bench probe                         # the window's state: open panels, a modal, every window
./bench close "$tab_id"               # leave other bench tabs open
```

Bench tabs are never selected for you, never enter the session or the history, and go when the script says so. It is how this browser is tested while somebody is using it.

An agent can drive an isolated copy of Search through `./bench-mcp`, an MCP server over the same socket. Run `./build.sh` from the repository root first, then register the server with your client:

```sh
claude mcp add search-bench -- "$PWD/bench-mcp"
codex mcp add search-bench -- "$PWD/bench-mcp"
agy mcp add --type stdio search-bench "$PWD/bench-mcp"
```

Each session starts this checkout's `build/Search.app` hidden, in a test world of its own, and wipes that world when it closes; the browser you use is never in reach. Its tools read a page as roles and names, or as an outline of its sections to open one at a time, click with real mouse events, type and check what the field holds, and wait on a condition, and a handle that has gone stale or a button that is covered is an error, never a guess. `python3 Tests/bench_mcp.py` checks it end to end.

To let an agent use the Search you have open instead, turn on Settings › About › Developer › Let coding agents use Search, and give it `./search-mcp`: `claude mcp add search -- "$PWD/search-mcp"`, or for [Hermes](https://github.com/NousResearch/hermes-agent) `hermes mcp add search -- "$PWD/search-mcp"`. Search asks you in the window each time one connects, shows a pill with Stop while it is there, and keeps it to tabs of its own; the rules are in `Sources/Search/AgentControl.swift`, and `python3 Tests/agent_control.py` checks them in a hidden probe.

**Remembered access by credential.** In Settings › About › Developer › Let coding agents use Search, turn on agents, then choose **Enroll connector…**. A window of the profile you want it in has to be open: the grant is bound to the profile of the window in front, and with none open there is nothing to bind, so enrollment says so rather than half-doing it. Enrollment needs Search's own Keychain, which a properly signed and provisioned build has; where it cannot be had, the row says so instead of failing quietly. Search generates a 32-byte credential (shown once, copy it) and stores only its SHA-256 digest. To use it, `search-mcp` reads the name and credential from its environment, so both have to reach it there at each launch. Read the credential with a hidden prompt so it never lands in your shell history, and pass both variables to the command — the same transport your MCP host uses when it injects the secret into the adapter's environment, with no secrets in argv:

```bash
IFS= read -rs credential </dev/tty
SEARCH_CONNECTOR=my-connector SEARCH_CREDENTIAL="$credential" ./search-mcp
unset credential
```

Your MCP host has to do the same at each launch: inject `SEARCH_CONNECTOR` and `SEARCH_CREDENTIAL` into the adapter's environment, because a registration records only the command and the credential must not go through argv. `search-mcp` also accepts the connector name from `--connector`, and reads `SEARCH_CREDENTIAL` from the environment only.

The credential is read from the environment, not from argv: argv is visible to every process via `ps`, while environment variables on macOS are visible only to the same user's own processes. The raw credential never appears in logs, args, or model-visible tool inputs. Each connector has its own credential; knowing one never grants access under another's name. A grant admits only in the profile it was enrolled in; with no window in front there is no profile to bind, and enrollment refuses rather than creating a grant that could never be admitted. A grant kept by an older build, with no profile bound, is likewise not honoured until it is enrolled again with a window in front. Absent, wrong, revoked or expired credentials fall through to normal one-session consent. Revoking in Settings ends active grant sessions. Turning off the agents switch in Settings forgets all remembered agents and connectors — and turning it back on waits for that reset to be durable, so a failed clear leaves the switch off rather than on over grants that were not cleared. `python3 Tests/connector_credential.py` checks the credential flow end to end in an isolated probe; its world is named `mcp` because the socket path it binds has to fit 104 bytes, which a longer world name and a long home directory together can exceed. Pass `--preflight-only` to check that path length alone.

`python3 Tests/split_view.py`, after `./build.sh`, checks Split View through the app's own model in a hidden test run with its own settings and files, all removed afterwards. It never makes or shows a window; what can only be seen (dragging onto a page's edge, the divider under the pointer, the motion) is checked by hand on a release candidate.

### Contributing

If a new or waking tab sometimes stays blank for several seconds, [check for a delay in automatic proxy discovery](CONTRIBUTING.md#a-tab-sometimes-stays-blank-for-several-seconds).

Issues and pull requests are genuinely welcome — see [CONTRIBUTING.md](CONTRIBUTING.md) for how this is reviewed and what tends to get merged. The short version: small changes, no new dependencies, nothing that phones home. Found a security problem? Please report it privately, as [SECURITY.md](SECURITY.md) says.

### License

MIT — see [LICENSE](LICENSE). Do what you want with the code. "Search" and the app icon are Office Commun's; please rename a fork before distributing it under another name.
