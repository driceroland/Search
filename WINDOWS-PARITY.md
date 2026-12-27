# Windows parity for Search v1.0.30

Baseline `da77e7424f61bd56fe908bc0b00d6252b0d87868`. The file list comes from the release tree, and the settings list comes from its Settings index. Windows work can satisfy several Swift files, so coverage measures behavior per upstream file.

**Verified** requires a Windows equivalent and matching test evidence. **Partial** records a working subset. **Open** records work without a verified equivalent. **macOS only** records Apple-specific behavior covered by the platform exclusions. A partial item counts toward Windows coverage and earns no verified credit.

Regenerate this report and the summary in [README.Mac.md](README.Mac.md#windows-parity) with `python scripts/windows_parity.py`. Record implementation and test evidence in [the parity manifest](scripts/windows_parity.json).

## Totals

| Scope | Verified | Partial | Open | macOS only | Windows coverage | Verified parity |
| --- | --- | --- | --- | --- | --- | --- |
| Swift application, build, and plugin files | 45 | 171 | 261 | 10 | 45.3% | 9.4% |
| Swift regression and test support files | 126 | 108 | 289 | 10 | 44.7% | 24.1% |
| All v1.0.30 Swift files | 171 | 279 | 550 | 20 | 45.0% | 17.1% |
| v1.0.30 Settings index | 229 | 53 | 0 | 9 | 100.0% | 81.2% |
| User-facing features | 14 | 35 | 0 | 1 | 100.0% | 28.6% |

## Swift file coverage by target

| Scope | Verified | Partial | Open | macOS only | Windows coverage | Verified parity |
| --- | --- | --- | --- | --- | --- | --- |
| Icon | 0 | 1 | 0 | 0 | 100.0% | 0.0% |
| Installer | 0 | 0 | 1 | 0 | 0.0% | 0.0% |
| Package manifest | 0 | 1 | 0 | 0 | 100.0% | 0.0% |
| Prototype | 0 | 0 | 1 | 0 | 0.0% | 0.0% |
| Sources/DevToolsFull | 0 | 0 | 158 | 0 | 0.0% | 0.0% |
| Sources/DevToolsLite | 0 | 1 | 0 | 0 | 100.0% | 0.0% |
| Sources/DevToolsShared | 0 | 4 | 5 | 0 | 44.4% | 0.0% |
| Sources/Search | 45 | 164 | 94 | 10 | 69.0% | 14.9% |
| Sources/SearchPluginAPI | 0 | 0 | 1 | 0 | 0.0% | 0.0% |
| Tests | 0 | 0 | 4 | 0 | 0.0% | 0.0% |
| Tests/AddressRegression | 0 | 1 | 0 | 0 | 100.0% | 0.0% |
| Tests/DevToolsFullUnitTests | 0 | 0 | 1 | 0 | 0.0% | 0.0% |
| Tests/HistoryRegression | 0 | 1 | 1 | 0 | 50.0% | 0.0% |
| Tests/NavPlain | 0 | 0 | 1 | 0 | 0.0% | 0.0% |
| Tests/RegistrableRegression | 1 | 0 | 0 | 0 | 100.0% | 100.0% |
| Tests/RelaunchProbe | 0 | 0 | 1 | 0 | 0.0% | 0.0% |
| Tests/ScrollPlain | 0 | 0 | 1 | 0 | 0.0% | 0.0% |
| Tests/SearchTests | 125 | 106 | 280 | 10 | 45.2% | 24.5% |
| scripts | 0 | 0 | 1 | 0 | 0.0% | 0.0% |

## User-facing features

| Feature | Status | Parity | Windows implementation or evidence |
| --- | --- | --- | --- |
| Native Windows caption commands and compact orientation | Verified | 100% | The window controls use Search's traffic lights and dispatch Windows system commands. Desktop tests check both orientations, both top bar heights, Snap hit testing, inactive and hover colors and full-screen exit. |
| Navigate an HTTP page in WebView2 | Verified | 100% | The x64 smoke test loads a loopback page through `Tab.cs` and checks the document title. |
| Separate regular and private cookie jars | Verified | 100% | `Tests/WindowsSmoke.cs` confirms isolation between the regular profile and two private tabs. |
| Keep private tabs out of saved sessions and history | Verified | 100% | `SessionTests.cs`, `LibraryTests.cs`, and the Windows smoke test cover filtering and serialization. |
| Window session restore and startup choices | Partial | 0% | Fresh installs show Welcome, with optional import and layout choices. Older profiles retain their startup state. Cold and tray launches preserve spaces, pins, groups and splits. Session-only sign-ins remain. |
| Tray opens Settings in a browser tab | Verified | 100% | `Tests/WindowsSmoke.cs` invokes the tray command and verifies the native settings panel is hosted in a tab. |
| Search settings and shortcut editing | Partial | 0% | SettingsParity.WindowsTests.cs, GlassSettings.WindowsTests.cs and MotionSettings.WindowsTests.cs exercise groups, gated controls, search, binding edits and persistence. See individual settings for remaining gaps. |
| Visual layout and layout preferences | Partial | 0% | Desktop tests cover Welcome, sidebar layout, page cards, blur, window outlines, resize targets and exterior shadows. Design.WindowsTests.cs tests light and dark capsules at 100%, 125%, 150% and 200% in WPF. Liquid uses a Windows approximation. Full visual equivalence remains unverified. |
| Tab switching, naming, and moving | Partial | 0% | The switcher supports grid navigation, separate small windows, split previews, close, mute, reload and live transfer. Cross-monitor drags and group moves need more work. |
| Pins, folders, and tab groups | Partial | 0% | WindowsPinsSmoke.cs covers links, script openers, redirects and close policy. IconBackdrop.WindowsTests.cs and TabCloseParity.WindowsTests.cs cover replacement icons, group undo and folder moves. Further pointer and preview checks remain. |
| Split View with up to four pages | Partial | 0% | SplitLayoutTests.cs, SplitResize.WindowsTests.cs and SplitUndoTests.cs cover rows, stacks, mixed arrangements, focus, resizing, restoration and pane separation. Peek preserves a live page. Real pointer drags across windows still need verification. |
| Tab suspension and inactive-tab closure | Partial | 0% | WebView2 preserves the tab while suspended. Synthetic frame tests cover camera, microphone, screen sharing and silent WebRTC calls. Hard discard and physical devices still need verification. |
| Spaces, profiles and routing | Partial | 0% | WindowsSpacesSmoke.cs covers live reuse, space controls, dragging, independent sign-ins, external link prompts, parked pins and history. Sharing an entire split across spaces remains incomplete. |
| Arc sidebar and Zen current session imports | Partial | 0% | Windows reads Arc, Zen session and recovery data, Chromium and Gecko bookmarks, Yab, Ardia and unencrypted Dia files. Browser discovery and protected Mac databases remain. |
| Bookmarks and bookmark HTML export/import | Partial | 0% | HTML round trips, replacement and recovery, welcome import, native page commands, sidebar folders, toolbar overflow and keyboard focus are tested. External browser workflows remain. |
| History and recently closed | Verified | 100% | HistoryScopeTests.cs, HistoryCache.WindowsTests.cs, HistoryRefresh.WindowsTests.cs and TabCloseParity.WindowsTests.cs cover scoped visits, migration, selection, restoration, archive and recent entries. |
| Search engines, suggestions and site keywords | Partial | 0% | The release engine and site tables now generate C# directly. Windows tests cover private exclusions, suggestion selection, site shortcuts, result ordering and HTTPS OpenSearch descriptions. Profile-specific request routing remains. |
| Address commands | Partial | 0% | AddressCommandTests.cs and TabHistory.WindowsTests.cs cover named spaces, profiles, split and pin commands, duplicate history URLs and exact entry IDs. Physical long-press and third-party command variants remain. |
| International URL display, paste, and tracking cleanup | Partial | 0% | AddressTests.cs and SelectedAddressTests.cs cover Unicode display, ASCII copy, selected addresses, escaping and paste safeguards. Tracking cleanup still uses a Windows list. |
| Downloads and progress controls | Partial | 0% | Scoped folders, pause and retry, floating views and screenshot discovery are tested. OS dialogs, external drag targets and additional interrupted transfers remain. |
| Local Markdown editing and preview | Verified | 100% | LocalMarkdownPreviewTests.cs, MarkdownDocumentTests.cs and MarkdownRoutingTests.cs cover the parsing budget, local images, navigation, scroll, draft retention and conflicts. When transactional overwrite is unavailable, Save As preserves the draft. |
| Remote Markdown preview | Verified | 100% | MarkdownRoutingTests.cs checks a single response, status and MIME guards, both Markdown types, plain-text URLs, explicit downloads, original source, links and navigation. |
| Reading mode | Verified | 100% | ReaderGuessTests.cs and ReaderControls.WindowsTests.cs exercise real article extraction, images, tables, media, links, citations, pointer navigation, styles and scroll restoration, including constructed stylesheets. |
| Picture-in-picture and video controls | Partial | 0% | The floating player has native playback controls, docking, resize and return across spaces. System presentation, captured-frame transition and physical trackpad behavior remain. |
| Element hiding and site styles | Partial | 0% | The release picker supports matching, moving, resizing and undo. Live CSS, private isolation and restoration work. Private review differs and restrictive content policies need further checks. |
| Ad and tracker blocking | Partial | 0% | WebView2 runs the built-in rules and user lists, scoped local responses, paused domains and cosmetic filters. Video-specific rules and the complete matching corpus remain. |
| Site permissions and connection information | Partial | 0% | Individual decisions can be reset. MIDI input requests require active approval and exclude private pages and frames. Further connection, screen-sharing and combined-device details remain. |
| Client certificates and HTTP authentication | Partial | 0% | WebView2 supplies system dialogs. Search-specific choice management needs a Windows equivalent. |
| Password management and browser-export import | Partial | 0% | WebView2 saving, strong password generation, protected Search logins and optional Windows Hello proof are available. Import, multiple accounts and live biometric verification remain. |
| Passkeys and verification codes | Partial | 0% | Chromium WebAuthn and explicit paste of copied numeric verification codes are available. Search-specific passkey UI and automatic code suggestions remain. |
| Extension installation and management | Partial | 0% | ExtensionStore.WindowsTests.cs checks Add to Search on a WebView2 Store fixture, listing navigation and origin validation. Live Store installation, updates and per-site enforcement remain unverified. |
| Extension toolbar, popup and side panel | Partial | 0% | WebView2 loads manifest actions, panels and options inside their own profile. The desktop suite checks popup resizing, Escape, pinned buttons and cleanup. Dynamic action and panel changes remain. |
| Extension APIs and native host integration | Partial | 0% | A real extension injects on allowed pages and observes excluded pages. Native messaging API availability and missing hosts are checked. Installed host interoperability and the complete API set remain. |
| Find in page and screenshots | Partial | 0% | Find uses the release script, a pane-aware capsule and cropped match indicator. Capture supports full pages, elements and areas. PDF behavior, sealed frames and the system clipboard remain unverified. |
| WebView2 DevTools entry point | Verified | 100% | Inspector.WindowsTests.cs checks F12 opens a separate WebView2 DevTools window for the active loopback URL and closes it without losing the page. It also checks the Ctrl+Shift+I dock, console, element picker and live themes. |
| Developer Tools Lite, Full and their tests | Partial | 0% | Device Toolbar and local Lighthouse checks run on a live WebView2 tab. Private pages are excluded. Recorder, the full custom developer package and remaining audits are pending. |
| Settings and spaces file transfer | Verified | 100% | `SettingsTransferTests.cs`, `SpacesExportTests.cs` and `WindowsSpacesSmoke.cs` cover v1 settings and spaces, optional filter subscriptions and bookmarks HTML. |
| Translate a page on-device | Partial | 0% | WebView2 uses an available local language model to translate in place. Desktop tests exercise the pipeline with deterministic text, including dynamic content and restoring the original. Live model availability and language coverage remain unverified. |
| Network proxy, private proxy routes, and PAC | Partial | 0% | The manual HTTP and SOCKS5 routes apply on restart to WebView2 and managed requests. Loopback tests exercise forwarding and failure. Private-only routes, PAC and credentials remain. |
| Standalone benches and user-approved automation tools | Partial | 0% | Local test plans and a user-approved stdio MCP bridge run in isolated windows. Tests cover confirmation and Stop. The full command set, multiple agents and remembered trust remain. |
| Background audio and system media controls | Partial | 0% | PlayerRowTests.cs checks the sidebar with a cross-origin audio frame, background tabs, paused sessions and simulated Windows transport controls. Live Spotify, physical media keys and multi-window sessions need verification. |
| Session-cookie restoration and sign-in policy | Partial | 0% | Selected sites can share cookies across separate spaces in a profile, including sign-out. Recovery of session-only cookies after a clean WebView2 shutdown remains open. |
| Signed Windows update distribution | Partial | 0% | Installed packages can use Microsoft Store or App Installer support. Unit tests use fake providers. Portable ZIPs lack a signed update feed and no live signed upgrade was exercised. |
| Clipboard, sharing and quick-window workflows | Partial | 0% | Sharing.cs offers web links and multi-link text from tabs, groups and spaces. TabShare.WindowsTests.cs uses a real Windows data package and intercepts the final chooser. Recipient apps remain unverified. |
| Browser registration for HTTP and HTTPS | Partial | 0% | BrowserRegistrationTests.cs checks per-user capabilities, HTML, HTTP, HTTPS and safe launch arguments. Real default application changes remain untested. |
| Webmail and external mail routing | Partial | 0% | Windows supports mailto, four webmail providers, external drafts and picker fallback. Tests use simulated handlers. Live Windows default selection and provider interaction remain unverified. |
| Apple-only Liquid Glass, iCloud, and Apple Passwords integration | macOS only | — | Windows uses its own chrome and profile stores. This row covers Apple-specific integrations, with portable profile and credential work tracked separately. |
| Built-in address aliases | Verified | 100% | AddressCommandTests.cs checks whole aliases and partial matches. WindowsSmoke.cs types preferences through the browser command path. |
| Read bounded local UTF-8 text | Verified | 100% | LocalMarkdownPreviewTests.cs checks the v1.0.30 size limit, binary input, invalid UTF-8 and valid text. |
| Alternate search engine on Shift+Enter | Verified | 100% | WindowsSmoke.cs checks the disabled behavior and an HTTP navigation to an alternate engine with an encoded literal query. |

## Settings by page

| Scope | Verified | Partial | Open | macOS only | Windows coverage | Verified parity |
| --- | --- | --- | --- | --- | --- | --- |
| about | 5 | 6 | 0 | 0 | 100.0% | 45.5% |
| appearance | 70 | 4 | 0 | 2 | 100.0% | 94.6% |
| browsing | 28 | 8 | 0 | 0 | 100.0% | 77.8% |
| extensions | 0 | 1 | 0 | 1 | 100.0% | 0.0% |
| general | 14 | 5 | 0 | 3 | 100.0% | 73.7% |
| keyboard | 19 | 6 | 0 | 0 | 100.0% | 76.0% |
| passwords | 0 | 9 | 0 | 3 | 100.0% | 0.0% |
| privacy | 8 | 3 | 0 | 0 | 100.0% | 72.7% |
| spaces | 35 | 10 | 0 | 0 | 100.0% | 77.8% |
| tabs | 49 | 1 | 0 | 0 | 100.0% | 98.0% |
| themes | 1 | 0 | 0 | 0 | 100.0% | 100.0% |

## Settings inventory

| Setting | Page | ID | Status | Parity | Windows implementation or evidence |
| --- | --- | --- | --- | --- | --- |
| Open links from other apps | general | `general.default` | Partial | 0% | BrowserRegistrationTests.cs verifies HTTP, HTTPS and HTML capabilities and rejects invalid protocol arguments. The real Windows Default Apps flow remains unverified. |
| Email links open in | general | `mail.webmail` | Verified | 100% | Settings.cs offers the Windows handler and four webmail providers. WebmailTests.cs and WebmailRoutingTests.cs exercise recipient handling and routing without sending mail. |
| Make Search open email links | general | `mail.default` | Partial | 0% | DefaultBrowser.cs registers per-user mailto capabilities on request. BrowserRegistrationTests.cs verifies the handler commands and WebmailRoutingTests.cs checks the picker fallback. Actual Default Apps selection is untested. |
| Bring things over | general | `general.import` | Partial | 0% | Welcome.Import.cs and WelcomeImport.WindowsTests.cs cover detected Chromium and Firefox profiles, manual files and partial failures. Direct import is limited to bookmarks and history. Passwords require a separate export. |
| Export spaces | general | `general.exportSpaces` | Verified | 100% | `WindowsSpacesSmoke.cs` checks both native file writers and the Settings action. `SpacesExportTests.cs` exercises the exported hierarchy and privacy filtering. |
| Export bookmarks | general | `general.exportBookmarks` | Verified | 100% | BookmarksExportTests.cs checks atomic HTML export, profile naming, empty folders, nesting, duplicate names and reimport. |
| Sync with iCloud | general | `icloud` | macOS only | — | This setting controls an Apple-specific platform exclusion. |
| Delete Search's data from iCloud | general | `icloud.erase` | macOS only | — | This setting controls an Apple-specific platform exclusion. |
| Handoff to your iPhone and iPad | general | `handoff` | macOS only | — | This setting controls an Apple-specific platform exclusion. |
| Sync Macs through a folder | general | `sync` | Partial | 0% | General lets users choose, change, synchronize or leave a folder. Synthetic peer tests pass. Live mixed-platform sync remains unverified. |
| Confirm before quitting | general | `quit.confirm` | Verified | 100% | QuitConfirmation.WindowsTests.cs checks the saved preference, Ctrl+Q and tray prompts, Cancel as default, Escape, repeated requests, ownerless and modal windows, and active download warnings. |
| Save to | general | `downloads.folder` | Verified | 100% | The desktop fixture changes and resets profile and space destinations, tests picker cancellation and saves a WebView2 download under the originating space. |
| Ask where to save each file | general | `downloads.ask` | Verified | 100% | WindowsDownloadSmoke.cs exercises WebView2 sending a file to the destination selected by the native save dialog callback. |
| Remember the last download folder | general | `downloads.rememberFolder` | Verified | 100% | DownloadFoldersTests.cs and WindowsDownloadSmoke.cs check the next save location, destination changes, private isolation and independent space defaults. |
| Downloads and local files | general | `downloads.extras` | Verified | 100% | SettingsParity.WindowsTests.cs expands General and checks the download speed, screenshot and Markdown choices. WindowsDownloadSmoke.cs and Screenshots.WindowsTests.cs exercise the download list and folder watcher. |
| Preview Markdown files | general | `markdown.local` | Verified | 100% | LocalMarkdownPreviewTests.cs, MarkdownDocumentTests.cs and MarkdownRoutingTests.cs cover file limits, editing, scroll, retained drafts, save conflicts, Save As, local images and navigation. |
| Always show the downloads button | general | `downloads.button` | Verified | 100% | WindowsDownloadSmoke.cs checks the enabled button is visible while idle. |
| Show screenshots in Downloads | general | `downloads.screenshots` | Partial | 0% | Screenshots.WindowsTests.cs exercises new and renamed screenshots, folder creation, filtering, original file paths and drag data. The real Snipping Tool and external drop targets still need testing. |
| Icons for a download's buttons | general | `downloads.icons` | Verified | 100% | WindowsDownloadSmoke.cs checks the active-row button switches to a glyph with an accessible label. |
| Show download speed | general | `downloads.speed` | Verified | 100% | WindowsDownloadSmoke.cs checks the active row displays a measured transfer speed. |
| Warn before downloading a file again | general | `downloads.twice` | Verified | 100% | WindowsDownloadSmoke.cs checks a pending download is reused and a completed download prompts. Refusing preserves the original and accepting saves a separate copy. The C# unit suite checks the default and address matching. |
| Open Downloads | general | `downloads.open` | Verified | 100% | WindowsDownloadSmoke.cs exercises tab, floating card, and side-panel modes, including the default show shortcut and a separate custom toggle. |
| Home background | themes | `home.theme` | Verified | 100% | ThemesPage.WindowsTests.cs checks responsive background families, presets, preview, side and top layout, image management, intensity and field adjustments. |
| Appearance | appearance | `look` | Verified | 100% | Light, Dark and Auto use the release-sized pictures. SettingsScrollKeptTests.cs selects each and checks the effective preference and selection ring after a redraw. |
| Darken pages that stay light | appearance | `pages.dusk` | Verified | 100% | DuskSwitchTests.WindowsTests.cs exercises the generated release engine, automatic detection, private and site decisions, frames, pause and both shortcuts. Glass.WindowsTests.cs checks live transparency changes. |
| Web Inspector | appearance | `inspector.colors` | Verified | 100% | Inspector.WindowsTests.cs switches the palette and dark mode on real pages. SettingsParity.WindowsTests.cs verifies grouped controls, individual search and advanced navigation. |
| Chrome's colors in the Web Inspector | appearance | `inspector.chrome` | Verified | 100% | Inspector.WindowsTests.cs checks the WPF inspector on real pages and switches palettes and forced dark mode at runtime. |
| Keep the Web Inspector dark | appearance | `inspector.dark` | Verified | 100% | Inspector.WindowsTests.cs checks the WPF inspector on real pages and switches palettes and forced dark mode at runtime. |
| Tabs | appearance | `tabs.layout` | Verified | 100% | SettingsScrollKeptTests.cs selects Top, Left, Right and Icons only. The desktop tab-placement fixture exercises the live layouts, folding and address controls. |
| Close button in the middle of the icon | appearance | `sidebar.icons.crossMiddle` | Verified | 100% | IconCloseTests.cs verifies the immediate centered button on the active tab. NarrowStripTests.cs excludes pins. |
| Close button on every tab | appearance | `sidebar.icons.crossEvery` | Verified | 100% | IconCloseTests.cs checks the half-second corner delay and closes a background page without activating it. NarrowStripTests.cs excludes pins. |
| Hide the column until the pointer reaches the edge | appearance | `sidebar.hides` | Verified | 100% | FoldIconsEdgeTests.cs checks that the full-width page stays put during automatic edge reveal, Ctrl+S docks and undocks without overwriting the preference, and a saved manual-only restriction does not block it. SettingsParity.WindowsTests.cs checks the dependent controls. |
| The column | appearance | `window.column` | Verified | 100% | SettingsParity.WindowsTests.cs exercises the release order, nested dependencies, search and state changes in The column. ColumnDrag.WindowsTests.cs, SideIcons.WindowsTests.cs and FullScreenHelm.WindowsTests.cs cover the corresponding layout controls. |
| Slide the column in and out | appearance | `sidebar.slides` | Verified | 100% | FoldDwellTests.cs checks the 260 and 220 ms timings and the system fade. FoldIconsEdgeTests.cs exercises cancelling a slide and reducing animations. |
| ⌘S makes the column icons only | appearance | `sidebar.foldIcons` | Verified | 100% | SettingsParity.WindowsTests.cs switches Ctrl+S to icons, checks the pill setting and preserves the choice across automatic hiding. FoldIconsEdgeTests.cs checks the shortcut, tile strip and temporary expansion over the page. |
| Opened icons as one pill per tab | appearance | `sidebar.icons.pills` | Verified | 100% | SideIcons.WindowsTests.cs verifies the Appearance switch, two sidebar positions, stable anchors, close hit areas and live speaker controls in both states. |
| Only ⌘S brings the folded column back | appearance | `sidebar.foldStays` | Verified | 100% | `FoldStaysPutTests.generated.cs` tests edge behavior. `WindowsTabsSmoke.cs` uses the real switch, folds the column and restores it with Ctrl+S. |
| Say when a link opens behind the folded column | appearance | `fold.saysOpenedBehind` | Verified | 100% | OpenedBehindNoticeTests.cs checks the default and opt-out, background only, and the three-second clickable notice for the correct tab. |
| Loading line along the page's top | appearance | `fold.loadingLine` | Partial | 0% | LoadingLine.WindowsTests.cs checks the default-off line, active-page isolation, three placements, reload, stop and DOM completion. WebView2 reports milestones, so progress between them is approximate. |
| The page as a card | appearance | `layout.cards` | Verified | 100% | Glass.WindowsTests.cs samples the different card and edge-to-edge grounds, seam and clipping. Welcome.WindowsTests.cs checks fresh defaults and the nested card. SettingsParity.WindowsTests.cs exercises the picker. |
| Keep the card in full screen | appearance | `layout.cardsFullScreen` | Verified | 100% | FullScreenEscapeTests.cs and InWindowFullScreenTests.cs cover page card eligibility and the three traffic lights in both orientations. |
| Float the hidden column as a card | appearance | `sidebar.floating` | Verified | 100% | FoldIconsEdgeTests.cs checks edge-to-edge and card modes, both sides and unchanged WebView bounds. |
| Square window corners with the column folded away | appearance | `window.squareFolded` | Verified | 100% | WindowChrome and the Windows 11 corner preference follow the fold. FoldIconsEdgeTests.cs checks both states. |
| Window buttons beside the tabs in full screen | appearance | `window.lightsFullScreen` | Verified | 100% | FullScreenEscapeTests.cs and InWindowFullScreenTests.cs cover page card eligibility and the three traffic lights in both orientations. |
| Menu bar over the page in full screen | appearance | `window.menuBarOver` | Verified | 100% | MenuBarOverPage.WindowsTests.cs checks full-screen command reveal and the viewport in overlay and push modes. Website full-screen playback remains separate. |
| Tabs across the top | appearance | `window.top` | Verified | 100% | SettingsParity.WindowsTests.cs verifies the advanced top-strip group appears only with tabs across the top. WindowsTabsSmoke.cs checks both navigation positions and both heights. |
| Back, forward and reload on the left | appearance | `toolbar.left` | Verified | 100% | `WindowsTabsSmoke.cs` verifies that the rendered navigation controls change sides. |
| Shorter tab bar | appearance | `tabs.compact` | Verified | 100% | `WindowsTabsSmoke.cs` verifies top bar spacing in both modes. |
| Always show the address bar | appearance | `address.shown` | Verified | 100% | AddressLineLaunchTests.cs checks the visible and hidden address bar including folded and icons-only states. |
| ⌘L opens the floating address field | appearance | `address.floatingOnCommand` | Verified | 100% | FloatingAddressCommandTests.cs checks the Ctrl+L preference, second press, search, persistence and dependency on a visible bar. |
| A click on the address bar opens the floating field | appearance | `address.floatingOnClick` | Verified | 100% | FloatingAddressCommandTests.cs clicks the actual address control with both values in three layouts, independent of Ctrl+L. |
| Show only the site in the address bar | appearance | `address.siteOnly` | Verified | 100% | AddressTests.cs and FloatingAddressCommandTests.cs check the resting label with and without port, www, scheme and path and verify international hosts. |
| The address bar in the page's colour | appearance | `address.pageColour` | Verified | 100% | ArcToolbar.WindowsTests.cs exercises full and site-only addresses, real page color sampling after attachment and both widths. |
| A toolbar on each page in Split View | appearance | `address.paneToolbars` | Verified | 100% | SplitControlsTests.cs exercises individual toolbar navigation and address ownership, including the layout and address visibility prerequisites. |
| A toolbar for the page beside the Side Panel | appearance | `address.panelBeside` | Verified | 100% | SidePanelTests.cs and SidePanel.WindowsTests.cs check the saved keys, each toolbar, placement, independent controls and switching profiles. |
| Show Side Panel's toolbar | appearance | `address.panelToolbar` | Verified | 100% | SidePanelTests.cs and SidePanel.WindowsTests.cs check the saved keys, each toolbar, placement, independent controls and switching profiles. |
| Address width | appearance | `address.width` | Verified | 100% | SettingsScrollKeptTests.cs switches between Small and Medium and ArcToolbar.WindowsTests.cs checks the rendered addresses in both widths. |
| Address bar position | appearance | `address.place` | Verified | 100% | SettingsScrollKeptTests.cs selects Sidebar and Above the page. FloatingAddressCommandTests.cs and AddressLineLaunchTests.cs exercise the column, above-page row and top layout with the sidebar expanded, hidden or icons-only. |
| Extensions button at the top | appearance | `extensions.atTop` | Verified | 100% | SettingsParity.WindowsTests.cs exercises the independent Extensions button, the other top buttons, and the requirement that the address remain in a titled column. |
| Fade scroll bars when scrolling stops | appearance | `scrollbars.fade` | Verified | 100% | ScrollbarsTests.cs, ChromeScrollbars.WindowsTests.cs and Scrollbars.WindowsTests.cs verify the release key, default, WPF and WebView2 fade and restore, and live changes. |
| Glass | appearance | `window.glass` | Verified | 100% | GlassSettings.WindowsTests.cs checks the switch and release defaults. Glass.WindowsTests.cs checks the material in both layouts, opaque fallback and full-screen restoration. A Windows 11 desktop probe confirmed that the blur follows the window behind Search. |
| Pages on the glass | appearance | `window.glass.pages` | Verified | 100% | Glass.WindowsTests.cs changes the live WebView canvas, Dusk treatment and split cards, checks full screen and confirms that the document survives. |
| Glass style | appearance | `window.glass.style` | Partial | 0% | Frosted uses Windows desktop blur. Liquid uses a lighter tint, sheen and rim. GlassSettings.WindowsTests.cs covers both choices and persistence. The Apple refraction effect differs. |
| Transparency | appearance | `window.glass.clear` | Verified | 100% | GlassSettings.WindowsTests.cs checks conditional placement, persistence and updates in the space picker. Glass.WindowsTests.cs measures both endpoints of the release tint range. |
| Grain | appearance | `window.glass.grain` | Verified | 100% | GlassSettings.WindowsTests.cs exercises Advanced and the space picker. Glass.WindowsTests.cs checks the 64-point grain tile and its independent opacity. |
| Liquid Glass tab | appearance | `tabs.liquid` | macOS only | — | This setting controls an Apple-specific platform exclusion. |
| Glass on pinned squares | appearance | `tabs.liquid.pins` | macOS only | — | This setting controls an Apple-specific platform exclusion. |
| Roomier tabs | appearance | `sidebar.roomy` | Verified | 100% | SideBar.WindowsTests.cs and TabBar.WindowsTests.cs check the 28- and 36-point heights, compact and roomy mark sizes, balanced pin columns and the independent horizontal strip. |
| Bigger pinned squares | appearance | `sidebar.roomy.squares` | Verified | 100% | `PinLookTests.cs` checks compact, roomy and Arc heights. `Settings.cs` gates the control on sidebar layout and roomier tabs. |
| Pinned square corners | appearance | `pins.corner` | Verified | 100% | `PinLookTests.cs` checks all corner ratios. `WindowsPinsSmoke.cs` verifies the rounded native tile and keyword search. |
| Pinned square size | appearance | `pins.size` | Verified | 100% | `PinLookTests.cs` measures compact and large layouts. The desktop suite checks keywords and placement restrictions. |
| Buttons at the top | appearance | `sidebar.doorsUp` | Verified | 100% | ExtensionPopupSizingTests.cs verifies bookmarks, downloads and extensions fit in a wide header and fall back in a narrow one. |
| Space out back, forward and reload | appearance | `sidebar.evenHelm` | Verified | 100% | IconCloseTests.cs and FullScreenHelm.WindowsTests.cs check the narrow row, hidden lights, left and right columns, optional navigation buttons and toolbar placement. |
| Move the window by its top only | appearance | `sidebar.still` | Verified | 100% | ColumnDrag.WindowsTests.cs hit-tests both layouts and observes native move requests above the drag threshold. The switch disables only the empty column area. The window manager handles movement. |
| Arc-style sidebar | appearance | `sidebar.arc` | Partial | 0% | Arc pin fills, tab corner radii, selection and shadows are implemented. SideBar.WindowsTests.cs covers the selected tab and resting pin. Some hover and drag visuals remain. |
| Extensions at the address | appearance | `extensions.atAddress` | Verified | 100% | An installed pin sits beside the address or wraps beneath it at 165 px in ExtensionPopupSizingTests.cs. |
| Buttons | appearance | `buttons.shown` | Verified | 100% | SettingsParity.WindowsTests.cs checks the two ordered groups in Appearance under Advanced. The live controls change both the navigation row and the footer. |
| Back, forward and reload | appearance | `helm.shown` | Verified | 100% | SettingsParity.WindowsTests.cs checks all three navigation choices and changes Reload. SideBar.WindowsTests.cs hides and restores the controls without shifting the traffic lights. |
| Buttons under the column | appearance | `foot.shown` | Verified | 100% | SettingsParity.WindowsTests.cs checks the four choices and the Bookmarks switch. Welcome.WindowsTests.cs verifies the fresh footer. ExtensionPopupSizingTests.cs exercises hidden buttons and pinned extensions. |
| Sidebar button | appearance | `sidebar.foldButton` | Verified | 100% | SideBar.WindowsTests.cs toggles the fold control, checks its position beside the lights and checks the opposite sidebar and vertical arrangement. |
| Narrow to icons | appearance | `sidebar.narrowIcons` | Verified | 100% | Release SideBar.held and Metrics are compiled directly. NarrowStripTests.cs and IconCloseTests.cs check the threshold, default, saved width and Ctrl+S. |
| Back, forward and reload in the strip | appearance | `sidebar.narrowIcons.helm` | Verified | 100% | NarrowStripTests.cs checks the Windows default, older profiles and the saved opt-out. SideBar.WindowsTests.cs checks navigation while dragging through the strip threshold. |
| What's playing in other tabs | appearance | `sidebar.player` | Verified | 100% | PlayerRowTests.cs exercises playback controls, the visibility setting and Spotify row styles with a test transport session. |
| Spotify in the sidebar | appearance | `sidebar.spotify` | Partial | 0% | PlayerRowTests.cs checks simulated Spotify sessions and a cross-origin HTML audio player. Live Spotify remains unverified. |
| Spotify row | appearance | `sidebar.spotify.style` | Verified | 100% | PlayerRowTests.cs exercises playback controls, the visibility setting and Spotify row styles with a test transport session. |
| Tabs show | appearance | `glyph` | Verified | 100% | Welcome.WindowsTests.cs verifies the initial Site icons choice and switches to Letters and back. FaviconMemory.WindowsTests.cs checks the rendered WebView2 icon and replacement in a live tab. |
| High contrast text | appearance | `tabs.highContrast` | Verified | 100% | TabBar.WindowsTests.cs checks that the setting changes the mark and title to the primary ink, then restores the quiet colour. |
| Show counts on pins | appearance | `tabs.pinCounts` | Verified | 100% | `UnreadTests.cs` checks parsing. `WindowsPinsSmoke.cs` looks up the control and checks a background WebView2 title updates the badge. |
| Show the bookmarks bar | appearance | `bookmarks.bar` | Verified | 100% | BookmarksBarMenuTests.cs exercises the preferences in a WPF window, including compact icons, expanded nested folders, overflow and the folded new tab. BookmarksBarFoldTests.cs and SideBookmarksTests.cs cover layout conditions. |
| Show the bookmarks bar in the sidebar | appearance | `bookmarks.side` | Verified | 100% | BookmarksBarMenuTests.cs exercises the preferences in a WPF window, including compact icons, expanded nested folders, overflow and the folded new tab. BookmarksBarFoldTests.cs and SideBookmarksTests.cs cover layout conditions. |
| Bookmarks bar | appearance | `bookmarks.extras` | Verified | 100% | SettingsParity.WindowsTests.cs checks the Appearance disclosure, search and breadcrumb. BookmarksBarMenuTests.cs covers icons, new tabs and sidebar placement. |
| Show icons only on the bookmarks bar | appearance | `bookmarks.iconsOnly` | Verified | 100% | BookmarksBarMenuTests.cs exercises the preferences in a WPF window, including compact icons, expanded nested folders, overflow and the folded new tab. BookmarksBarFoldTests.cs and SideBookmarksTests.cs cover layout conditions. |
| Show the bookmarks bar only on new tabs | appearance | `bookmarks.newTabOnly` | Verified | 100% | BookmarksBarMenuTests.cs exercises the preferences in a WPF window, including compact icons, expanded nested folders, overflow and the folded new tab. BookmarksBarFoldTests.cs and SideBookmarksTests.cs cover layout conditions. |
| Save power in Low Power Mode | appearance | `motion.light` | Verified | 100% | MotionSettings.WindowsTests.cs checks shortening under Energy Saver and the opt-out. SleepFrontTests.cs checks inactive tab limits under the same policy. |
| Motion | appearance | `motion.extras` | Verified | 100% | MotionSettings.WindowsTests.cs checks the grouped Advanced choices, order, expanded help, search, breadcrumb, persistence, download flight and Windows Energy Saver override. |
| Animate downloads | appearance | `motion.downloads` | Verified | 100% | The download tests cover animation eligibility, press expiry, completion, both edges and bypassing animation in instant mode. |
| Snappier space switches | appearance | `motion.snappySpaces` | Verified | 100% | Generated tests cover the release spring. SideBar.WindowsTests.cs exercises the 88% button press, release and reduced-motion behavior. MotionSettings.WindowsTests.cs checks search and persistence. |
| Reduce animations | appearance | `motion.instant` | Verified | 100% | MotionSettings.WindowsTests.cs, Scrollbars.WindowsTests.cs and WindowsSpacesSmoke.cs exercise reduced motion, immediate scroll and drag feedback, switches and download flights. Windows controls system transitions independently. |
| New tab position | tabs | `tabs.newPlace` | Verified | 100% | `NewTabAfterCurrentTests.cs` tests placement at the top, beside a page or at the end. |
| Open private tabs in a separate window | tabs | `tabs.privateWindow` | Verified | 100% | `PrivateWindowTests.cs` checks Ctrl+Shift+N, per-profile reuse, Settings routing, private WebView2 mode and last-tab close. |
| New tabs are private | tabs | `tabs.newPrivate` | Verified | 100% | `NewTabsPrivateTests.cs` and `PrivateWindowTests.cs` cover Ctrl+T, blank replacement and transfer of Ctrl+L text. |
| ⌘T always opens another tab | tabs | `tabs.newEveryTime` | Verified | 100% | `NewTabAndEscapeTests.cs` verifies repeated launch, draft preservation and forced new blanks. |
| ⌘T opens after current too | tabs | `tabs.newAfterCurrent` | Verified | 100% | `NewTabAfterCurrentTests.cs` and `WindowsTabsSmoke.cs` exercise independent Ctrl+T placement. |
| Group ⌘-clicked links | tabs | `tabs.groupCommandLinks` | Verified | 100% | `GroupCommandLinksTests.cs` and `WindowsTabsSmoke.cs` exercise Ctrl-click link grouping and exclude private tabs and pins. |
| Links opened in front go beside their page | tabs | `tabs.frontBeside` | Verified | 100% | `GroupCommandLinksTests.cs` checks opening in front next to the source or at the end and preserves sibling order. |
| Leave a new tab when the last tab closes | tabs | `tabs.newAfterLast` | Verified | 100% | TabCloseParityTests.cs and TabCloseParity.WindowsTests.cs check the default and saved opt-out with visible, dormant and hidden pins, groups and the final empty tab. |
| What ⌘W closes | tabs | `tabs.closeShortcut` | Verified | 100% | TabsSettings.WindowsTests.cs checks all four Ctrl+W rules together and their mutual exclusion. TabCloseParity.WindowsTests.cs and TabCommandsTests.cs exercise the keyboard behavior. |
| ⌘W closes grouped tabs in one press | tabs | `tabs.closeGroupedTabs` | Verified | 100% | CloseKeysTests.cs and TabCommandsTests.cs exercise Ctrl+W on a group, under the address field, on a draft, and on the last page. |
| Keep the window when its last tab closes | tabs | `tabs.keepWindow` | Verified | 100% | TabCloseParity.WindowsTests.cs checks keeping and refocusing the last empty tab. TabsSettings.WindowsTests.cs exercises the mutually exclusive switches in the closing panel. |
| Close the window with its last page | tabs | `tabs.closeWindowWithPage` | Verified | 100% | CloseKeysTests.cs and TabCommandsTests.cs exercise Ctrl+W on a group, under the address field, on a draft, and on the last page. |
| ⌘W closes the tab under the address field | tabs | `tabs.closeUnderField` | Verified | 100% | CloseKeysTests.cs and TabCommandsTests.cs exercise Ctrl+W on a group, under the address field, on a draft, and on the last page. |
| Closing a tab goes back to the one before | tabs | `tabs.closeGoesBack` | Verified | 100% | TabCloseParityTests.cs and TabCloseParity.WindowsTests.cs exercise the viewed tab, link opener, neighbour, internal page and split-partner fallback order. |
| Swipe back closes a tab a link opened | tabs | `tabs.swipeBackCloses` | Verified | 100% | SwipeBackClosesTests.cs and Swipe.WindowsTests.cs exercise the release preference, pin exemptions, recently viewed selection and live WebView2 history. |
| Show the Home bookmarks on a new tab | tabs | `home.grid` | Verified | 100% | HomeGridTests.cs verifies a four-column grid with up to 16 Home bookmarks on an empty field. The desktop suite checks visibility and tile precedence. |
| Your sites on a new tab | tabs | `home.tiles` | Verified | 100% | HomeTilesTests.cs and HomeTiles.WindowsTests.cs verify editing, ordering, duplicates, profile ownership, keyboard focus and icon persistence. |
| ⌘Z reopens a closed tab | tabs | `tabs.undoReopens` | Verified | 100% | TabCloseParityTests.cs and TabCloseParity.WindowsTests.cs cover close, folder, group and split undo precedence, grouped moves, Ctrl+Z in a page and independent Ctrl+Shift+T history. |
| The ⌃Tab switcher | tabs | `tabs.switcher` | Verified | 100% | The Ctrl+Tab grid has both release settings, a 150 ms delay and ten-card limit. TabSwitcherTests.cs and SpaceShortcutHintTests.cs check order, wraparound, release and cancellation. |
| ⌃Tab goes to a link opened behind | tabs | `tabs.switcherBehindFirst` | Verified | 100% | TabSwitcherTests.cs exercises both orders against the most recent tab and the newest link opened in the background. |
| The ⌃Tab switcher leaves out pinned tabs | tabs | `tabs.switcherLeavesOutPins` | Verified | 100% | TabSwitcherTests.cs checks sleeping and active pins, hidden split panes, private and grouped pages. The current row stays available. |
| Pins counted by Next Tab, Previous Tab and ⌘1–9 | tabs | `tabs.keysLeaveOutPins` | Verified | 100% | TabCloseParityTests.cs tests reading and saving legacy pin-count preferences and reaching an unloaded shared square. WindowsPinsSmoke.cs checks the numbered shortcuts. |
| ⌘1–9 always stay on the tab | tabs | `tabs.numberStays` | Verified | 100% | `WindowsPinsSmoke.cs` presses Ctrl+1 twice both with and without the option. |
| Load background tabs when you go to them | tabs | `tabs.lazy` | Verified | 100% | OpenedBehindNoticeTests.cs verifies deferred Ctrl-click and middle-click, activation, eager foreground and the default live background page. |
| Open sized pop-ups in small windows | tabs | `tabs.popupWindows` | Verified | 100% | WebsitePopupTests.cs verifies the default, opens a sized WebView2 popup in a separate window, turns the switch off in Tabs and verifies a subsequent request opens in a tab. |
| Sleep tabs you aren't using | tabs | `tabs.sleep` | Verified | 100% | SleepPaceTests.cs and SleepFrontTests.cs verify the setting, idle intervals, selective wake and foreground protection. |
| Sleep pages that save by themselves, like Google Docs | tabs | `tabs.sleep.selfSaving` | Verified | 100% | SleepPaceTests.cs checks autosaving site eligibility, opt-in and private exclusion. Other edited sites retain draft protection. |
| Tab titles and indicators | tabs | `tabs.marks` | Verified | 100% | TabsSettings.WindowsTests.cs checks the wide indicators panel, switch order, renderer-memory control, label changes for space shortcuts and filtered search. |
| Dim sleeping tabs | tabs | `tabs.sleep.dim` | Verified | 100% | TabBar.WindowsTests.cs checks mark and label opacity in the strip and column, including the blank tab exception and restoring normal contrast. |
| Dim pins not opened since launch | tabs | `tabs.sleep.dimWaitingPins` | Verified | 100% | PinLooksAwakeTests.cs and PinSleepAppearance.WindowsTests.cs exercise the default and opt-in appearance for waiting, suspended, reopened, shared and listed pins on WebView2. |
| Ring kept-awake tabs in their icon's colours | tabs | `tabs.keepAwakeRing` | Verified | 100% | PinSleepAppearance.WindowsTests.cs checks host exceptions, favicon and grey rings, row and tile geometry, shared pins, and active, sleeping, pill and top-strip exclusions. |
| Pinned squares in colour | tabs | `pins.colours` | Verified | 100% | IconBackdropTests.cs and IconBackdrop.WindowsTests.cs check actual replacement icons in live WebView2, inactive and shared pins, hover tint, light and dark plates, icon columns, listed pins and the top strip. |
| Show tab memory on hover | tabs | `tabs.memory` | Verified | 100% | SleepFrontTests.cs checks the live renderer reading and that hover leaves a suspended tab asleep. |
| Close tabs you leave alone | tabs | `tabs.close.after` | Verified | 100% | TabCloseTests.cs and the live archive exercise check time choices, grouped closure and exclusions. |
| Show tab numbers while ⌘ is held | tabs | `tabs.shortcuts` | Verified | 100% | SpaceShortcutHintTests.cs checks the WPF numbers, Shift suppression, reversed Space and Tab modifiers and Ctrl+9. TabShortcutHintTests.cs verifies group, split and pin policy. |
| Show group colour below the last tab | tabs | `tabs.groupColourBelow` | Verified | 100% | `WindowsTabsSmoke.cs` checks the four-pixel inset and the collapsed, uncolored, disabled and icons-only states. |
| Show GitHub pull request status on tabs | tabs | `tabs.pullRequestStatus` | Verified | 100% | PullRequestStatusTests.cs and PullRequestStatus.WindowsTests.cs check eligibility, four badges, opt-out cleanup, navigation and native row layout against intercepted GitHub fixtures. |
| Show the address on the tab you're on | tabs | `tabs.address` | Verified | 100% | AtRestTests.cs and AtRest.WindowsTests.cs cover the release default, subdomain, site, port, HTTP and look-alike warnings, hover and editing. FloatingAddressCommandTests.cs checks the separate site-only setting. |
| Clicks on and beside the tabs | tabs | `tabs.click` | Verified | 100% | TabsSettings.WindowsTests.cs tests the grouped click controls, the icons-only and address-line gates, search results for disabled options and top-strip renaming. |
| Copy selected tab addresses | tabs | `tabs.copySelectedAddresses` | Verified | 100% | CopyAddressTabTests.cs checks multiple addresses and fallback to the chosen tab. TabCommandsTests.cs checks foreground, background and peek targets. |
| Clicking the tab you're on keeps its name | tabs | `tabs.clickKeepsName` | Verified | 100% | TabCommandsTests.cs clicks and double-clicks a tab, edits the inline name and commits it with Enter. |
| Double click to rename | tabs | `tabs.clickRenames` | Verified | 100% | TabCommandsTests.cs clicks and double-clicks a tab, edits the inline name and commits it with Enter. |
| Double-click beside the tabs acts as the title bar | tabs | `tabs.doubleClickTitleBar` | Verified | 100% | ColumnDrag.WindowsTests.cs checks the empty column, horizontal tail, and title band for new tabs and native maximize requests. Windows handles the final positioning. |
| Clear keeps the tab you're on | tabs | `tabs.clearKeepsFront` | Verified | 100% | CloseTabsBelowTests.cs checks the foreground tab, split and selected sets on successive Clear actions. |
| Tidy tab titles | tabs | `tabs.tidy` | Verified | 100% | TidyTitlesTests.cs and TidyTitles.WindowsTests.cs verify local-only shortening, opt-in and opt-out, stale results, original page labels, private tabs and live WPF rows. |
| Same tabs in every window | tabs | `tabs.mirror` | Verified | 100% | TwinsTests.cs and Twins.WindowsTests.cs verify same-space windows share regular web tabs. Private tabs, unrelated spaces and profiles stay separate. |
| Move the page to the window you're using | tabs | `tabs.livePages` | Verified | 100% | Twins.WindowsTests.cs checks live DOM state, history, bring-here actions, close handoff, pinned pages and split-view isolation with real WebView2 controllers. |
| Tabs dragged out open in a window without pins | tabs | `tabs.outPinless` | Partial | 0% | Move to new window and Hide Pins work in both layouts. The desktop suite checks live page retention and per-window restore. Physical drag release needs verification. |
| Search with | browsing | `search.engine` | Verified | 100% | EngineSuggestTests.cs and Engine.generated.cs check eight provider templates, escaping and custom templates. ReturnTakesTopTests.cs runs a local custom search in WebView2. |
| Shift-Return searches with | browsing | `search.shift` | Verified | 100% | The x64 smoke test exercises the disabled setting and a custom Shift+Enter engine. The configured engine receives the literal encoded input. |
| Suggestions from your search engine | browsing | `search.suggest` | Verified | 100% | EngineSuggestTests.cs checks opt-in, private and sensitive input exclusions, site and keyword handling and provider responses. ReturnTakesTopTests.cs checks keyboard selection and deduplication on the desktop. |
| Return takes the top suggestion | browsing | `field.top` | Verified | 100% | ReturnTakesTopTests.cs checks selection and navigation with the preference on and off, explicit addresses, search-only results and arrow keys. |
| Site shortcuts | browsing | `search.keywords` | Verified | 100% | KeywordAddressTests.cs and SiteSearchTests.cs cover validation and ranking. Settings.cs supports adding, editing and removing shortcuts. ReturnTakesTopTests.cs exercises both direct and Tab-accepted keywords. |
| Open links from other apps in | browsing | `links.little` | Verified | 100% | LittleLinksDefaultTests.cs and LittleWindowFrameTests.cs verify existing and fresh defaults, external opening in a preview or a tab, Escape and Ctrl+O. WindowsRoutingSmoke.cs checks that routing wins. |
| Go to a tab that has the page | browsing | `links.little.tabs` | Verified | 100% | LittleWindowFrameTests.cs checks reuse in both preview and regular windows and a second preview with reuse off. |
| Reading mode follows light and dark | browsing | `reader.follows` | Verified | 100% | ReaderGuessTests.cs switches appearance with a live article open and checks the follow and manual modes. |
| The floating video | browsing | `float.style` | Partial | 0% | Both the Search window and Chromium picture-in-picture can be selected. The native Chromium presentation needs end-to-end testing. |
| Show YouTube’s Skip Ad in floating video | browsing | `float.youtubeSkipAd` | Partial | 0% | The option is exposed and the floating video can relay the site's control. Live YouTube behavior remains unverified. |
| Float the video on its own | browsing | `float.own` | Verified | 100% | FloatUnseenTests.cs exercises automatic video, tab changes, split views, returning across spaces and exclusion of grounded sites. |
| Minimize the floating video | browsing | `float.minimize` | Verified | 100% | FloatUnseenTests.cs verifies switching to a compact video window and restoring the original size. |
| Google Meet's own mini window | browsing | `meet.pip` | Partial | 0% | MeetPiPTests.cs checks origin and setting isolation. Search uses the existing live page for a call. A real meeting remains untested. |
| Auto-play | browsing | `media.click` | Partial | 0% | AutoplayChoiceTests.cs checks defaults, migration and site exceptions. HTML playback remains subject to WebView2 policy. |
| Space and arrow keys control videos | browsing | `video.keys` | Verified | 100% | VideoKeysTests.cs exercises Space, left and right on a real WebView2 player, preserves handled events and input focus, and checks switching on and off without reloading. |
| Full screen | browsing | `fullscreen.extras` | Verified | 100% | Browsing exposes in-window fullscreen, separate video and double Escape, with persisted mutually exclusive preferences covered by FullScreenEscapeTests.cs. |
| Full screen in this window | browsing | `fullscreen.inWindow` | Verified | 100% | InWindowFullScreenTests.cs exercises real HTML fullscreen within the original window and in a separate Windows window, the double-Escape timer, tab return and F11. The separate window is the Windows equivalent of the macOS desktop. |
| Keep browsing on a separate desktop | browsing | `fullscreen.keepsWindow` | Verified | 100% | InWindowFullScreenTests.cs exercises real HTML fullscreen within the original window and in a separate Windows window, the double-Escape timer, tab return and F11. The separate window is the Windows equivalent of the macOS desktop. |
| Press Esc twice to leave full screen | browsing | `fullscreen.escapeTwice` | Verified | 100% | InWindowFullScreenTests.cs exercises real HTML fullscreen within the original window and in a separate Windows window, the double-Escape timer, tab return and F11. The separate window is the Windows equivalent of the macOS desktop. |
| Translation language | browsing | `translate.target` | Verified | 100% | TranslateTests.cs verifies persisted target selection and system fallback. Translate.WindowsTests.cs exercises source and target decisions with a test translator. |
| Page zoom | browsing | `pageZoom` | Verified | 100% | PageZoomTests.cs, OwnPageZoomTests.cs and FrameZoomTests.cs cover the default, hostname matching, reset, private isolation, legacy settings and keyboard variants. |
| Capture pages | browsing | `pages.capture` | Verified | 100% | CapturePageTests.cs invokes and cancels the command, checks the selected element, dragged region, visible and whole page output, and verifies that capture clicks do not navigate. |
| Capture, Hide Elements, page scripts and Find | browsing | `pages.extras` | Verified | 100% | CapturePageTests.cs checks the Advanced group, release order, individual search results and navigation. UserScripts.WindowsTests.cs, CurtainTests.cs and FindStageTests.cs exercise the underlying controls. |
| Copy captures only | browsing | `pages.capture.copyOnly` | Verified | 100% | CapturePageTests.cs reads the in-memory bitmap and verifies that copy-only captures create no PNG files. CaptureGeometryTests.cs checks the default and output policy. |
| Move and resize with Hide Elements | browsing | `hiding.shapes` | Verified | 100% | CurtainTests.cs and HidePatternTests.cs exercise opt-in persistence, dragging, resizing, undo and restoration. |
| Run your own page scripts | browsing | `sites.scripts` | Verified | 100% | UserScriptsTests.cs and UserScripts.WindowsTests.cs exercise the default-off setting, script folders, live reload, content and page execution, unregistering and private exclusion. |
| Center matches when finding | browsing | `find.center` | Verified | 100% | FindStageTests.cs checks centering and horizontal scrolling in an isolated live document with case, word and form matches. |
| Your own style for a site | browsing | `sites.styles` | Verified | 100% | SiteStylesTests.cs and SiteStyles.WindowsTests.cs verify the setting, command, persistence and live CSS application and removal. |
| Pages at 120 Hz | browsing | `pages.120` | Partial | 0% | Never, On power and Always apply to tabs and side panels. Tests exercise a simulated high-refresh display and power changes. Physical 120 Hz output remains unverified. |
| Set Up Like Arc | spaces | `arc.setup` | Verified | 100% | LikeArcTests.cs and SettingsScrollKeptTests.cs cover all nine choices, preserving enabled alternatives, the searchable setup card and undo. |
| Bring Arc's spaces and pins over | spaces | `arc.import` | Partial | 0% | Native spaces, profile IDs, sidebar groups, route rules and current Arc and Zen import are present. |
| Spaces | spaces | `spaces` | Partial | 0% | Spaces can be enabled in Settings and are enabled by creating or importing spaces. The switch controls buttons, headings, number keys and link routes. Full window switching behavior remains. |
| More for spaces | spaces | `spaces.extras` | Verified | 100% | WindowsSpacesSmoke.cs exercises Advanced Spaces and live preference changes. LinkChooserPanelTests.cs checks the external-link prompt and the site and space choices. |
| ⌘1–⌘9 switch spaces | spaces | `spaces.commandNumbers` | Verified | 100% | `WindowsSpacesSmoke.cs` and `WindowsPinsSmoke.cs` exercise Ctrl and Ctrl+Alt numbers, swapped mappings and a persistent per-space override. |
| One button per space | spaces | `spaces.buttons` | Verified | 100% | WindowsSpacesSmoke.cs covers the sidebar, title, icon and strip placements, compact overflow, keyboard access, drag previews, reorder and cancellation. |
| Other spaces as dots | spaces | `spaces.dots` | Verified | 100% | `WindowsSpacesSmoke.cs` verifies an inactive space is a dot while the current space retains its icon. `SpaceButtonsDragTests.cs` checks dot spacing. |
| A + after the last space | spaces | `spaces.plus` | Verified | 100% | `WindowsSpacesSmoke.cs` toggles the new-space control. `SpaceButtonsDragTests.cs` covers the footer slot count. |
| Space name above the tabs | spaces | `spaces.heading` | Verified | 100% | `WindowsSpacesSmoke.cs` checks the current space above sidebar rows alongside its footer button. `Side.cs` omits it in icons-only and top modes. |
| Wrap spaces at the ends | spaces | `spaces.wrap` | Verified | 100% | SpaceButtonsEveryProfileTests.cs checks both ends of the list. TabRunWheelTests.cs verifies back and forward thumb-button events over a WPF tab strip with wrapping disabled and enabled. |
| Every space side by side | spaces | `spaces.spread` | Verified | 100% | SpacesSpreadTests.cs and SpacesSpread.WindowsTests.cs exercise the release preference keys, enabling the overview, all five native page targets, layout and fallback behavior. |
| Search's own pages beside the spaces | spaces | `spaces.spreadPages` | Verified | 100% | SpacesSpreadTests.cs and SpacesSpread.WindowsTests.cs exercise the release preference keys, enabling the overview, all five native page targets, layout and fallback behavior. |
| Profiles | spaces | `profiles` | Partial | 0% | Profiles can be created, opened, renamed and reordered. The routing fixture checks reordering and profile isolation. Deleting a profile with all its local data remains open. |
| Separate extensions by profile | spaces | `profiles.extensions` | Partial | 0% | Native spaces, profile IDs, sidebar groups, route rules and current Arc and Zen import are present. |
| Profiles in one window | spaces | `profiles.oneWindow` | Verified | 100% | OneWindowTests.cs and OneWindow.WindowsTests.cs confirm the opt-in switch, separate WebView2 profiles, live page retention and re-opening a group. |
| Send links to a space | spaces | `spaces.links` | Verified | 100% | Site rules precede other choices. WindowsRoutingSmoke.cs and RoutingVisuals.WindowsTests.cs verify inline entry, removal, missing destinations, subdomains and external fallback. |
| Ask which space for links from other apps | spaces | `links.ask` | Verified | 100% | The native chooser supports saved ordering, keyboard navigation, remembered choices, stale spaces and cancellation. The desktop suite checks interactions with page reuse and small windows. |
| Use the same tab across spaces | spaces | `pins.sameTab` | Verified | 100% | SharedPinsTests.cs and WindowsSpacesSmoke.cs verify live reuse, incompatible sign-ins, displaced and parked views, sleeping pages, navigation history, split geometry and restoration of the owner. |
| Pins keep their site | spaces | `pins.keep` | Verified | 100% | WindowsPinsSmoke.cs checks the keep-site setting across redirected navigation, close and session restoration, with both preference values. |
| Pinned rows | spaces | `pins.list` | Partial | 0% | `Side.cs` and `Pins.cs` provide listed rows, a divider, Clear and a reset icon. More pointer and multi-selection cases remain. |
| Listed pins as tiles | spaces | `pins.listedTiles` | Verified | 100% | `ListedPinsTilesTests.cs` and `WindowsPinsSmoke.cs` cover default, eligibility, uniform tile layout and settings discovery. |
| Preview pins on hover | spaces | `pins.preview` | Partial | 0% | PreviewCard.WindowsTests.cs checks enablement, cropping, preserved focus and click-through in native windows. Physical pointer timing remains. |
| Folders in pinned rows | spaces | `pins.folders` | Verified | 100% | Nested folders, drag targets, color and move commands, enabling and hiding are implemented. `PinFoldersTests.cs` and the desktop suite exercise the five-level hierarchy, filtering and folded presentation. |
| Clicks on pins | spaces | `pins.clicks` | Verified | 100% | SettingsParity.WindowsTests.cs exercises the release group and independent choices. WindowsPinsSmoke.cs checks web link handling, pinned page retention, redirects and scripted child windows. |
| Peek into folded folders and groups | spaces | `pins.folderPeek` | Partial | 0% | GroupPeekTests.cs and PreviewCard.WindowsTests.cs check direct child recency, scrolling and folded selection. Live folder pointer transitions remain. |
| Preview every tab on hover | spaces | `tabs.preview` | Partial | 0% | The setting extends previews to loose tabs and folded lists. PreviewCard.WindowsTests.cs checks the gates. Mixed-monitor pointer transitions remain. |
| Open pins stay under a folded folder | spaces | `pins.folderKeepsOpen` | Verified | 100% | `PinFoldersTests.cs` checks direct awake rows, nested rows and the active page. `Side.cs` consults WebView2 suspension when the option is enabled. |
| A slash on a pinned row away from its page | spaces | `pins.slash` | Verified | 100% | `PinSlashTests.cs` checks the default, equivalent URLs, changes to home and the row restriction. The desktop suite finds the setting and shows the slash. |
| ⌘-click on a pin opens a new tab | spaces | `pins.commandNewTab` | Verified | 100% | `PinCommandClickTests.cs` covers home and away behavior. `WindowsPinsSmoke.cs` verifies that the page moved out of the pin stays live. |
| Links from pinned tabs open in a new tab | spaces | `pins.linksNewTab` | Verified | 100% | PinLinkWayTests.cs and WindowsPinsSmoke.cs verify trusted links, redirect chains, new-tab precedence over Peek, same-page exceptions and scripted windows with openers. |
| A pinned row's cross deletes the pin | spaces | `pins.crossDeletes` | Verified | 100% | `PinRowCrossTests.cs` checks visibility, sleeping pairs and deletion with reopen. `Side.cs` maps the cross to deletion and the minus to releasing the page. |
| New tab in a floating field | spaces | `newtab.floating` | Verified | 100% | AddressLineLaunchTests.cs checks draft recovery and separate tab creation with Ctrl+T, Escape, Enter and Ctrl+Enter. PrivateWindowTests.cs checks private new tabs. |
| The ⌘T field | spaces | `field.extras` | Verified | 100% | SettingsParity.WindowsTests.cs exercises all five field controls and dependencies. AddressField.WindowsTests.cs and Welcome.WindowsTests.cs check the floating field, suggestion previews and placement. |
| The field in the middle of the window | spaces | `field.window` | Verified | 100% | FloatingAddressCommandTests.cs and the Windows tab smoke test check centering and clearance on both sides, including narrow windows. |
| A new tab's field higher up | spaces | `newtab.high` | Verified | 100% | AddressLineLaunchTests.cs checks the blank field at 24% of page height and the normal centered position after Escape. |
| Recent places in the new tab | spaces | `newtab.recent` | Verified | 100% | LibraryTests.cs and ReturnTakesTopTests.cs check the three-place limit, blank command, duplicate and private exclusions, recent selection and hiding the list. |
| Bookmarks after places you've been | spaces | `field.bookmarksAfter` | Verified | 100% | BookmarksAfterHistoryTests.cs and ReturnTakesTopTests.cs verify order, duplicate URLs and Settings search and persistence. |
| ⌘T finds your open tabs | spaces | `newtab.arc` | Verified | 100% | LibraryTests.cs and ReturnTakesTopTests.cs check prefix and word matching, separate tab and pin limits, switching in place, private isolation and Ctrl+Enter override. |
| Address bar commands | spaces | `commandbar` | Partial | 0% | AddressCommandTests.cs, AddressField.WindowsTests.cs and TabHistory.WindowsTests.cs cover state-aware actions, palette and ordinary results, history entries, aliases and draft restoration. Full third-party command coverage remains. |
| Show a note after updates | spaces | `news.note` | Verified | 100% | WhatsNew.WindowsTests.cs covers first launch, upgrades, repeat launches and the opt-out. The setting persists under whatsnew.note. |
| When Search opens | spaces | `start.fresh` | Verified | 100% | StartupModeTests.cs, FreshAgainTests.cs and WindowsTabsSmoke.cs check Settings discovery, the persisted picker, retained tabs, reopening and undo. |
| Shared sign-ins | spaces | `signins.manage` | Partial | 0% | Choose sites in Shared sign-ins. SharedSignIns.WindowsTests.cs and SharedSignInsSettings.WindowsTests.cs cover separate stores, propagation, sign-out, unsharing and profile isolation. Inactive stores and conflict handling remain. |
| Your passwords | passwords | `passwords.open` | Partial | 0% | Manage saved login for this site supports one Search login per profile and HTTPS origin. SignInSettings.WindowsTests.cs exercises real Windows-protected storage with synthetic data. An all-sites manager remains. |
| Offer to save passwords | passwords | `passwords.save` | Partial | 0% | Engine password saving, general autofill and browser-provided WebAuthn behavior are available. Search's custom UI and tests remain. |
| Fill in sign-ins | passwords | `passwords.fill` | Partial | 0% | Fill saved login targets a focused password field on a same-origin HTTPS sign-in form. PasswordProof.WindowsTests.cs covers field and origin changes. Multiple accounts and inline suggestions remain. |
| Ask for Touch ID before filling | passwords | `passwords.fill.prove` | Partial | 0% | Require Windows Hello to fill Search logins gates Search's manual fill on Windows 11. PasswordProofTests.cs and PasswordProof.WindowsTests.cs check denials, reuse and invalidation with injected proof. Live Hello validation remains. |
| Offer codes from Messages | passwords | `passwords.messages` | Partial | 0% | Offer codes from Messages enables Paste copied verification code for eligible HTTPS fields. MessageCodeTarget.WindowsTests.cs uses a synthetic clipboard. Copying from Phone Link is manual and direct OS suggestions remain. |
| Offer passkeys | passwords | `passkeys` | Partial | 0% | Engine password saving, general autofill and browser-provided WebAuthn behavior are available. Search's custom UI and tests remain. |
| Passwords from Apple's Passwords app | passwords | `passwords.apple` | macOS only | — | This setting controls an Apple-specific platform exclusion. |
| Suggest strong passwords | passwords | `passwords.generate` | Partial | 0% | Opt-in generation for eligible new password fields. WebView2 tests exercise the fill and origin checks. Native menu interaction and broader form variants remain. |
| Stay connected after Search quits | passwords | `passwords.apple.keep` | macOS only | — | This setting controls an Apple-specific platform exclusion. |
| Save passwords to Apple Passwords | passwords | `passwords.apple.save` | macOS only | — | This setting controls an Apple-specific platform exclusion. |
| Fill in your contact details | passwords | `contacts.fill` | Partial | 0% | Engine password saving, general autofill and browser-provided WebAuthn behavior are available. Search's custom UI and tests remain. |
| Cards and addresses saved in Search | passwords | `cards.fill` | Partial | 0% | Engine password saving, general autofill and browser-provided WebAuthn behavior are available. Search's custom UI and tests remain. |
| Block ads and trackers | privacy | `shield` | Partial | 0% | Built-in and custom rules, paused sites and live updates run in WebView2. The remaining media-specific blocking policies need coverage. |
| Stop trackers following you between sites | privacy | `sites.keep` | Verified | 100% | Tracking.Windows.cs requests Balanced protection by default, Strict when enabled and Strict for private tabs. SessionCookiesTests.cs verifies WebView2 profile levels and live changes. |
| Remove click trackers from links | privacy | `privacy.clickIDs` | Partial | 0% | ConsumerPrivacy.WindowsTests.cs and AddressTests.cs cover private and regular navigation, skipped requests and escaping. The Windows list is fixed and can differ from WebKit’s current list. |
| Tell sites not to sell or share your data | privacy | `privacy.gpc` | Partial | 0% | ConsumerPrivacy.WindowsTests.cs checks Sec-GPC on frames, workers, downloads and retries. The tested WebView2 worker navigator still lacks the JavaScript signal. |
| Try HTTPS first, and notice Wi-Fi sign-ins | privacy | `privacy.httpsFirst` | Verified | 100% | ConsumerPrivacy.WindowsTests.cs covers local and explicit schemes. The optional alias fixture exercised a real HTTPS upgrade and HTTP fallback, plus preservation of explicit HTTPS errors. |
| Let sites ask to send notifications | privacy | `notifications.ask` | Verified | 100% | WebsitePopupTests.cs checks the enabled default, cancels the notification card and switches it off through Privacy. Further questions are denied without saving a site grant. |
| Let sites ask to read a MIDI keyboard | privacy | `sites.midi` | Verified | 100% | Off by default. WebMIDI.WindowsTests.cs checks user activation, denial, private tabs, gesture-approved input, SysEx refusal and revocation with a simulated device. |
| Camera, microphone, location and notifications | privacy | `privacy.forget` | Verified | 100% | CaptureChoices.cs lists saved decisions and supports individual reset. PrivacyPermissionListTests.cs resets location on a nonstandard port and checks the camera, location and notification entries at other origins remain. |
| History | privacy | `clear.history` | Verified | 100% | HistoryScopeTests.cs, HistoryCache.WindowsTests.cs and HistoryRefresh.WindowsTests.cs verify independent sign-ins, migration, shared scopes, All Spaces, archive and recent entry cleanup. |
| Cookies and sign-ins | privacy | `clear.cookies` | Verified | 100% | SessionCookiesTests.cs verifies that clearing the current profile removes its cookies, retains local storage and leaves other profiles untouched. The full site data action is also available. |
| Cache | privacy | `clear.cache` | Verified | 100% | HistoryCache.WindowsTests.cs verifies HTTP cache and CacheStorage eviction, service worker registration, cookies, site data and isolation across profiles. |
| Single-key navigation | keyboard | `keys.singleNavigation` | Verified | 100% | ModernKeysTests.cs and TabLinksTests.cs exercise J, K, D, V, slash and Space, modifiers, repeat suppression, editing and live enablement. |
| Peek at a link | keyboard | `links.peek` | Verified | 100% | OptionClickSplitTests.cs checks Shift-click on a real WebView2 link. PeekStackTests.cs exercises focused navigation, returning and keeping the page. |
| Peek and Split View | keyboard | `peek.split` | Verified | 100% | SettingsParity.WindowsTests.cs verifies the grouped Peek and Split View controls and their dependencies. PeekCards.WindowsTests.cs checks promotion, preserving the page and the full split fallback. |
| Peek stays with its tab | keyboard | `links.peek.stays` | Verified | 100% | PeekStackTests.cs verifies closing by default, parking a muted stack with the option enabled, restoring nested pages and preserving live state. |
| Mission Control for peeks | keyboard | `links.peek.mission` | Verified | 100% | PeekCards.WindowsTests.cs checks the gated overview, ordering, activation with page state, dismissal and closing every card. |
| ⌥-click a link opens it in Split View | keyboard | `links.optionSplit` | Verified | 100% | OptionClickSplitTests.cs verifies native Alt-click into Split View and modifier precedence for regular, background and peek links. |
| Controls over a page in Split View | keyboard | `split.controls` | Verified | 100% | SplitControlsTests.cs checks the per-pane hover actions, end positions and dismissal. |
| Drop a tab onto another to split them | keyboard | `tabs.dropOnto` | Partial | 0% | Keyboard & Mouse enables tab drop zones. SplitLayoutTests.cs checks drop sides and eligibility. Physical drag timing remains. |
| Splits side by side in the column | keyboard | `tabs.splitRow` | Partial | 0% | Keyboard & Mouse controls the shared row. SplitControlsTests.cs checks close controls and order. Specialized pin presentation remains. |
| Mouse and key habits | keyboard | `mouse.habits` | Partial | 0% | Live keyboard preferences, Tab focus, middle-button scrolling, wheel smoothing and thumb buttons are implemented. Physical multi-device and gesture coverage remains. |
| Backspace goes back | keyboard | `keys.backspaceBack` | Verified | 100% | TabLinksTests.cs and SettingsParity.WindowsTests.cs exercise the live Backspace and Shift+Backspace setting, navigation, editable controls and page cancellation. |
| Tab highlights each item on a page | keyboard | `keys.tabLinks` | Verified | 100% | TabLinksTests.cs verifies forward and reverse Tab traversal on live links and controls, including switching the preference. |
| Escape stops a page that is loading | keyboard | `keys.escapeStops` | Verified | 100% | `WindowsTabsSmoke.cs` verifies both Escape policies with an in-flight WebView2 request. |
| Keep media keys on a paused tab | keyboard | `media.keepKeys` | Partial | 0% | MediaKeysKeeperTests.cs checks expiry and the paused-tab preference. VideoKeysTests.cs exercises real HTML media. Live transport priority needs a hardware test. |
| Trackpad taps on back and forward swipes | keyboard | `swipe.taps` | Partial | 0% | Swipe.Windows.cs integrates Windows 11 precision touchpad haptics. Input context creation was verified, physical taps were not. |
| Scroll with the middle button | keyboard | `autoscroll` | Verified | 100% | AutoScroll.generated.cs uses the Swift release script. TabLinksTests.cs exercises disabled and enabled middle-click, pointer movement and cancellation. |
| Smooth scrolling with a mouse wheel | keyboard | `wheel.smooth` | Verified | 100% | WheelGlideTests.cs checks line scaling, the spring response and reduced motion. TabLinksTests.cs checks WebView2 movement, stopping and disposal. |
| Zoom with ⌘ and the mouse wheel | keyboard | `wheel.zoom` | Verified | 100% | WheelZoomTests.generated.cs and WindowsSmoke.cs verify Ctrl-wheel notch scaling, disabled behavior and modifier exclusions on a live page. |
| In the right-click menu | keyboard | `bookmarks.fromMenu` | Verified | 100% | BookmarkNativeMenu.WindowsTests.cs and BookmarksBarMenuTests.cs exercise bookmarks, selected URLs and the other-browser menu, including private exclusions. The destination handoff is intercepted in tests. |
| Hold a swipe to pick from history | keyboard | `swipe.history` | Partial | 0% | Swipe.WindowsTests.cs exercises the native history chooser and real WebView2 navigation. Physical hold recognition still needs a precision touchpad. |
| Open the address field from any app | keyboard | `launcher.on` | Verified | 100% | LauncherTests.cs checks opt-in defaults, real Windows key registration and the separate launcher window, second-press toggle, drafts and selections. |
| Key | keyboard | `launcher.key` | Verified | 100% | HotKey.cs and LauncherTests.cs check the suggested gesture, invalid and reserved combinations, Windows modifier mapping and clearing the saved key. |
| Also with Search in front | keyboard | `launcher.inSearch` | Verified | 100% | LauncherTests.cs checks the foreground policy on and off, saved choice and opening above an active WebView2 window. |
| Open in a small window | keyboard | `launcher.little` | Verified | 100% | LauncherTests.cs uses the option with Search in front and opens a loopback page in its own preview. |
| Updates | about | `updates.version` | Partial | 0% | Mapped native settings or commands. The Windows launcher, diagnostics, and update parity are separate work. |
| Install updates on its own | about | `updates.auto` | Partial | 0% | About surfaces controls when the package provider supports them. Simulated providers pass. Live signed package delivery remains untested. |
| Show when an update is ready | about | `updates.notice` | Partial | 0% | About surfaces controls when the package provider supports them. Simulated providers pass. Live signed package delivery remains untested. |
| Found something wrong? | about | `about.feedback` | Verified | 100% | WebmailRoutingTests.cs checks the feedback draft from Ctrl+Shift+F. The email handler leaves sending to the user. |
| What's new | about | `about.notes` | Verified | 100% | About opens the release notes in Settings and marks them read. WhatsNew.WindowsTests.cs exercises the panel. |
| News by email | about | `news.updates` | Verified | 100% | OptIn.WindowsTests.cs and OptInTests.cs exercise the two About rows, explicit submission and saving flags on success using a fake endpoint. No live subscription was made. |
| Search for iPhone beta | about | `news.iphone` | Verified | 100% | OptIn.WindowsTests.cs and OptInTests.cs exercise the two About rows, explicit submission and saving flags on success using a fake endpoint. No live subscription was made. |
| Developer Tools | about | `devtools` | Partial | 0% | F12 opens Chromium DevTools. Search includes Web Inspector, Device Toolbar and local Lighthouse checks. Full and Recorder remain. |
| Developer Mode for local sites | about | `developer.local` | Verified | 100% | DevModeTests.cs and DevMode.WindowsTests.cs verify automatic selection, local hosts, per-site exceptions, cache reload, private choices and the site card. |
| Let a script drive Search | about | `bench` | Partial | 0% | About accepts approved plans in an isolated WebView2 profile. LocalAutomation.WindowsTests.cs covers fixture navigation, cancellation and validation. Full bench support remains. |
| Let coding agents use Search | about | `agents` | Partial | 0% | Let coding agents use Search enables a session-only MCP bridge. AgentBridge.WindowsTests.cs and AgentBanner.WindowsTests.cs exercise a real stdio client, approval, isolation and Stop. One local client at a time, without remembered trust. |
| Correct spelling as you type | browsing | `autocorrect` | Partial | 0% | Typing.WindowsTests.cs covers restoring site preferences, dynamic forms and frames. Real keyboard correction depends on Windows. |
| Show inline predictions | browsing | `inlinePredictions` | Partial | 0% | Browsing opens Windows typing settings. Per-browser prediction and hardware keyboard behavior remain unverified. |
| Split View | appearance | `note.split` | Verified | 100% | SettingsParity.WindowsTests.cs checks the search-only Split View note. SplitControlsTests.cs, SplitResize.WindowsTests.cs and SplitUndoTests.cs exercise the associated split behavior. |
| Tab groups | tabs | `note.groups` | Verified | 100% | SettingsParity.WindowsTests.cs verifies the search-only help for Group tab. The tab menu and group tests cover creating a group and moving tabs. |
| Websites in the side panel | browsing | `note.panel` | Verified | 100% | Searching Settings explains the Side Panel menu, tab action and saved sites. SidePanel.WindowsTests.cs exercises these actions. |
| Translate pages on this Mac | browsing | `note.translate` | Verified | 100% | Settings search explains the page context menu and the local language model requirement. Translate.WindowsTests.cs exercises the associated action. |
| Where an extension runs | extensions | `extensions.sites` | Partial | 0% | Site access and compatibility shows requested access, current-page matches and exclusions. WebView2 supports profile-wide disable and re-enable. Individual site grants remain. |
| From Safari apps | extensions | `extensions.safariApps` | macOS only | — | This setting controls an Apple-specific platform exclusion. |
| Keep selected sites awake | tabs | `note.awake` | Verified | 100% | KeepAwakeTests.cs and SleepFrontTests.cs verify per-host choices, privacy and respecting the setting during manual sleep. |
| Search a site from the address field | browsing | `note.sitesearch` | Verified | 100% | SiteSearchTests.cs checks generated aliases, past searches and constrained description discovery. ReturnTakesTopTests.cs uses Tab, Escape, keywords and Enter with the WPF address field. |
| A space's colour or gradient | spaces | `note.spaceGradient` | Verified | 100% | `WindowsSpacesSmoke.cs` opens the picker through Spaces & Pins and verifies preset, direction, strength, grain and rollback. |
| Pins in every space | spaces | `note.sharedpins` | Verified | 100% | WindowsSpacesSmoke.cs checks live sharing across windows, profile separation and removal. SettingsParity.WindowsTests.cs checks the matching search-only note. |
| A pin's number again goes back | spaces | `note.pinback` | Verified | 100% | PinNumberBackTests.cs checks repeated pin shortcuts, opt-out and unpinned tabs. SettingsParity.WindowsTests.cs finds the help by key in the separate notes card. |
| Keys in the tab switcher | keyboard | `note.switcher` | Verified | 100% | SwitcherVisuals.WindowsTests.cs and the shortcut fixture exercise Ctrl+W, Ctrl+R, Ctrl+M and Ctrl+O including live handoff from a small window. |
| Show where links go | browsing | `note.links` | Verified | 100% | The searchable Browsing note accompanies StatusLine.cs. A desktop test hovers and leaves an actual link in WebView2 and checks the card. |
| Flick the floating video to a corner | browsing | `note.flick` | Partial | 0% | Floating video supports a corner gesture. Geometry is tested, physical touchpad input remains. |

## Swift file inventory

| Swift file | Status | Parity | Windows implementation or evidence |
| --- | --- | --- | --- |
| [Icon/icon.swift](Icon/icon.swift) | Partial | 0% | The Windows `.ico` uses the Search mark from the released source. Native icon packaging and resource loading are exercised by the desktop app. |
| [Installer/background.swift](Installer/background.swift) | Open | 0% | — |
| [Package.swift](Package.swift) | Partial | 0% | `Search.Windows.sln` builds the app, core, and C# tests. The Swift developer plugin targets still need coverage. |
| [Prototype/translate-bench.swift](Prototype/translate-bench.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DevToolsScripts.swift](Sources/DevToolsFull/DevToolsScripts.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperApplication.swift](Sources/DevToolsFull/DeveloperApplication.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperApplicationEditors.swift](Sources/DevToolsFull/DeveloperApplicationEditors.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperApplicationFrames.swift](Sources/DevToolsFull/DeveloperApplicationFrames.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperApplicationManifest.swift](Sources/DevToolsFull/DeveloperApplicationManifest.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperApplicationMore.swift](Sources/DevToolsFull/DeveloperApplicationMore.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperApplicationMoreViews.swift](Sources/DevToolsFull/DeveloperApplicationMoreViews.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperApplicationScript.swift](Sources/DevToolsFull/DeveloperApplicationScript.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperApplicationTable.swift](Sources/DevToolsFull/DeveloperApplicationTable.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperApplicationTree.swift](Sources/DevToolsFull/DeveloperApplicationTree.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperApplicationView.swift](Sources/DevToolsFull/DeveloperApplicationView.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperCSSOverview.swift](Sources/DevToolsFull/DeveloperCSSOverview.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperCSSOverviewModel.swift](Sources/DevToolsFull/DeveloperCSSOverviewModel.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperCSSOverviewView.swift](Sources/DevToolsFull/DeveloperCSSOverviewView.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperChrome.swift](Sources/DevToolsFull/DeveloperChrome.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperColorContrast.swift](Sources/DevToolsFull/DeveloperColorContrast.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperCommandMenu.swift](Sources/DevToolsFull/DeveloperCommandMenu.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperCompactScrollers.swift](Sources/DevToolsFull/DeveloperCompactScrollers.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperConsoleFormatters.swift](Sources/DevToolsFull/DeveloperConsoleFormatters.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperConsoleFormattersView.swift](Sources/DevToolsFull/DeveloperConsoleFormattersView.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperConsoleFunctionDefinition.swift](Sources/DevToolsFull/DeveloperConsoleFunctionDefinition.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperConsoleLogic.swift](Sources/DevToolsFull/DeveloperConsoleLogic.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperConsoleObjects.swift](Sources/DevToolsFull/DeveloperConsoleObjects.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperConsoleScript.swift](Sources/DevToolsFull/DeveloperConsoleScript.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperConsoleSettings.swift](Sources/DevToolsFull/DeveloperConsoleSettings.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperConsoleStyledCopy.swift](Sources/DevToolsFull/DeveloperConsoleStyledCopy.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperConsoleSyntax.swift](Sources/DevToolsFull/DeveloperConsoleSyntax.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperConsoleView.swift](Sources/DevToolsFull/DeveloperConsoleView.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperControls.swift](Sources/DevToolsFull/DeveloperControls.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperCookieRules.swift](Sources/DevToolsFull/DeveloperCookieRules.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperCoverage.swift](Sources/DevToolsFull/DeveloperCoverage.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperCoverageView.swift](Sources/DevToolsFull/DeveloperCoverageView.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperDOMTreeModel.swift](Sources/DevToolsFull/DeveloperDOMTreeModel.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperDebugger.swift](Sources/DevToolsFull/DeveloperDebugger.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperDebuggerSidebar.swift](Sources/DevToolsFull/DeveloperDebuggerSidebar.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperDrawer.swift](Sources/DevToolsFull/DeveloperDrawer.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperElementsAccessibilityTree.swift](Sources/DevToolsFull/DeveloperElementsAccessibilityTree.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperElementsAdoptedSheets.swift](Sources/DevToolsFull/DeveloperElementsAdoptedSheets.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperElementsAutomation.swift](Sources/DevToolsFull/DeveloperElementsAutomation.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperElementsBridgeScript.swift](Sources/DevToolsFull/DeveloperElementsBridgeScript.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperElementsEditing.swift](Sources/DevToolsFull/DeveloperElementsEditing.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperElementsListeners.swift](Sources/DevToolsFull/DeveloperElementsListeners.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperElementsSettings.swift](Sources/DevToolsFull/DeveloperElementsSettings.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperElementsSidebar.swift](Sources/DevToolsFull/DeveloperElementsSidebar.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperElementsView.swift](Sources/DevToolsFull/DeveloperElementsView.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperFilmstrip.swift](Sources/DevToolsFull/DeveloperFilmstrip.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperFlameChartNavigation.swift](Sources/DevToolsFull/DeveloperFlameChartNavigation.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperFontEditor.swift](Sources/DevToolsFull/DeveloperFontEditor.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperGlobalListeners.swift](Sources/DevToolsFull/DeveloperGlobalListeners.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperHeaderOverrides.swift](Sources/DevToolsFull/DeveloperHeaderOverrides.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperHeaderOverridesEditor.swift](Sources/DevToolsFull/DeveloperHeaderOverridesEditor.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperImageNaturalSize.swift](Sources/DevToolsFull/DeveloperImageNaturalSize.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperInactiveCSS.swift](Sources/DevToolsFull/DeveloperInactiveCSS.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperInspectCommon.swift](Sources/DevToolsFull/DeveloperInspectCommon.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperInspectorLink.swift](Sources/DevToolsFull/DeveloperInspectorLink.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperIssues.swift](Sources/DevToolsFull/DeveloperIssues.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperIssuesIsolation.swift](Sources/DevToolsFull/DeveloperIssuesIsolation.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperIssuesModel.swift](Sources/DevToolsFull/DeveloperIssuesModel.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperIssuesView.swift](Sources/DevToolsFull/DeveloperIssuesView.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperJSON.swift](Sources/DevToolsFull/DeveloperJSON.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperLiveMetrics.swift](Sources/DevToolsFull/DeveloperLiveMetrics.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperMemory.swift](Sources/DevToolsFull/DeveloperMemory.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperMemoryDetached.swift](Sources/DevToolsFull/DeveloperMemoryDetached.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperMemoryFiles.swift](Sources/DevToolsFull/DeveloperMemoryFiles.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperMemoryFilters.swift](Sources/DevToolsFull/DeveloperMemoryFilters.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperMemoryStatistics.swift](Sources/DevToolsFull/DeveloperMemoryStatistics.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperMemoryView.swift](Sources/DevToolsFull/DeveloperMemoryView.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperNetworkBinary.swift](Sources/DevToolsFull/DeveloperNetworkBinary.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperNetworkBridgeScript.swift](Sources/DevToolsFull/DeveloperNetworkBridgeScript.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperNetworkColumns.swift](Sources/DevToolsFull/DeveloperNetworkColumns.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperNetworkCookies.swift](Sources/DevToolsFull/DeveloperNetworkCookies.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperNetworkDetails.swift](Sources/DevToolsFull/DeveloperNetworkDetails.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperNetworkFilmstrip.swift](Sources/DevToolsFull/DeveloperNetworkFilmstrip.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperNetworkFilter.swift](Sources/DevToolsFull/DeveloperNetworkFilter.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperNetworkFormats.swift](Sources/DevToolsFull/DeveloperNetworkFormats.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperNetworkFrameGroups.swift](Sources/DevToolsFull/DeveloperNetworkFrameGroups.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperNetworkJSON.swift](Sources/DevToolsFull/DeveloperNetworkJSON.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperNetworkList.swift](Sources/DevToolsFull/DeveloperNetworkList.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperNetworkMediaPreview.swift](Sources/DevToolsFull/DeveloperNetworkMediaPreview.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperNetworkOverviewWindow.swift](Sources/DevToolsFull/DeveloperNetworkOverviewWindow.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperNetworkPanes.swift](Sources/DevToolsFull/DeveloperNetworkPanes.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperNetworkResponseView.swift](Sources/DevToolsFull/DeveloperNetworkResponseView.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperNetworkRowsCache.swift](Sources/DevToolsFull/DeveloperNetworkRowsCache.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperNetworkTiming.swift](Sources/DevToolsFull/DeveloperNetworkTiming.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperNetworkTimingPhases.swift](Sources/DevToolsFull/DeveloperNetworkTimingPhases.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperNetworkToolbar.swift](Sources/DevToolsFull/DeveloperNetworkToolbar.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperNetworkTools.swift](Sources/DevToolsFull/DeveloperNetworkTools.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperNetworkTypeColors.swift](Sources/DevToolsFull/DeveloperNetworkTypeColors.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperNetworkView.swift](Sources/DevToolsFull/DeveloperNetworkView.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperPerformance.swift](Sources/DevToolsFull/DeveloperPerformance.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperPerformanceAutomation.swift](Sources/DevToolsFull/DeveloperPerformanceAutomation.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperPerformanceBreadcrumbs.swift](Sources/DevToolsFull/DeveloperPerformanceBreadcrumbs.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperPerformanceCPU.swift](Sources/DevToolsFull/DeveloperPerformanceCPU.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperPerformanceExtensions.swift](Sources/DevToolsFull/DeveloperPerformanceExtensions.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperPerformanceFind.swift](Sources/DevToolsFull/DeveloperPerformanceFind.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperPerformanceGrouping.swift](Sources/DevToolsFull/DeveloperPerformanceGrouping.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperPerformanceHides.swift](Sources/DevToolsFull/DeveloperPerformanceHides.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperPerformanceHistoryMenu.swift](Sources/DevToolsFull/DeveloperPerformanceHistoryMenu.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperPerformanceInsights.swift](Sources/DevToolsFull/DeveloperPerformanceInsights.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperPerformanceInsightsDelivery.swift](Sources/DevToolsFull/DeveloperPerformanceInsightsDelivery.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperPerformanceInsightsPage.swift](Sources/DevToolsFull/DeveloperPerformanceInsightsPage.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperPerformanceScreenshots.swift](Sources/DevToolsFull/DeveloperPerformanceScreenshots.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperPerformanceScript.swift](Sources/DevToolsFull/DeveloperPerformanceScript.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperPerformanceSidebar.swift](Sources/DevToolsFull/DeveloperPerformanceSidebar.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperPerformanceThirdParties.swift](Sources/DevToolsFull/DeveloperPerformanceThirdParties.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperPerformanceTrace.swift](Sources/DevToolsFull/DeveloperPerformanceTrace.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperPerformanceTracks.swift](Sources/DevToolsFull/DeveloperPerformanceTracks.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperPerformanceView.swift](Sources/DevToolsFull/DeveloperPerformanceView.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperQuickSource.swift](Sources/DevToolsFull/DeveloperQuickSource.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperResources.swift](Sources/DevToolsFull/DeveloperResources.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperResourcesView.swift](Sources/DevToolsFull/DeveloperResourcesView.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperScreenshots.swift](Sources/DevToolsFull/DeveloperScreenshots.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperScriptProfile.swift](Sources/DevToolsFull/DeveloperScriptProfile.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperServiceWorkers.swift](Sources/DevToolsFull/DeveloperServiceWorkers.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperServiceWorkersView.swift](Sources/DevToolsFull/DeveloperServiceWorkersView.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperSessionModels.swift](Sources/DevToolsFull/DeveloperSessionModels.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperSettingsView.swift](Sources/DevToolsFull/DeveloperSettingsView.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperSheet.swift](Sources/DevToolsFull/DeveloperSheet.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperShortcutBindings.swift](Sources/DevToolsFull/DeveloperShortcutBindings.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperSlider.swift](Sources/DevToolsFull/DeveloperSlider.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperSourceLinks.swift](Sources/DevToolsFull/DeveloperSourceLinks.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperSourceMaps.swift](Sources/DevToolsFull/DeveloperSourceMaps.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperSourcesEditing.swift](Sources/DevToolsFull/DeveloperSourcesEditing.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperSourcesFolding.swift](Sources/DevToolsFull/DeveloperSourcesFolding.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperSourcesFormatting.swift](Sources/DevToolsFull/DeveloperSourcesFormatting.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperSourcesGrouping.swift](Sources/DevToolsFull/DeveloperSourcesGrouping.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperSourcesHighlighting.swift](Sources/DevToolsFull/DeveloperSourcesHighlighting.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperSourcesHover.swift](Sources/DevToolsFull/DeveloperSourcesHover.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperSourcesInlineValues.swift](Sources/DevToolsFull/DeveloperSourcesInlineValues.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperSourcesNavigator.swift](Sources/DevToolsFull/DeveloperSourcesNavigator.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperSourcesOverrides.swift](Sources/DevToolsFull/DeveloperSourcesOverrides.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperSourcesPreferences.swift](Sources/DevToolsFull/DeveloperSourcesPreferences.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperSourcesQuickOpen.swift](Sources/DevToolsFull/DeveloperSourcesQuickOpen.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperSourcesSearch.swift](Sources/DevToolsFull/DeveloperSourcesSearch.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperSourcesTabs.swift](Sources/DevToolsFull/DeveloperSourcesTabs.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperSourcesView.swift](Sources/DevToolsFull/DeveloperSourcesView.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperSourcesWorkspace.swift](Sources/DevToolsFull/DeveloperSourcesWorkspace.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperStorageValuePreview.swift](Sources/DevToolsFull/DeveloperStorageValuePreview.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperStyleAngle.swift](Sources/DevToolsFull/DeveloperStyleAngle.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperStyleChains.swift](Sources/DevToolsFull/DeveloperStyleChains.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperStyleEditors.swift](Sources/DevToolsFull/DeveloperStyleEditors.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperStyleSpecificity.swift](Sources/DevToolsFull/DeveloperStyleSpecificity.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperStylesEditing.swift](Sources/DevToolsFull/DeveloperStylesEditing.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperTabBar.swift](Sources/DevToolsFull/DeveloperTabBar.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperTools.swift](Sources/DevToolsFull/DeveloperTools.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperToolsBridgeScript.swift](Sources/DevToolsFull/DeveloperToolsBridgeScript.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperToolsDock.swift](Sources/DevToolsFull/DeveloperToolsDock.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperToolsKeys.swift](Sources/DevToolsFull/DeveloperToolsKeys.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperToolsSessionTypes.swift](Sources/DevToolsFull/DeveloperToolsSessionTypes.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperToolsShell.swift](Sources/DevToolsFull/DeveloperToolsShell.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperToolsTheme.swift](Sources/DevToolsFull/DeveloperToolsTheme.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperToolsView.swift](Sources/DevToolsFull/DeveloperToolsView.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperToolsWindow.swift](Sources/DevToolsFull/DeveloperToolsWindow.swift) | Open | 0% | — |
| [Sources/DevToolsFull/DeveloperWorkers.swift](Sources/DevToolsFull/DeveloperWorkers.swift) | Open | 0% | — |
| [Sources/DevToolsFull/FullAutomation.swift](Sources/DevToolsFull/FullAutomation.swift) | Open | 0% | — |
| [Sources/DevToolsFull/FullPlugin.swift](Sources/DevToolsFull/FullPlugin.swift) | Open | 0% | — |
| [Sources/DevToolsFull/Shims.swift](Sources/DevToolsFull/Shims.swift) | Open | 0% | — |
| [Sources/DevToolsFull/SourceCarets.swift](Sources/DevToolsFull/SourceCarets.swift) | Open | 0% | — |
| [Sources/DevToolsLite/Plugin.swift](Sources/DevToolsLite/Plugin.swift) | Partial | 0% | DeveloperLite.Windows.cs integrates Device Toolbar and local Lighthouse checks with the Search menu. Recorder remains. |
| [Sources/DevToolsShared/DevToolsDock.swift](Sources/DevToolsShared/DevToolsDock.swift) | Open | 0% | — |
| [Sources/DevToolsShared/DeviceToolbar.swift](Sources/DevToolsShared/DeviceToolbar.swift) | Partial | 0% | DeviceToolbar.cs and DeveloperLite.Windows.cs provide presets, custom sizes, DPR, rotation, touch and rendering controls. The desktop suite checks real responsive layout. Full panel interactions remain. |
| [Sources/DevToolsShared/Lighthouse.swift](Sources/DevToolsShared/Lighthouse.swift) | Partial | 0% | Lighthouse.cs and LighthouseScripts.cs produce per-tab local reports in an isolated WebView2 context. The tests cover four categories. Complete Lighthouse audits and scoring parity remain. |
| [Sources/DevToolsShared/LighthouseRun.swift](Sources/DevToolsShared/LighthouseRun.swift) | Partial | 0% | Lighthouse.cs and LighthouseScripts.cs produce per-tab local reports in an isolated WebView2 context. The tests cover four categories. Complete Lighthouse audits and scoring parity remain. |
| [Sources/DevToolsShared/LighthouseScripts.swift](Sources/DevToolsShared/LighthouseScripts.swift) | Partial | 0% | Lighthouse.cs and LighthouseScripts.cs produce per-tab local reports in an isolated WebView2 context. The tests cover four categories. Complete Lighthouse audits and scoring parity remain. |
| [Sources/DevToolsShared/PageObserver.swift](Sources/DevToolsShared/PageObserver.swift) | Open | 0% | — |
| [Sources/DevToolsShared/Recorder.swift](Sources/DevToolsShared/Recorder.swift) | Open | 0% | — |
| [Sources/DevToolsShared/Session.swift](Sources/DevToolsShared/Session.swift) | Open | 0% | — |
| [Sources/DevToolsShared/SpeedIndex.swift](Sources/DevToolsShared/SpeedIndex.swift) | Open | 0% | — |
| [Sources/Search/AI.swift](Sources/Search/AI.swift) | Open | 0% | — |
| [Sources/Search/AIAssist.swift](Sources/Search/AIAssist.swift) | Open | 0% | — |
| [Sources/Search/AIClient.swift](Sources/Search/AIClient.swift) | Open | 0% | — |
| [Sources/Search/AIEngine.swift](Sources/Search/AIEngine.swift) | Open | 0% | — |
| [Sources/Search/AIPage.swift](Sources/Search/AIPage.swift) | Open | 0% | — |
| [Sources/Search/AISignIn.swift](Sources/Search/AISignIn.swift) | Open | 0% | — |
| [Sources/Search/About.swift](Sources/Search/About.swift) | Partial | 0% | About includes release notes, optional sign-ups and a pre-addressed feedback draft. The signed update path remains. |
| [Sources/Search/Accounts.swift](Sources/Search/Accounts.swift) | Open | 0% | — |
| [Sources/Search/AdWalls.swift](Sources/Search/AdWalls.swift) | Open | 0% | — |
| [Sources/Search/Address.swift](Sources/Search/Address.swift) | Partial | 0% | Address.cs parses Windows paths at submission, routes other-app schemes through Windows and handles Unicode display and copying. WebView2 navigation still restricts data: and about: pages. |
| [Sources/Search/AddressCommands.swift](Sources/Search/AddressCommands.swift) | Partial | 0% | AddressCommands.generated.cs extracts the release Return words, menu keywords and page requirements. Omnibox.cs ranks enabled actions, Settings pages and installed extension buttons. Full menu availability and dynamic extension actions remain. |
| [Sources/Search/AddressLine.swift](Sources/Search/AddressLine.swift) | Partial | 0% | AddressLauncher.Windows.cs and launcher fixtures exercise compact layout, Arc pills, host truncation and inline actions. Physical pointer and mixed-DPI checks remain. |
| [Sources/Search/AgentBanner.swift](Sources/Search/AgentBanner.swift) | Partial | 0% | AgentBanner.cs shows the destination, exact text preview and Stop in a dedicated WPF window. Per-tab dots and an embedded sidebar banner remain. |
| [Sources/Search/AgentControl.swift](Sources/Search/AgentControl.swift) | Partial | 0% | AgentControl.cs and AgentControl.Windows.cs provide a local MCP stdio bridge for open, read, back, forward and stop. A single client uses an isolated window. Multi-agent orchestration and the complete tool set remain. |
| [Sources/Search/AgentTrust.swift](Sources/Search/AgentTrust.swift) | Open | 0% | — |
| [Sources/Search/App.swift](Sources/Search/App.swift) | Partial | 0% | Native WPF windows and tray in `App.cs`, `Browser.cs`, and `Lights.cs`. Window policy and restoration variants remain. |
| [Sources/Search/AppSites.swift](Sources/Search/AppSites.swift) | Open | 0% | — |
| [Sources/Search/AppleKeeper.swift](Sources/Search/AppleKeeper.swift) | macOS only | — | Apple-specific appearance, account, device or Safari integration. |
| [Sources/Search/ApplePasswords.swift](Sources/Search/ApplePasswords.swift) | macOS only | — | Apple-specific appearance, account, device or Safari integration. |
| [Sources/Search/ApplePasswordsOffer.swift](Sources/Search/ApplePasswordsOffer.swift) | macOS only | — | Apple-specific appearance, account, device or Safari integration. |
| [Sources/Search/ApplePasswordsProtocol.swift](Sources/Search/ApplePasswordsProtocol.swift) | macOS only | — | Apple-specific appearance, account, device or Safari integration. |
| [Sources/Search/ApplePasswordsSettings.swift](Sources/Search/ApplePasswordsSettings.swift) | macOS only | — | Apple-specific appearance, account, device or Safari integration. |
| [Sources/Search/Archive.swift](Sources/Search/Archive.swift) | Partial | 0% | HistoryVisuals.WindowsTests.cs and HistoryRefresh.WindowsTests.cs exercise grouped lists, selection, time filters, clearing and live refresh across windows of one profile. Standalone navigation remains. |
| [Sources/Search/AtRest.swift](Sources/Search/AtRest.swift) | Partial | 0% | AtRest.cs and AtRestTests.cs split the hostname and port, omit credentials, mark HTTP and distinguish file and internal pages. Address warnings need broader international comparisons. |
| [Sources/Search/AtRestLine.swift](Sources/Search/AtRestLine.swift) | Partial | 0% | AtRest.Windows.cs and AtRest.WindowsTests.cs check inline emphasis, hover and editing on the active tab. AppKit measurement and selection differ. |
| [Sources/Search/AutoScroll.swift](Sources/Search/AutoScroll.swift) | Partial | 0% | AutoScroll.generated.cs carries the release script. TabLinksTests.cs exercises middle-button activation, movement and Escape in a live top-level WebView. Embedded documents need separate coverage. |
| [Sources/Search/Bench.swift](Sources/Search/Bench.swift) | Partial | 0% | LocalAutomation.cs and LocalAutomation.Windows.cs run explicit JSON plans against two disposable test pages. The broader bench command set remains open. |
| [Sources/Search/BenchSeams.swift](Sources/Search/BenchSeams.swift) | Open | 0% | — |
| [Sources/Search/BlockedPopups.swift](Sources/Search/BlockedPopups.swift) | Partial | 0% | BlockedPopups.cs and BlockedPopups.Views.cs keep five distinct requests per tab, show the blocked list, reopen web links and manage persistent or private exceptions. Keyboard and compact sign behavior still need full comparison. |
| [Sources/Search/Bookmarks.swift](Sources/Search/Bookmarks.swift) | Partial | 0% | Bookmarks.cs preserves ordered per-profile folders, duplicate names, expansion state, manual addresses, all-tab snapshots and profile recovery. Full native outline editing remains. |
| [Sources/Search/BookmarksBar.swift](Sources/Search/BookmarksBar.swift) | Partial | 0% | BookmarksVisuals.WindowsTests.cs checks wrapped tiles, overflow focus, subfolders, icons, new tabs and context actions. Other-browser integration remains. |
| [Sources/Search/BookmarksExport.swift](Sources/Search/BookmarksExport.swift) | Partial | 0% | BookmarksExport.cs provides atomic HTML output and profile-specific recovery with five copies. ZIP and folder discovery require additional Windows checks. |
| [Sources/Search/BookmarksFile.swift](Sources/Search/BookmarksFile.swift) | Partial | 0% | BookmarksFile.cs adds folder management, scoped search, address editing, folder memory and all-tabs snapshots. Outline drag and complete file workflows remain. |
| [Sources/Search/Browser.swift](Sources/Search/Browser.swift) | Partial | 0% | Native WPF windows and tray in `App.cs`, `Browser.cs`, and `Lights.cs`. Window policy and restoration variants remain. |
| [Sources/Search/BrowserPinFolders.swift](Sources/Search/BrowserPinFolders.swift) | Partial | 0% | `BrowserPinFolders.cs` covers nested folders, migration between spaces of one profile and visibility when folded. Mirrored-window editing remains. |
| [Sources/Search/CaptivePortal.swift](Sources/Search/CaptivePortal.swift) | Partial | 0% | Windows reads network connectivity status and offers a Wi-Fi sign-in button. WebView2 retries eligible browser-issued URLs only after refusal. Live portal testing and parity for page-initiated requests remain. |
| [Sources/Search/CaptivePortalBar.swift](Sources/Search/CaptivePortalBar.swift) | Partial | 0% | Windows reads network connectivity status and offers a Wi-Fi sign-in button. WebView2 retries eligible browser-issued URLs only after refusal. Live portal testing and parity for page-initiated requests remain. |
| [Sources/Search/CaptureChoices.swift](Sources/Search/CaptureChoices.swift) | Partial | 0% | Browser.Capture.cs and CaptureChoices.cs handle cancellable permission cards and permission lists in each WebView2 profile. Combined-device decisions and legacy origin spellings differ. |
| [Sources/Search/CaptureSign.swift](Sources/Search/CaptureSign.swift) | Open | 0% | — |
| [Sources/Search/Cards.swift](Sources/Search/Cards.swift) | Open | 0% | — |
| [Sources/Search/CardsUI.swift](Sources/Search/CardsUI.swift) | Open | 0% | — |
| [Sources/Search/CleanLink.swift](Sources/Search/CleanLink.swift) | Partial | 0% | Page filtering, basic CSS, permissions, a site card, native find and clean links. See `Shield.cs`, `PageScripts.cs`, and `BrowserPanels.cs`. |
| [Sources/Search/ClientCertificates.swift](Sources/Search/ClientCertificates.swift) | Partial | 0% | WebView2 and Windows provide engine-level credential flows. Search's own management and matching behavior remain to be verified. |
| [Sources/Search/ClosedWindows.swift](Sources/Search/ClosedWindows.swift) | Verified | 100% | ClosedWindowsHistoryTests.cs checks private exclusions, pinned restoration, profile isolation, newest-first order, single use, range clearing and the 25-entry limit. TabCommandsTests.cs reopens a window. |
| [Sources/Search/Closing.swift](Sources/Search/Closing.swift) | Partial | 0% | Closing.cs and Closing.Windows.cs evaluate tab age and exemptions, track unpin and rename times and retire split units to the archive. Full multi-window timing and external media behavior remain unverified. |
| [Sources/Search/ColumnCarry.swift](Sources/Search/ColumnCarry.swift) | Open | 0% | — |
| [Sources/Search/ColumnMenu.swift](Sources/Search/ColumnMenu.swift) | Open | 0% | — |
| [Sources/Search/CompositionReturn.swift](Sources/Search/CompositionReturn.swift) | Open | 0% | — |
| [Sources/Search/Crx.swift](Sources/Search/Crx.swift) | Partial | 0% | Verified CRX3 installation and WebView2 extension management. `ExtensionPackageTests.cs` verifies a signed fixture, and the smoke suite loads an unpacked extension. |
| [Sources/Search/Curtain.swift](Sources/Search/Curtain.swift) | Partial | 0% | The v1.0.30 picker is generated by windows_curtain.py. Tests cover matching, guarded selections, drag, resize, per-site storage and undo. Inline important rollback and restrictive content policies remain. |
| [Sources/Search/CustomFilters.swift](Sources/Search/CustomFilters.swift) | Partial | 0% | `CustomFilters.cs` validates, downloads, caches and refreshes lists with cancellation and offline fallback. It recompiles cached inputs on launch. Persisted compiled list reuse is pending. |
| [Sources/Search/CutShort.swift](Sources/Search/CutShort.swift) | Open | 0% | — |
| [Sources/Search/DNSRetry.swift](Sources/Search/DNSRetry.swift) | Open | 0% | — |
| [Sources/Search/DataPages.swift](Sources/Search/DataPages.swift) | Open | 0% | — |
| [Sources/Search/DateOrder.swift](Sources/Search/DateOrder.swift) | Open | 0% | — |
| [Sources/Search/Design.swift](Sources/Search/Design.swift) | Partial | 0% | Design.cs supplies dark neutrals, edge colors, motion and capsule geometry. Design.WindowsTests.cs checks rendered arcs and changes in size. Platform typography and material rendering differ. |
| [Sources/Search/DevMode.swift](Sources/Search/DevMode.swift) | Partial | 0% | DevMode.cs and DevMode.Windows.cs implement host-level overrides, the address overlay, reload with cache controls and inspector gating. Live cache, host and same-document tests pass. Inspector launch and copying to the real clipboard remain unverified. |
| [Sources/Search/DevToolsPackages.swift](Sources/Search/DevToolsPackages.swift) | Open | 0% | — |
| [Sources/Search/Dialogs.swift](Sources/Search/Dialogs.swift) | Partial | 0% | Dialogs.generated.cs translates alert-call decisions. Integration of all JavaScript dialogs remains. |
| [Sources/Search/DownloadFlight.swift](Sources/Search/DownloadFlight.swift) | Verified | 100% | DownloadFlight.cs and DownloadFlight.Windows.cs implement click age checks, arc geometry, completion and folded edge presentation. WindowsDownloadSmoke.cs checks a live transfer and reduced motion. |
| [Sources/Search/DownloadsFloat.swift](Sources/Search/DownloadsFloat.swift) | Partial | 0% | WindowsDownloadSmoke.cs and DownloadsVisuals.WindowsTests.cs cover folder scope, save dialogs, progress, pause, retry and presentation. Some OS and server paths remain unverified. |
| [Sources/Search/Dusk.swift](Sources/Search/Dusk.swift) | Partial | 0% | Dusk.cs installs the release engine in isolated WebView2 contexts. DuskSwitchTests.WindowsTests.cs covers site policy, pause, independent frames and private overrides. Injection timing differs from WebKit. |
| [Sources/Search/DuskColours.swift](Sources/Search/DuskColours.swift) | Verified | 100% | windows_tables.py imports the pinned colour engine. DuskSwitchTests.WindowsTests.cs and Glass.WindowsTests.cs verify real page adaptation, pause, frames, private isolation and transparent paper. |
| [Sources/Search/EmailTypo.swift](Sources/Search/EmailTypo.swift) | Partial | 0% | OptIn.SuggestEmail handles provider and suffix corrections and asks once before sending. Three generated release cases run, with direct distance cases pending. |
| [Sources/Search/Engine.swift](Sources/Search/Engine.swift) | Verified | 100% | Engine.generated.cs joins the title and URL switches for every provider in the release. Engine.cs and EngineSuggestTests.cs cover typed custom templates, fallback, host checks and escaping. |
| [Sources/Search/EngineSuggest.swift](Sources/Search/EngineSuggest.swift) | Partial | 0% | EngineSuggest.cs implements the eight endpoints, private and sensitive input exclusions, 120 ms delay, 800 ms timeout, cancellation, six-result parser and cookie-free requests. Swift per-profile proxy routing and diagnostics remain. |
| [Sources/Search/ExtensionCapture.swift](Sources/Search/ExtensionCapture.swift) | Open | 0% | — |
| [Sources/Search/ExtensionDevtools.swift](Sources/Search/ExtensionDevtools.swift) | Open | 0% | — |
| [Sources/Search/ExtensionExternal.swift](Sources/Search/ExtensionExternal.swift) | Open | 0% | — |
| [Sources/Search/ExtensionFetch.swift](Sources/Search/ExtensionFetch.swift) | Open | 0% | — |
| [Sources/Search/ExtensionFiles.swift](Sources/Search/ExtensionFiles.swift) | Open | 0% | — |
| [Sources/Search/ExtensionNative.swift](Sources/Search/ExtensionNative.swift) | Open | 0% | — |
| [Sources/Search/ExtensionOffscreen.swift](Sources/Search/ExtensionOffscreen.swift) | Open | 0% | — |
| [Sources/Search/ExtensionOptionalGrants.swift](Sources/Search/ExtensionOptionalGrants.swift) | Open | 0% | — |
| [Sources/Search/ExtensionPAC.swift](Sources/Search/ExtensionPAC.swift) | Open | 0% | — |
| [Sources/Search/ExtensionPageScript.swift](Sources/Search/ExtensionPageScript.swift) | Open | 0% | — |
| [Sources/Search/ExtensionPopup.swift](Sources/Search/ExtensionPopup.swift) | Partial | 0% | ExtensionPopup.cs validates manifest pages and sizes. SidePanel.cs uses the generated release measurement script for visible popups. Cross-window lifecycle and action updates remain. |
| [Sources/Search/ExtensionProxy.swift](Sources/Search/ExtensionProxy.swift) | Open | 0% | — |
| [Sources/Search/ExtensionProxyAuth.swift](Sources/Search/ExtensionProxyAuth.swift) | Open | 0% | — |
| [Sources/Search/ExtensionRedirectPolicy.swift](Sources/Search/ExtensionRedirectPolicy.swift) | Open | 0% | — |
| [Sources/Search/ExtensionReturnNavigation.swift](Sources/Search/ExtensionReturnNavigation.swift) | Open | 0% | — |
| [Sources/Search/ExtensionSandbox.swift](Sources/Search/ExtensionSandbox.swift) | Open | 0% | — |
| [Sources/Search/ExtensionShims.swift](Sources/Search/ExtensionShims.swift) | Open | 0% | — |
| [Sources/Search/ExtensionSiteAccess.swift](Sources/Search/ExtensionSiteAccess.swift) | Partial | 0% | ExtensionSiteAccess.cs shows requested hosts, script exclusions and compatible APIs. WebView2 extension enablement is profile-wide. Per-site enforcement remains. |
| [Sources/Search/ExtensionSocket.swift](Sources/Search/ExtensionSocket.swift) | Open | 0% | — |
| [Sources/Search/ExtensionWatch.swift](Sources/Search/ExtensionWatch.swift) | Open | 0% | — |
| [Sources/Search/ExtensionWorkerRecovery.swift](Sources/Search/ExtensionWorkerRecovery.swift) | Open | 0% | — |
| [Sources/Search/ExtensionWorkerRestarts.swift](Sources/Search/ExtensionWorkerRestarts.swift) | Open | 0% | — |
| [Sources/Search/Extensions.swift](Sources/Search/Extensions.swift) | Partial | 0% | Verified CRX3 installation and WebView2 extension management. `ExtensionPackageTests.cs` verifies a signed fixture, and the smoke suite loads an unpacked extension. |
| [Sources/Search/ExtensionsUI.swift](Sources/Search/ExtensionsUI.swift) | Partial | 0% | ExtensionsUI.cs and Settings.cs cover profile actions, pins, options and extension management. Dynamic actions, badges and permission editing remain. |
| [Sources/Search/Fetching.swift](Sources/Search/Fetching.swift) | Partial | 0% | WindowsDownloadSmoke.cs and DownloadsVisuals.WindowsTests.cs cover folder scope, save dialogs, progress, pause, retry and presentation. Some OS and server paths remain unverified. |
| [Sources/Search/FilterResponses.swift](Sources/Search/FilterResponses.swift) | Partial | 0% | `FilterResponses.cs`, `FilterRules.cs` and `Tab.cs` return scoped local bodies to WebView2. Conflict handling and the remaining cross-frame cases still need comparison. |
| [Sources/Search/FilterRules.swift](Sources/Search/FilterRules.swift) | Partial | 0% | `FilterRules.cs` supports domain, wildcard, regex, resource and cosmetic rules with release limits. The full WebKit matching corpus remains. |
| [Sources/Search/Find.swift](Sources/Search/Find.swift) | Verified | 100% | Find.cs implements case and whole-word switches, Enter, Shift+Enter, Ctrl+G, F3, counters, close and split pane anchoring. FindReturnTests.cs and FindStageTests.cs exercise the Windows implementation. |
| [Sources/Search/FindIndicator.swift](Sources/Search/FindIndicator.swift) | Partial | 0% | The active match uses a cropped noninteractive image. FindBar.WindowsTests.cs checks placement, reduced motion and scroll dismissal. PDF and sealed frame behavior remain. |
| [Sources/Search/Float.swift](Sources/Search/Float.swift) | Partial | 0% | Floating playback has vector controls, a progress line, animated docking, resize and screen-edge resistance. Local playback and surface checks pass. Frame handoff, mixed-DPI input and virtual desktops remain. |
| [Sources/Search/Fold.swift](Sources/Search/Fold.swift) | Partial | 0% | Fold.cs and Fold.Windows.cs implement edge hover over the page, both sidebar positions, icons, top bar, card placement and slide settings. Per-window state restoration and the full pointer tests remain. |
| [Sources/Search/FoldFrames.swift](Sources/Search/FoldFrames.swift) | Open | 0% | — |
| [Sources/Search/FolderPeek.swift](Sources/Search/FolderPeek.swift) | Partial | 0% | PreviewCard.WindowsTests.cs covers image crops, inactive windows, folder recency, scrolling and click-through. Physical pointer dwell across displays remains. |
| [Sources/Search/Forms.swift](Sources/Search/Forms.swift) | Partial | 0% | FormRelay.SameOrigin in Forms.cs checks page messages against the committed origin. WebView2 handles form filling. Search-specific matching and management remain. |
| [Sources/Search/FrameRate.swift](Sources/Search/FrameRate.swift) | Partial | 0% | FrameRate.Windows.cs sets a WebView2 presentation divider by monitor and power state. FrameRate.WindowsTests.cs checks a live control with simulated 120 Hz inputs. Physical 120 Hz output remains unverified. |
| [Sources/Search/FrameZoom.swift](Sources/Search/FrameZoom.swift) | Verified | 100% | FrameZoomTests.cs verifies same-site iframe rendering at 90 and 110 percent with CSS measurements and bitmap pixels. WebView2 scales the entire document tree natively. |
| [Sources/Search/FullScreenEscape.swift](Sources/Search/FullScreenEscape.swift) | Verified | 100% | FullScreenEscape.cs and InWindowFullScreen.cs implement the release Escape interval, focus changes, held-key suppression, option defaults and restoration. FullScreenEscapeTests.cs and the desktop suite exercise both modes. |
| [Sources/Search/FullScreenLights.swift](Sources/Search/FullScreenLights.swift) | Verified | 100% | InWindowFullScreenTests.cs verifies both orientations, suppressed controls, disabled minimize and the green exit command in browser full screen. |
| [Sources/Search/FullScreenReturn.swift](Sources/Search/FullScreenReturn.swift) | Partial | 0% | FullScreenReturn.cs detaches the existing WebView2 and returns it to its original window, including focus and tab activation. Physical monitor and virtual desktop transitions remain unverified. |
| [Sources/Search/FullScreenReveal.swift](Sources/Search/FullScreenReveal.swift) | Partial | 0% | MenuBarOverPage.Windows.cs displays the full-screen commands at the top edge. The native application menu is a subset of Search’s menu. |
| [Sources/Search/FullScreenTitle.swift](Sources/Search/FullScreenTitle.swift) | Verified | 100% | The release label function and Browser.PageChanged name the separate playback window. InWindowFullScreenTests.cs reads the Win32 title while the page and a sibling tab change titles. |
| [Sources/Search/FullScreenTransition.swift](Sources/Search/FullScreenTransition.swift) | Open | 0% | — |
| [Sources/Search/Fuzzy.swift](Sources/Search/Fuzzy.swift) | Verified | 100% | `Fuzzy.cs` implements exact and word-start search, abbreviations, Unicode text elements and banded edit distance with adjacent swaps. All seven released FuzzyTests run from `AddressCommandTests.generated.cs`. |
| [Sources/Search/Glass.swift](Sources/Search/Glass.swift) | Partial | 0% | Glass.cs, GlassSettings.WindowsTests.cs and Glass.WindowsTests.cs cover acrylic blur, live tint, grain and transparent pages. Apple Liquid and the folded-column transition use different materials. |
| [Sources/Search/GoToSelection.swift](Sources/Search/GoToSelection.swift) | Verified | 100% | GoToSelection.cs and SelectedAddressTests.cs cover address selection, punctuation, multiple links and ambiguity. BookmarkNativeMenu.WindowsTests.cs dispatches a real page selection. |
| [Sources/Search/HTTPAuthentication.swift](Sources/Search/HTTPAuthentication.swift) | Partial | 0% | HTTPAuthentication.generated.cs checks page hosts for background challenges. WebView2 handles interactive HTTP sign-in. Search-specific storage and prompts remain. |
| [Sources/Search/Handoff.swift](Sources/Search/Handoff.swift) | macOS only | — | Apple-specific appearance, account, device or Safari integration. |
| [Sources/Search/Hidden.swift](Sources/Search/Hidden.swift) | Partial | 0% | Hidden.cs and Hidden.Windows.cs support individual restore, restore all, and transient private picks. Private lists are limited to the current document's temporary selections. |
| [Sources/Search/History.swift](Sources/Search/History.swift) | Partial | 0% | HistoryVisuals.WindowsTests.cs and HistoryRefresh.WindowsTests.cs exercise grouped lists, selection, time filters, clearing and live refresh across windows of one profile. Standalone navigation remains. |
| [Sources/Search/HistoryExport.swift](Sources/Search/HistoryExport.swift) | Verified | 100% | HistoryExportTests.cs covers the seven release transfer scenarios, naming, private URLs, invalid records, deduplication and round trips. |
| [Sources/Search/HistoryPick.swift](Sources/Search/HistoryPick.swift) | Verified | 100% | HistoryPickTests.cs and HistoryClickTests.cs exercise range and Ctrl selection, keyboard movement, and removal by key. |
| [Sources/Search/HomeGrid.swift](Sources/Search/HomeGrid.swift) | Verified | 100% | HomeGrid.cs and HomeGrid.Windows.cs find the Home folder, select the first sixteen web bookmarks in order, and lay them out in four columns when the address is empty. HomeGridTests.cs and the desktop suite exercise the grid. |
| [Sources/Search/HomeTheme.swift](Sources/Search/HomeTheme.swift) | Verified | 100% | HomeTheme.cs, HomeTheme.Windows.cs and ThemesPage.cs implement presets, gradients, image import, field tuning and backgrounds behind either tab layout. HomeFieldTuningTests.cs and HomeTiles.WindowsTests.cs verify editing, failure recovery, restoration and removal. |
| [Sources/Search/HomeTiles.swift](Sources/Search/HomeTiles.swift) | Verified | 100% | HomeTiles.cs and HomeTiles.Windows.cs support twelve editable shortcuts per profile, URL checks, keyboard focus, reordering and bounded icon storage. HomeTilesTests.cs and HomeTiles.WindowsTests.cs exercise these behaviors and private isolation. |
| [Sources/Search/HotKey.swift](Sources/Search/HotKey.swift) | Verified | 100% | HotKey.cs owns the Win32 registration, modifier mapping, message hook and release. LauncherTests.cs checks key parsing, registration, conflicts, release and re-registration. |
| [Sources/Search/ICloudStandIn.swift](Sources/Search/ICloudStandIn.swift) | macOS only | — | Apple-specific appearance, account, device or Safari integration. |
| [Sources/Search/ICloudSync.swift](Sources/Search/ICloudSync.swift) | macOS only | — | Apple-specific appearance, account, device or Safari integration. |
| [Sources/Search/IPhoneAsk.swift](Sources/Search/IPhoneAsk.swift) | Open | 0% | — |
| [Sources/Search/IconBackdrop.swift](Sources/Search/IconBackdrop.swift) | Verified | 100% | IconBackdrop.Windows.cs, IconBackdropTests.cs and IconBackdrop.WindowsTests.cs check complete image decoding, changing icons, plate decisions, color fields and active rims across layouts. |
| [Sources/Search/Icons.swift](Sources/Search/Icons.swift) | Partial | 0% | Icons.cs stores decoded images by profile, clears them with history, rejects late and oversized downloads, and restores saved Home icons. Private image caching and per-path variants remain. |
| [Sources/Search/ImageBackdrop.swift](Sources/Search/ImageBackdrop.swift) | Open | 0% | — |
| [Sources/Search/ImageMenu.swift](Sources/Search/ImageMenu.swift) | Open | 0% | — |
| [Sources/Search/Import.swift](Sources/Search/Import.swift) | Partial | 0% | Arc sidebar, current Zen session, and HTML bookmark import. `ImportSidebarTests.cs` covers Arc folders and a compressed Zen fixture. |
| [Sources/Search/ImportArc.swift](Sources/Search/ImportArc.swift) | Partial | 0% | Arc imports preserve more profile metadata and folder structure. Automatic profile discovery remains incomplete. |
| [Sources/Search/ImportFile.swift](Sources/Search/ImportFile.swift) | Partial | 0% | ImportFile.cs reads Chromium and Firefox bookmarks, including SQLite snapshots. ImportHistory.cs merges selected history files and caps database imports at 3,000 visits. Automatic profile discovery remains. |
| [Sources/Search/ImportGeckoTabs.swift](Sources/Search/ImportGeckoTabs.swift) | Partial | 0% | ZenImportTests.cs exercises current, recovery and legacy sessions, workspace backups, pinned tabs, privacy and limits. Automatic profile discovery remains. |
| [Sources/Search/ImportPanel.swift](Sources/Search/ImportPanel.swift) | Partial | 0% | ImportSidebarsTests.cs exercises Arc, Ardia and Yab folders, spaces, and local Dia exports. Encrypted Dia databases require the originating Mac. |
| [Sources/Search/ImportRecord.swift](Sources/Search/ImportRecord.swift) | Open | 0% | — |
| [Sources/Search/ImportSession.swift](Sources/Search/ImportSession.swift) | Open | 0% | — |
| [Sources/Search/ImportSidebars.swift](Sources/Search/ImportSidebars.swift) | Partial | 0% | ImportSidebarsTests.cs exercises Arc, Ardia and Yab folders, spaces, and local Dia exports. Encrypted Dia databases require the originating Mac. |
| [Sources/Search/ImportWebKit.swift](Sources/Search/ImportWebKit.swift) | Partial | 0% | ImportHistory.cs reads WebKit history snapshots, Apple timestamps and Safari history exports. BookmarksExport.cs handles bookmark HTML and ZIP. Native Safari and Orion profile discovery and favorites formats remain. |
| [Sources/Search/ImportZen.swift](Sources/Search/ImportZen.swift) | Partial | 0% | ZenImportTests.cs exercises current, recovery and legacy sessions, workspace backups, pinned tabs, privacy and limits. Automatic profile discovery remains. |
| [Sources/Search/InWindowFullScreen.swift](Sources/Search/InWindowFullScreen.swift) | Verified | 100% | InWindowFullScreen.cs and InWindowFullScreenTests.cs exercise actual HTML fullscreen with the same WebView2, bounds, resizing and Escape after layout changes. |
| [Sources/Search/Inspector.swift](Sources/Search/Inspector.swift) | Partial | 0% | The native inspector handles Elements, a page picker, console, docking and live colors. Desktop tests use the in-process WebView2 protocol. Cross-origin frames, high DPI and the full developer package remain. |
| [Sources/Search/InternalPages.swift](Sources/Search/InternalPages.swift) | Open | 0% | — |
| [Sources/Search/InternationalDomain.swift](Sources/Search/InternationalDomain.swift) | Verified | 100% | InternationalDomain.cs uses Windows ICU UTS #46, spoof checks, script restrictions and an ASCII fallback. AddressTests.cs exercises round trips, permitted scripts and lookalikes. |
| [Sources/Search/KeptScroll.swift](Sources/Search/KeptScroll.swift) | Verified | 100% | KeptScroll.cs uses the released document-start behavior in WebView2. WindowsSmoke.cs checks persisted manual restores, existing scroll positions, fresh loads, and automatic mode. |
| [Sources/Search/KeyLayout.swift](Sources/Search/KeyLayout.swift) | Partial | 0% | Configurable WPF shortcuts and an opt-in Win32 launcher. The full command and binding set remains open. |
| [Sources/Search/Keyword.swift](Sources/Search/Keyword.swift) | Verified | 100% | Keyword.cs and KeywordAddressTests.cs cover scheme completion, single placeholders outside the authority, duplicate words and case-insensitive matching. ReturnTakesTopTests.cs opens a keyword destination in WebView2. |
| [Sources/Search/Launcher.swift](Sources/Search/Launcher.swift) | Partial | 0% | LauncherVisuals.WindowsTests.cs checks the field, list geometry, autocomplete, draft selection, shortcuts and reduced motion. System hotkey and foreground handoff need physical checks. |
| [Sources/Search/Lights.swift](Sources/Search/Lights.swift) | Partial | 0% | Lights.cs and RestingLights.WindowsTests.cs cover the three Golden Gate-style lights, precise group hover, inactive palette and orientation. Floating offsets and live multi-monitor changes need comparison. |
| [Sources/Search/LinkChooser.swift](Sources/Search/LinkChooser.swift) | Verified | 100% | LinkChooser.cs and LinkChooserTests.cs cover grouping, row numbering, preselection, memory pruning, queue order and conditions for asking. |
| [Sources/Search/LinkChooserPanel.swift](Sources/Search/LinkChooserPanel.swift) | Verified | 100% | The native panel respects saved profile order, keyboard navigation, stale destinations, safe URL display, cancellation and Little. RoutingVisuals.WindowsTests.cs and LinkChooserPanelTests.cs cover the flow. |
| [Sources/Search/Links.swift](Sources/Search/Links.swift) | Partial | 0% | App.cs, LinkChooserPanel.cs, Links.cs and Webmail.Views.cs route external links, mail and Ctrl+Shift+F feedback. Sender identity and full OS activation remain. |
| [Sources/Search/LiquidTab.swift](Sources/Search/LiquidTab.swift) | macOS only | — | Apple-specific appearance, account, device or Safari integration. |
| [Sources/Search/Little.swift](Sources/Search/Little.swift) | Partial | 0% | LittleWindow.WindowsTests.cs exercises profile-aware opening, moving a live WebView2 with history, reopening and navigation. Native desktop placement and SDK compatibility need further checks. |
| [Sources/Search/LiveFolders.swift](Sources/Search/LiveFolders.swift) | Partial | 0% | `LiveFolders.cs` reads and discovers RSS and Atom. `PinFolderViews.cs` handles timed updates and failures. `WindowsPinsSmoke.cs` checks discovery and retained posts. Timer and tray-only behavior remain to verify. |
| [Sources/Search/LiveRate.swift](Sources/Search/LiveRate.swift) | Open | 0% | — |
| [Sources/Search/LoadTurns.swift](Sources/Search/LoadTurns.swift) | Open | 0% | — |
| [Sources/Search/LocalMarkdownPreview.swift](Sources/Search/LocalMarkdownPreview.swift) | Verified | 100% | LocalMarkdownPreviewTests.cs, MarkdownDocumentTests.cs and MarkdownRoutingTests.cs exercise budget guards, file revisions, draft lifetime, remote responses and explicit attachments. |
| [Sources/Search/LocalMarkdownView.swift](Sources/Search/LocalMarkdownView.swift) | Partial | 0% | The native editor supports a split preview, saving, Save As, zoom, full width, async loading, file drops and local document navigation. Some draft and rendering race checks remain. |
| [Sources/Search/LocalServers.swift](Sources/Search/LocalServers.swift) | Open | 0% | — |
| [Sources/Search/LocalText.swift](Sources/Search/LocalText.swift) | Verified | 100% | LocalText.cs checks regular files, the 5 MiB limit, UTF-8 and NUL. LocalMarkdownPreviewTests.cs covers each condition. |
| [Sources/Search/Loot.swift](Sources/Search/Loot.swift) | Partial | 0% | WindowsDownloadSmoke.cs and DownloadsVisuals.WindowsTests.cs cover folder scope, save dialogs, progress, pause, retry and presentation. Some OS and server paths remain unverified. |
| [Sources/Search/Markdown.swift](Sources/Search/Markdown.swift) | Verified | 100% | Markdown.cs implements the release parser. All 34 XCTest cases compile and run in MarkdownTests.generated.cs, including the 2,000-section performance case. |
| [Sources/Search/MarkdownDocument.swift](Sources/Search/MarkdownDocument.swift) | Verified | 100% | LocalMarkdownPreviewTests.cs, MarkdownDocumentTests.cs and MarkdownRoutingTests.cs exercise budget guards, file revisions, draft lifetime, remote responses and explicit attachments. |
| [Sources/Search/MarkdownProbe.swift](Sources/Search/MarkdownProbe.swift) | Open | 0% | — |
| [Sources/Search/MeCard.swift](Sources/Search/MeCard.swift) | Open | 0% | — |
| [Sources/Search/MediaKeys.swift](Sources/Search/MediaKeys.swift) | Partial | 0% | MediaKeysKeeperTests.cs exercises pause retention, expiry and foreground transitions. A Windows media transport session needs live hardware checks. |
| [Sources/Search/MeetPiP.swift](Sources/Search/MeetPiP.swift) | Partial | 0% | MeetPiP.cs detects a call at the secure Meet origin. Search keeps the live call in a resized window. Google Meet's own document picture-in-picture flow is unverified. |
| [Sources/Search/MenuImages.swift](Sources/Search/MenuImages.swift) | Open | 0% | — |
| [Sources/Search/MergeHint.swift](Sources/Search/MergeHint.swift) | Partial | 0% | Tab drops use the hovered half, preferences and group rules. Exact drag timing and the original hint animation remain. |
| [Sources/Search/MessageCodeTarget.swift](Sources/Search/MessageCodeTarget.swift) | Partial | 0% | MessageCodeTarget.cs and MessageCodeTarget.Windows.cs bind a copied verification code to the active secure document and empty field. The command needs an explicit copy and a single numeric field. |
| [Sources/Search/ModernKeys.swift](Sources/Search/ModernKeys.swift) | Partial | 0% | ModernKeys.generated.cs, ModernKeys.cs and ModernKeys.Windows.cs implement the release shortcuts, live preference changes and editable-field guards. Desktop tests exercise the main frame. Nested frame and shadow link traversal remains. |
| [Sources/Search/MovePicked.swift](Sources/Search/MovePicked.swift) | Open | 0% | — |
| [Sources/Search/NameFieldKeys.swift](Sources/Search/NameFieldKeys.swift) | Open | 0% | — |
| [Sources/Search/NativePiP.swift](Sources/Search/NativePiP.swift) | Partial | 0% | NativePiP.cs implements video selection and native picture-in-picture requests. The live test exercises Search's own window. The platform window and cross-origin frames still need coverage. |
| [Sources/Search/Notifications.swift](Sources/Search/Notifications.swift) | Partial | 0% | Privacy can deny notification questions and reset individual site choices. Native notification delivery, grouping and returning to a tab remain. |
| [Sources/Search/Octicons.swift](Sources/Search/Octicons.swift) | Open | 0% | — |
| [Sources/Search/Omnibox.swift](Sources/Search/Omnibox.swift) | Partial | 0% | AddressLauncher.Windows.cs, Omnibox.cs and HomeGrid.Windows.cs implement the field, outline, animated glow and separate suggestions. AddressField.WindowsTests.cs covers both anchors and keyboard navigation. Remaining themed and dynamic suggestion paths need comparison. |
| [Sources/Search/OneWindow.swift](Sources/Search/OneWindow.swift) | Partial | 0% | Native profile windows share bounds, switch as a group, keep live isolated pages and restore together. OneWindow.WindowsTests.cs checks shortcuts, routing, playback and full screen. Virtual desktops and profile transition animation remain. |
| [Sources/Search/OptIn.swift](Sources/Search/OptIn.swift) | Partial | 0% | News and iPhone beta sign-ups in About use explicit submission and store only flags. The welcome and release card forms remain. |
| [Sources/Search/OtherBrowsers.swift](Sources/Search/OtherBrowsers.swift) | Partial | 0% | OtherBrowsers.cs reads registered Windows browsers. BookmarksBarMenuTests.cs and BookmarkNativeMenu.WindowsTests.cs verify offers, exclusions and intercepted handoff. Live external browser delivery remains. |
| [Sources/Search/PDFUnclip.swift](Sources/Search/PDFUnclip.swift) | Open | 0% | — |
| [Sources/Search/PaceFrames.swift](Sources/Search/PaceFrames.swift) | Open | 0% | — |
| [Sources/Search/PageDrafts.swift](Sources/Search/PageDrafts.swift) | Partial | 0% | PageDrafts.generated.cs extracts the release script. SleepFrontTests.cs verifies textarea edits, edited child frames and detached frame cleanup. Cross-origin embedded editors need further testing. |
| [Sources/Search/PageFind.swift](Sources/Search/PageFind.swift) | Partial | 0% | PageFind.generated.cs reuses the full release script in an isolated WebView2 world. PageFindTests.cs and FindStageTests.cs check coalescing, Unicode, mutation, forms, frames, shadow roots and 1,000-match paging. Sealed frames and PDF fallback remain unverified. |
| [Sources/Search/PageHands.swift](Sources/Search/PageHands.swift) | Open | 0% | — |
| [Sources/Search/PageOutline.swift](Sources/Search/PageOutline.swift) | Open | 0% | — |
| [Sources/Search/PageQuestions.swift](Sources/Search/PageQuestions.swift) | Open | 0% | — |
| [Sources/Search/PaneStage.swift](Sources/Search/PaneStage.swift) | Partial | 0% | Side-panel link previews and a small native window. Upstream peek policies, controls and gestures remain open. |
| [Sources/Search/Passkeys.swift](Sources/Search/Passkeys.swift) | Partial | 0% | Passkeys.cs implements the page-origin check. Windows and WebView2 provide the actual passkey prompts. Search-specific management remains. |
| [Sources/Search/Passwords.swift](Sources/Search/Passwords.swift) | Partial | 0% | Passwords.cs and PasswordProof.Windows.cs provide explicit add, replace, fill and remove actions for one login per profile and HTTPS origin. Search-managed filling can require Windows Hello. Account lists and import remain. |
| [Sources/Search/Peek.swift](Sources/Search/Peek.swift) | Partial | 0% | PeekCards.WindowsTests.cs covers stacked cards and overview, Alt-click, preserving pages, keyboard actions and privacy. Full pointer and animation fidelity remains. |
| [Sources/Search/PeekBeyond.swift](Sources/Search/PeekBeyond.swift) | Partial | 0% | Side-panel link previews and a small native window. Upstream peek policies, controls and gestures remain open. |
| [Sources/Search/PeekMission.swift](Sources/Search/PeekMission.swift) | Partial | 0% | PeekCards.WindowsTests.cs covers stacked cards and overview, Alt-click, preserving pages, keyboard actions and privacy. Full pointer and animation fidelity remains. |
| [Sources/Search/PerfLog.swift](Sources/Search/PerfLog.swift) | Open | 0% | — |
| [Sources/Search/PinDrop.swift](Sources/Search/PinDrop.swift) | Verified | 100% | `PinDrop.cs` and `PinDragTests.cs` cover zone boundaries, nearest cell, ghost row offsets and loose slot conversion. The window gesture suite is tracked separately. |
| [Sources/Search/PinFolderViews.swift](Sources/Search/PinFolderViews.swift) | Partial | 0% | PinFolderViews.cs adds inline rename, animated disclosure, focus controls, nested headings and menu actions. FolderHeading.WindowsTests.cs covers compact and full layouts. Cross-window pointer behavior still needs work. |
| [Sources/Search/PinFolders.swift](Sources/Search/PinFolders.swift) | Partial | 0% | `PinFolders.cs` and `PinFoldersTests.cs` cover five-level normalization, cycles, movement and keyboard order. Older macOS folder store migration remains. |
| [Sources/Search/PinIconHome.swift](Sources/Search/PinIconHome.swift) | Partial | 0% | `Side.cs` wires home reset to a wandered row icon and `PinIconHome.cs` handles press counts. Native double-click and drag cancellation still need coverage. |
| [Sources/Search/PinPreview.swift](Sources/Search/PinPreview.swift) | Partial | 0% | PreviewCard.WindowsTests.cs covers image crops, inactive windows, folder recency, scrolling and click-through. Physical pointer dwell across displays remains. |
| [Sources/Search/Pinless.swift](Sources/Search/Pinless.swift) | Partial | 0% | Hiding pins retains live tabs, filters presentation, shortcuts and switching, and survives restore. Window moves keep the WebView2 controller. Physical pointer drag and multi-monitor testing remain. |
| [Sources/Search/Pins.swift](Sources/Search/Pins.swift) | Partial | 0% | The native suite covers live pins, tab numbering, returning home, link targets and cross-window removal. More pin gestures and preview behavior remain. |
| [Sources/Search/Plate.swift](Sources/Search/Plate.swift) | Open | 0% | — |
| [Sources/Search/Player.swift](Sources/Search/Player.swift) | Partial | 0% | The live sidebar lists audible tabs and uses release JavaScript for page and frame playback. Cross-window aggregation and some audio sources remain. |
| [Sources/Search/PointerLock.swift](Sources/Search/PointerLock.swift) | Partial | 0% | PointerLock.generated.cs translates the refusal test. Tab.cs requests release on Escape, tab changes and focus loss, and reports a pointer lock. WebView2 owns initial enforcement. Physical mouse and agent-tab checks remain. |
| [Sources/Search/PopUnders.swift](Sources/Search/PopUnders.swift) | Partial | 0% | PopUnders.cs implements site comparisons and size exceptions. Tab.cs checks the Shield and popup exceptions. Live cross-origin frame coverage remains. |
| [Sources/Search/PopoverSide.swift](Sources/Search/PopoverSide.swift) | Open | 0% | — |
| [Sources/Search/PopupGesture.swift](Sources/Search/PopupGesture.swift) | Partial | 0% | PopupGesture.cs tracks use of a click, key or menu and tab identity. PopupGesture.generated.cs adapts the original JavaScript for Ctrl and WebView2. Cross-origin subframe input and delayed native menus still differ. |
| [Sources/Search/Prefs.swift](Sources/Search/Prefs.swift) | Partial | 0% | Searchable Windows preferences view and persisted preference model. The settings audit below records individual rows. |
| [Sources/Search/Privacy.swift](Sources/Search/Privacy.swift) | Partial | 0% | Page filtering, basic CSS, permissions, a site card, native find and clean links. See `Shield.cs`, `PageScripts.cs`, and `BrowserPanels.cs`. |
| [Sources/Search/Profiles.swift](Sources/Search/Profiles.swift) | Partial | 0% | Profiles.cs and RoutingVisuals.WindowsTests.cs support creating, opening, renaming and reordering open profiles. Complete lifecycle management, including deletion and offline profile discovery, remains. |
| [Sources/Search/Proxy.swift](Sources/Search/Proxy.swift) | Partial | 0% | Proxy.cs and Proxy.Windows.cs configure a manual HTTP or SOCKS5 proxy on restart and guard extension conflicts. PAC, private-only routing and proxy authentication remain. |
| [Sources/Search/PullRequestStatus.swift](Sources/Search/PullRequestStatus.swift) | Partial | 0% | PullRequestStatus.cs and PullRequestStatus.Windows.cs verify GitHub header identity, clear stale states on navigation and render badges. Desktop tests cover 1× and 2× raster fit, split rows and shortcut hints. Translation marker precedence remains. |
| [Sources/Search/Reader.swift](Sources/Search/Reader.swift) | Verified | 100% | Reader.js, Reader.Windows.cs, ReaderControls.WindowsTests.cs and ReaderGuessTests.cs verify extraction, citations, diagrams, input, typography and restoration of the page. |
| [Sources/Search/Recall.swift](Sources/Search/Recall.swift) | Open | 0% | — |
| [Sources/Search/RecordingIndicator.swift](Sources/Search/RecordingIndicator.swift) | Open | 0% | — |
| [Sources/Search/Registrable.swift](Sources/Search/Registrable.swift) | Verified | 100% | `Registrable.cs` resolves domains with the bundled Public Suffix List. `Tests/RegistrableRegression/main.cs` covers missing suffix data, wildcard exceptions, IP literals and private suffixes. |
| [Sources/Search/Relaunch.swift](Sources/Search/Relaunch.swift) | Partial | 0% | Native WPF windows and tray in `App.cs`, `Browser.cs`, and `Lights.cs`. Window policy and restoration variants remain. |
| [Sources/Search/RemoteMarkdown.swift](Sources/Search/RemoteMarkdown.swift) | Verified | 100% | LocalMarkdownPreviewTests.cs, MarkdownDocumentTests.cs and MarkdownRoutingTests.cs exercise budget guards, file revisions, draft lifetime, remote responses and explicit attachments. |
| [Sources/Search/RowPlacement.swift](Sources/Search/RowPlacement.swift) | Open | 0% | — |
| [Sources/Search/SafariApps.swift](Sources/Search/SafariApps.swift) | macOS only | — | Apple-specific appearance, account, device or Safari integration. |
| [Sources/Search/Screenshots.swift](Sources/Search/Screenshots.swift) | Partial | 0% | Screenshots.WindowsTests.cs covers folder creation, filename rules, rename events, new screenshots and drag payloads. Windows uses a configurable path. Live Snipping Tool integration remains unverified. |
| [Sources/Search/Scripting.swift](Sources/Search/Scripting.swift) | Open | 0% | — |
| [Sources/Search/ScrollFrames.swift](Sources/Search/ScrollFrames.swift) | Open | 0% | — |
| [Sources/Search/ScrollKept.swift](Sources/Search/ScrollKept.swift) | Verified | 100% | ScrollKept.cs keeps each settings tab's scroll position and query by section, restores after layout and cancels pending work on unload. SettingsScrollKeptTests.cs verifies switching and reopening. |
| [Sources/Search/Scrollbars.swift](Sources/Search/Scrollbars.swift) | Partial | 0% | ChromeScrollbars.WindowsTests.cs checks WPF overlay geometry, virtualization, keyboard, automation, dragging on both axes and fading. Scrollbars.WindowsTests.cs covers live WebView2 changes and nested scrolling. Cross-origin frames, shadow roots and WebView2 pointer dragging remain unverified. |
| [Sources/Search/SecureInput.swift](Sources/Search/SecureInput.swift) | Open | 0% | — |
| [Sources/Search/Session.swift](Sources/Search/Session.swift) | Partial | 0% | Session.cs preserves named tabs, groups, splits, pinless windows and stable twin identities. Restoring session-only cookies and multi-window stress tests remain. |
| [Sources/Search/SessionCookies.swift](Sources/Search/SessionCookies.swift) | Open | 0% | — |
| [Sources/Search/Settings.swift](Sources/Search/Settings.swift) | Partial | 0% | SettingsParity.WindowsTests.cs and MotionSettings.WindowsTests.cs cover page memory, delayed search, grouped switches, help disclosures, search-only notes and navigation. Some ordering and controls differ. |
| [Sources/Search/SettingsIndex.swift](Sources/Search/SettingsIndex.swift) | Partial | 0% | The native rail, searchable categories, illustrated appearance controls, Arc setup with undo and routing controls have Windows fixtures. Some advanced groups and descriptions remain. |
| [Sources/Search/SettingsTransfer.swift](Sources/Search/SettingsTransfer.swift) | Verified | 100% | `SettingsTransfer.cs` handles the v1 JSON fields, size and file checks, protection warnings, and opt-in list merging. `SettingsTransferTests.cs` exercises all 21 fields. |
| [Sources/Search/SharedSignIns.swift](Sources/Search/SharedSignIns.swift) | Partial | 0% | SharedSignIns.cs and SharedSignIns.Windows.cs synchronize cookies for explicitly selected sites across independent stores within one logical profile. WebView2 changes are sampled. Conflict resolution, partitioned cookies and inactive stores need further validation. |
| [Sources/Search/SharedSignInsSettings.swift](Sources/Search/SharedSignInsSettings.swift) | Partial | 0% | SharedSignInsSettings.cs lists sites, cookie counts and spaces with search, confirmation and error recovery. Stopping leaves existing local sign-ins in place. Source selection and sign-out choices remain. |
| [Sources/Search/Sharing.swift](Sources/Search/Sharing.swift) | Partial | 0% | Sharing.cs uses the Windows share picker. TabShare.WindowsTests.cs verifies payloads and private destination rules with intercepted handoff. |
| [Sources/Search/Shield.swift](Sources/Search/Shield.swift) | Partial | 0% | Page filtering, basic CSS, permissions, a site card, native find and clean links. See `Shield.cs`, `PageScripts.cs`, and `BrowserPanels.cs`. |
| [Sources/Search/ShieldSettings.swift](Sources/Search/ShieldSettings.swift) | Partial | 0% | `ShieldSettings.cs` implements site pauses, an inline editor, subscriptions, refresh and counts. List-specific refresh timestamps remain. |
| [Sources/Search/Shortcuts.swift](Sources/Search/Shortcuts.swift) | Partial | 0% | Configurable WPF shortcuts and an opt-in Win32 launcher. The full command and binding set remains open. |
| [Sources/Search/ShortcutsPage.swift](Sources/Search/ShortcutsPage.swift) | Partial | 0% | SettingsIndex.cs and SettingsParity.WindowsTests.cs cover filtering by key, conflict handling, reassignment, cancel and restoring defaults. Extension-specific commands remain. |
| [Sources/Search/Side.swift](Sources/Search/Side.swift) | Partial | 0% | SideBar.WindowsTests.cs, ColumnDrag.WindowsTests.cs and FullScreenHelm.WindowsTests.cs cover headers, pins, live resize, the strip, footer controls, hover and title-bar gestures. The active background glides between rows. Visual comparison at other scales remains. |
| [Sources/Search/SideIcons.swift](Sources/Search/SideIcons.swift) | Partial | 0% | SideIcons.generated.cs and SideIcons.Windows.cs anchor the icon column and its opened tab pills. The desktop suite checks both sides, close and sound hit areas, background selection, page bounds and native caption commands. Combined split tiles remain. |
| [Sources/Search/SidePanel.swift](Sources/Search/SidePanel.swift) | Partial | 0% | WebSidePanel.cs and SidePanel.Windows.cs open a saved or custom site in a profile-specific WebView2 with independent navigation. SidePanel.WindowsTests.cs checks layout, cookies, privacy, new windows and controls. Live custom filter and site script updates remain. |
| [Sources/Search/SiteCard.swift](Sources/Search/SiteCard.swift) | Partial | 0% | Page filtering, basic CSS, permissions, a site card, native find and clean links. See `Shield.cs`, `PageScripts.cs`, and `BrowserPanels.cs`. |
| [Sources/Search/SiteDataReload.swift](Sources/Search/SiteDataReload.swift) | Open | 0% | — |
| [Sources/Search/SiteLocation.swift](Sources/Search/SiteLocation.swift) | Open | 0% | — |
| [Sources/Search/SiteSearch.swift](Sources/Search/SiteSearch.swift) | Partial | 0% | SiteSearch.cs, SiteSearch.generated.cs and Tab.cs implement 16 localized site searches, aliases, ranking, past searches and same-site OpenSearch discovery with capped storage and history clearing. Per-profile proxy routing remains. |
| [Sources/Search/SiteStyles.swift](Sources/Search/SiteStyles.swift) | Verified | 100% | SiteStyles.cs and SiteStyles.Windows.cs provide the live editor, storage, enable switch, private editing guard and command. Both SiteStyles test fixtures exercise resizing, inert style text, edits and removal. |
| [Sources/Search/Sleep.swift](Sources/Search/Sleep.swift) | Partial | 0% | SleepFrontTests.cs and SleepActivity.WindowsTests.cs cover WebView2 suspension, state preservation, camera, microphone, shared screen and WebRTC activity in documents and frames. Physical devices, failed resume and hard discard need further validation. |
| [Sources/Search/Snap.swift](Sources/Search/Snap.swift) | Verified | 100% | CaptureGeometry.cs, CapturePage.cs and CaptureSelection.cs implement capture, clipping, PNG output and privacy. The WebView2 desktop suite verifies all four modes, zoom, cancel, pane ownership and top-to-bottom pixels using the compositor in place of WebKit PDF drawing. |
| [Sources/Search/SoundCloudAds.swift](Sources/Search/SoundCloudAds.swift) | Open | 0% | — |
| [Sources/Search/SpaceFolders.swift](Sources/Search/SpaceFolders.swift) | Open | 0% | — |
| [Sources/Search/SpaceGradient.swift](Sources/Search/SpaceGradient.swift) | Partial | 0% | `SpaceGradient.cs` and `Spaces.cs` implement OKLab, 24 stops, 14 swatches, six presets, custom wells, strength, grain and Escape. Transition and full visual matching remain. |
| [Sources/Search/SpaceRoutes.swift](Sources/Search/SpaceRoutes.swift) | Partial | 0% | RoutingVisuals.WindowsTests.cs and WindowsRoutingSmoke.cs check inline rules, stale choices and external fallback. The OS sender identity and physical multi-monitor chooser need review. |
| [Sources/Search/SpaceSettings.swift](Sources/Search/SpaceSettings.swift) | Partial | 0% | C# tab, workspace and split model in `Session.cs`. Sidebar and WebView2 integration in `Browser.cs`, `Side.cs`, and `Tab.cs`. |
| [Sources/Search/SpaceSwipe.swift](Sources/Search/SpaceSwipe.swift) | Partial | 0% | SpaceSwipe.generated.cs now includes v1.0.30 spring and offset calculations. The WPF implementation follows these curves for discrete switches. Continuous trackpad tracking remains. |
| [Sources/Search/SpaceWheel.swift](Sources/Search/SpaceWheel.swift) | Partial | 0% | SpaceWheel.generated.cs compiles the release WheelSteps struct. SpaceSwipe.cs connects it to WPF and WM_MOUSEHWHEEL. Physical tablet proximity and driver identification differ on Windows. |
| [Sources/Search/Spaces.swift](Sources/Search/Spaces.swift) | Partial | 0% | `Spaces.cs`, `Side.cs` and `Session.cs` provide icon selection, space buttons, drag movement, profile boundaries and live shared pins. Swipe and multiwindow behavior remain. |
| [Sources/Search/SpacesExport.swift](Sources/Search/SpacesExport.swift) | Partial | 0% | SpacesExport.cs and ImportPanel.cs write sorted v1 JSON and HTML across windows, skipping private windows and resolving saved titles, mirrored tabs and shared pins. Live feed refresh and full parked-session behavior remain. |
| [Sources/Search/SpacesSpread.swift](Sources/Search/SpacesSpread.swift) | Partial | 0% | SpacesSpread.cs and SpacesSpread.Windows.cs render and rearrange spaces, move tabs and groups, and reuse five native panels. Desktop tests confirm parked tabs, live WebView retention, profile isolation, Escape and layout. Pointer gestures, inline renaming and staggered motion remain. |
| [Sources/Search/Split.swift](Sources/Search/Split.swift) | Partial | 0% | SplitLayoutTests.cs and SplitResize.WindowsTests.cs cover up to four panes, mixed axes, blank targets, resize and session restoration. Pointer behavior across monitors remains unverified. |
| [Sources/Search/SplitControls.swift](Sources/Search/SplitControls.swift) | Verified | 100% | SplitControlsTests.cs and SplitResize.WindowsTests.cs cover pane actions, toolbars, individual close targets, snapping, undo, resizing menus and narrow-stage fallback. |
| [Sources/Search/SplitTabItem.swift](Sources/Search/SplitTabItem.swift) | Partial | 0% | SplitTabItem.cs provides shared rows with individual close buttons and pointer tracking. Specialized pin presentation and dragging a pane out remain. |
| [Sources/Search/SplitView.swift](Sources/Search/SplitView.swift) | Partial | 0% | C# tab, workspace and split model in `Session.cs`. Sidebar and WebView2 integration in `Browser.cs`, `Side.cs`, and `Tab.cs`. |
| [Sources/Search/Spotify.swift](Sources/Search/Spotify.swift) | Partial | 0% | A Windows media-session adapter feeds the sidebar. SpotifyTests.cs and PlayerRowTests.cs exercise simulated data. Live Spotify remains unverified. |
| [Sources/Search/Stage.swift](Sources/Search/Stage.swift) | Partial | 0% | CardEdge.Windows.cs applies the shared page outline to browser panels and content. Tests cover device-pixel thickness, edge curves and the alternate shadow. Other stage animations remain. |
| [Sources/Search/StatusLine.swift](Sources/Search/StatusLine.swift) | Partial | 0% | StatusLine.generated.cs uses the v1.0.30 hover listener in a separate world with a WPF card in its own pane. OpenedBehindNoticeTests.cs verifies destination and corner placement. Child-frame delivery and middle truncation need further work. |
| [Sources/Search/StayBehind.swift](Sources/Search/StayBehind.swift) | Partial | 0% | C# tab, workspace and split model in `Session.cs`. Sidebar and WebView2 integration in `Browser.cs`, `Side.cs`, and `Tab.cs`. |
| [Sources/Search/Store.swift](Sources/Search/Store.swift) | Open | 0% | — |
| [Sources/Search/StoreRelay.swift](Sources/Search/StoreRelay.swift) | Open | 0% | — |
| [Sources/Search/Stuck.swift](Sources/Search/Stuck.swift) | Open | 0% | — |
| [Sources/Search/Substitutions.swift](Sources/Search/Substitutions.swift) | Open | 0% | — |
| [Sources/Search/Swipe.swift](Sources/Search/Swipe.swift) | Partial | 0% | Swipe.cs and Swipe.Windows.cs support Windows Precision Touchpad history gestures, a history picker and a return to the last viewed tab. Native gesture registration and WebView2 tests pass. Hardware gesture and haptic delivery remain unverified. |
| [Sources/Search/Sync.swift](Sources/Search/Sync.swift) | Partial | 0% | Sync.cs, SyncMerge.cs and Sync.Windows.cs reconcile selected preferences, bookmarks, spaces, pin folders and pins. Local synthetic peers exercised deletion and recovery. Cross-platform peer compatibility remains unverified. |
| [Sources/Search/SyncDefault.swift](Sources/Search/SyncDefault.swift) | Open | 0% | — |
| [Sources/Search/SyncMerge.swift](Sources/Search/SyncMerge.swift) | Partial | 0% | Sync.cs, SyncMerge.cs and Sync.Windows.cs reconcile selected preferences, bookmarks, spaces, pin folders and pins. Local synthetic peers exercised deletion and recovery. Cross-platform peer compatibility remains unverified. |
| [Sources/Search/Tab.swift](Sources/Search/Tab.swift) | Partial | 0% | Session.cs and Tab.cs manage WebView2 tabs, splits and renderer recovery. WindowsSmoke.cs verifies two reloads followed by a manual retry on repeated simulated renderer exits. |
| [Sources/Search/TabBar.swift](Sources/Search/TabBar.swift) | Partial | 0% | TabBar.WindowsTests.cs checks adaptive widths, sliding selection, pinned and regular tabs, close targets, overflow and the new-tab button. Physical drag behavior remains. |
| [Sources/Search/TabDrag.swift](Sources/Search/TabDrag.swift) | Partial | 0% | TabDrag.Windows.cs and Pinless.Windows.cs handle the drag preview, window tear-off and return. TabDrag.WindowsTests.cs checks live page state, insertion, and profile and privacy boundaries. Pinned and grouped moves need wider comparisons. |
| [Sources/Search/TabGroup.swift](Sources/Search/TabGroup.swift) | Partial | 0% | C# tab, workspace and split model in `Session.cs`. Sidebar and WebView2 integration in `Browser.cs`, `Side.cs`, and `Tab.cs`. |
| [Sources/Search/TabGroups.swift](Sources/Search/TabGroups.swift) | Partial | 0% | C# tab, workspace and split model in `Session.cs`. Sidebar and WebView2 integration in `Browser.cs`, `Side.cs`, and `Tab.cs`. |
| [Sources/Search/TabJumps.swift](Sources/Search/TabJumps.swift) | Verified | 100% | TabJumps.cs implements a per-window trail limited to the last 100 distinct rows. TabJumpsTests.cs covers branch truncation, unavailable rows, closed tabs and split pairs. SpaceShortcutHintTests.cs invokes both window commands. |
| [Sources/Search/TabLift.swift](Sources/Search/TabLift.swift) | Open | 0% | — |
| [Sources/Search/TabMemory.swift](Sources/Search/TabMemory.swift) | Partial | 0% | TabMemory.cs reports the current renderer working set and skips suspended pages. Shared renderer attribution differs between engines. |
| [Sources/Search/TabOffers.swift](Sources/Search/TabOffers.swift) | Open | 0% | — |
| [Sources/Search/TabShortcutHint.swift](Sources/Search/TabShortcutHint.swift) | Verified | 100% | TabShortcutHint.cs draws numbered WPF adorners for the current modifiers and clears them on focus loss. TabShortcutHintTests.cs and SpaceShortcutHintTests.cs check the mapped keys, pinned rows, groups, splits and the last shortcut. |
| [Sources/Search/TabSwitcher.swift](Sources/Search/TabSwitcher.swift) | Partial | 0% | SwitcherVisuals.WindowsTests.cs exercises five-column and narrow grids, split clipping, small windows, card commands, privacy and focus. Live capture indicators remain untested. |
| [Sources/Search/ThemesPage.swift](Sources/Search/ThemesPage.swift) | Verified | 100% | ThemesPage.WindowsTests.cs checks preview measurements, responsive controls, gradients, field size and transparency, keyboard slider changes, saved image replacement and removal. |
| [Sources/Search/TidyTitles.swift](Sources/Search/TidyTitles.swift) | Partial | 0% | TidyTitles.cs uses local extractive shortening, validation, caching, raw-title matching and identity checks. Desktop tests exercise live title changes, privacy, captions and original titles. Output differs from the macOS language model. |
| [Sources/Search/Toolbar.swift](Sources/Search/Toolbar.swift) | Partial | 0% | Toolbar.Windows.cs supplies navigation controls, tint, extension placement and folded access. Desktop tests cover placement and sampling. Detailed hit-target and layout comparisons remain. |
| [Sources/Search/Translate.swift](Sources/Search/Translate.swift) | Partial | 0% | Translate.cs and Translate.Windows.cs translate and restore live text and attributes using WebView2's local Translator where available. Translate.WindowsTests.cs checks dynamic content, stop, navigation and failure feedback with a test translator. Installed language models remain unverified. |
| [Sources/Search/Trim.swift](Sources/Search/Trim.swift) | Open | 0% | — |
| [Sources/Search/Trouble.swift](Sources/Search/Trouble.swift) | Open | 0% | — |
| [Sources/Search/TrustAnswers.swift](Sources/Search/TrustAnswers.swift) | Open | 0% | — |
| [Sources/Search/Twins.swift](Sources/Search/Twins.swift) | Partial | 0% | Twins.cs and Twins.Windows.cs synchronize same-space web tabs across windows, including grouped changes and close propagation. LivePages.cs moves compatible WebView2 controllers. Restart and multi-window stress coverage remain. |
| [Sources/Search/TypedPassword.swift](Sources/Search/TypedPassword.swift) | Open | 0% | — |
| [Sources/Search/UnreadBadge.swift](Sources/Search/UnreadBadge.swift) | Verified | 100% | `UnreadBadge.cs` parses leading counts and `PinPreview.cs` draws the non-interactive badge on the icon. `UnreadTests.cs` and `WindowsPinsSmoke.cs` verify parsing and live title changes. |
| [Sources/Search/UpdateNotice.swift](Sources/Search/UpdateNotice.swift) | Open | 0% | — |
| [Sources/Search/Updater.swift](Sources/Search/Updater.swift) | Partial | 0% | Updater.cs uses installed Windows package providers. Tests cover simulated updates and the unsupported portable install. No live signed update has been validated. |
| [Sources/Search/UserScripts.swift](Sources/Search/UserScripts.swift) | Partial | 0% | The Windows loader and page registrations handle metadata, start timing, exclusions, separate page and content worlds, and reload. Child frames with an unknown top URL and all reparse points are skipped. |
| [Sources/Search/Vault.swift](Sources/Search/Vault.swift) | Partial | 0% | WindowsSavedLoginStore uses current-user DPAPI per logical profile and HTTPS origin. SignInSettings.WindowsTests.cs checks saving, replacement, reopening and clearing synthetic entries. Broader account and import support remain. |
| [Sources/Search/VideoKeys.swift](Sources/Search/VideoKeys.swift) | Verified | 100% | The release handler is generated from VideoKeys.swift. VideoKeysTests.cs exercises WebView2 native playback, five-second seeking, site-handled events, typing and settings changes. |
| [Sources/Search/WashMix.swift](Sources/Search/WashMix.swift) | Open | 0% | — |
| [Sources/Search/WebMIDI.swift](Sources/Search/WebMIDI.swift) | Partial | 0% | Gesture-gated input permission with private and frame restrictions, revocation and an isolated WinRT input adapter. The live desktop fixture uses a simulated keyboard. |
| [Sources/Search/WebMIDIScript.swift](Sources/Search/WebMIDIScript.swift) | Partial | 0% | WebMIDIScript.cs exposes input-only devices and events to allowed origins. WebMIDI.WindowsTests.cs checks refusal, input, reload and cancellation. Hardware changes remain unverified. |
| [Sources/Search/WebProcess.swift](Sources/Search/WebProcess.swift) | Open | 0% | — |
| [Sources/Search/Webmail.swift](Sources/Search/Webmail.swift) | Verified | 100% | Webmail.cs and Webmail.Views.cs handle multiple recipients, encoded fields, URL limits, user confirmation and Gmail, Outlook.com, Fastmail and Proton Mail compose links. WebmailTests.cs and WebmailRoutingTests.cs use controlled delivery. |
| [Sources/Search/Welcome.swift](Sources/Search/Welcome.swift) | Partial | 0% | Welcome.WindowsTests.cs checks the skippable flow, colored layout cards, letter previews, Arc setup and undo, shortcut guide, optional email step and tray replay. WelcomeImport.WindowsTests.cs covers import states. Windows typography and providers differ. |
| [Sources/Search/WhatsNew.swift](Sources/Search/WhatsNew.swift) | Partial | 0% | Release notes and unread state are available through Settings and About. Upgrade prompts respect opt-out. The optional card sign-up and some release highlights remain. |
| [Sources/Search/WheelGlide.swift](Sources/Search/WheelGlide.swift) | Partial | 0% | WheelGlide.cs and WheelGlide.Windows.cs translate the release spring and line settings. Unit tests and WebView2 wheel events verify movement, stopping and reduced motion. Physical precision devices remain unverified. |
| [Sources/Search/WheelZoom.swift](Sources/Search/WheelZoom.swift) | Verified | 100% | WheelZoomTests.generated.cs exercises release notch and modifier rules. WindowsSmoke.cs tests WebView2 wheel dispatch alongside default scale, keyboard aliases and resetting. |
| [Sources/Search/WindowCorners.swift](Sources/Search/WindowCorners.swift) | Verified | 100% | WindowCorners.cs and WindowCorners.WindowsTests.cs cover native Windows rounding, the outline, resize grips and square maximized and full-screen frames. Desktop composition controls the exterior shadow. |
| [Sources/Search/WindowTitle.swift](Sources/Search/WindowTitle.swift) | Partial | 0% | Native WPF windows and tray in `App.cs`, `Browser.cs`, and `Lights.cs`. Window policy and restoration variants remain. |
| [Sources/Search/Windows.swift](Sources/Search/Windows.swift) | Partial | 0% | `App.cs` and `Windows.cs` manage regular and private windows, tray activation, window selection and persistence. More window restoration and popup policies remain. |
| [Sources/Search/YouTubeAds.swift](Sources/Search/YouTubeAds.swift) | Open | 0% | — |
| [Sources/Search/YouTubePiPSkip.swift](Sources/Search/YouTubePiPSkip.swift) | Open | 0% | — |
| [Sources/SearchPluginAPI/PluginAPI.swift](Sources/SearchPluginAPI/PluginAPI.swift) | Open | 0% | — |
| [Tests/AddressRegression/main.swift](Tests/AddressRegression/main.swift) | Partial | 0% | `Tests/AddressRegression/AddressTests.cs` ports local host, input safety, and address display cases. Some international display equivalence cases remain. |
| [Tests/DevToolsFullUnitTests/SourceMapHostileTests.swift](Tests/DevToolsFullUnitTests/SourceMapHostileTests.swift) | Open | 0% | — |
| [Tests/DuskHarness.swift](Tests/DuskHarness.swift) | Open | 0% | — |
| [Tests/ExtensionFilesTests.swift](Tests/ExtensionFilesTests.swift) | Open | 0% | — |
| [Tests/HistoryRegression/Stubs.swift](Tests/HistoryRegression/Stubs.swift) | Open | 0% | — |
| [Tests/HistoryRegression/main.swift](Tests/HistoryRegression/main.swift) | Partial | 0% | `Tests/HistoryRegression/LibraryTests.cs` covers history and privacy basics. The full history identity and migration suite remains. |
| [Tests/NavPlain/main.swift](Tests/NavPlain/main.swift) | Open | 0% | — |
| [Tests/PageFindHarness.swift](Tests/PageFindHarness.swift) | Open | 0% | — |
| [Tests/RegistrableRegression/main.swift](Tests/RegistrableRegression/main.swift) | Verified | 100% | The sibling `main.cs` covers the Swift host pairs, multi-label public suffixes, wildcard exceptions and the exact-host fallback. |
| [Tests/RelaunchProbe/main.swift](Tests/RelaunchProbe/main.swift) | Open | 0% | — |
| [Tests/ScrollPlain/main.swift](Tests/ScrollPlain/main.swift) | Open | 0% | — |
| [Tests/SearchTests/AccountListKeysTests.swift](Tests/SearchTests/AccountListKeysTests.swift) | Open | 0% | — |
| [Tests/SearchTests/AccountListRoomTests.swift](Tests/SearchTests/AccountListRoomTests.swift) | Open | 0% | — |
| [Tests/SearchTests/ActiveMarkDarkTests.swift](Tests/SearchTests/ActiveMarkDarkTests.swift) | Open | 0% | — |
| [Tests/SearchTests/AdWallsTests.swift](Tests/SearchTests/AdWallsTests.swift) | Open | 0% | — |
| [Tests/SearchTests/AddressCommandTests.swift](Tests/SearchTests/AddressCommandTests.swift) | Partial | 0% | AddressCommandTests.cs and the generated fuzzy tests cover exact, partial, alias and extension ranking. ReturnTakesTopTests.cs checks menu execution. ExtensionPopupSizingTests.cs launches a real action by name and label. Additional menu gates remain. |
| [Tests/SearchTests/AddressDeleteLineTests.swift](Tests/SearchTests/AddressDeleteLineTests.swift) | Open | 0% | — |
| [Tests/SearchTests/AddressDragOutTests.swift](Tests/SearchTests/AddressDragOutTests.swift) | Open | 0% | — |
| [Tests/SearchTests/AddressLineLaunchTests.swift](Tests/SearchTests/AddressLineLaunchTests.swift) | Verified | 100% | AddressLineLaunchTests.cs covers command and click behavior, hidden and folded layouts, float and draft transitions and Unicode copy. ReturnTakesTopTests.cs checks that Ctrl+Enter bypasses an open tab suggestion. |
| [Tests/SearchTests/AddressTests.swift](Tests/SearchTests/AddressTests.swift) | Partial | 0% | AddressTests.cs, WindowsSmoke.cs and ReturnTakesTopTests.cs check typed files, rejection rules, chip priority, protocol filtering, Unicode display and copying. A real symlink needs Windows link privileges. Handler selection uses test doubles. |
| [Tests/SearchTests/AgentCardTests.swift](Tests/SearchTests/AgentCardTests.swift) | Open | 0% | — |
| [Tests/SearchTests/AgentControlTests.swift](Tests/SearchTests/AgentControlTests.swift) | Partial | 0% | AgentControlTests.cs, AgentBridge.WindowsTests.cs and AgentBanner.WindowsTests.cs cover protocol handling, approval, isolation, redaction and cancellation. The broader Swift tool set remains. |
| [Tests/SearchTests/AgentQuestionPlaceTests.swift](Tests/SearchTests/AgentQuestionPlaceTests.swift) | Open | 0% | — |
| [Tests/SearchTests/AgentTrustTests.swift](Tests/SearchTests/AgentTrustTests.swift) | Open | 0% | — |
| [Tests/SearchTests/AlertCallTests.swift](Tests/SearchTests/AlertCallTests.swift) | Verified | 100% | All four release alert decision tests run in AlertCallTests.generated.cs. |
| [Tests/SearchTests/AllURLsRemovalTests.swift](Tests/SearchTests/AllURLsRemovalTests.swift) | Open | 0% | — |
| [Tests/SearchTests/AppSitesTests.swift](Tests/SearchTests/AppSitesTests.swift) | Open | 0% | — |
| [Tests/SearchTests/ApplePasswordsOfferTests.swift](Tests/SearchTests/ApplePasswordsOfferTests.swift) | macOS only | — | Test for an Apple-specific platform exclusion. |
| [Tests/SearchTests/ApplePasswordsRowTests.swift](Tests/SearchTests/ApplePasswordsRowTests.swift) | macOS only | — | Test for an Apple-specific platform exclusion. |
| [Tests/SearchTests/ApplePasswordsTests.swift](Tests/SearchTests/ApplePasswordsTests.swift) | macOS only | — | Test for an Apple-specific platform exclusion. |
| [Tests/SearchTests/ApplePasswordsVectors.swift](Tests/SearchTests/ApplePasswordsVectors.swift) | macOS only | — | Test for an Apple-specific platform exclusion. |
| [Tests/SearchTests/ArcAddressPillTests.swift](Tests/SearchTests/ArcAddressPillTests.swift) | Open | 0% | — |
| [Tests/SearchTests/ArcIconTests.swift](Tests/SearchTests/ArcIconTests.swift) | Verified | 100% | `ArcIconTests.generated.cs` runs all three Swift tests against the icon tables generated from v1.0.30. `ImportSidebarTests.cs` also opens Arc and Zen fixtures. |
| [Tests/SearchTests/ArcSidebarTests.swift](Tests/SearchTests/ArcSidebarTests.swift) | Open | 0% | — |
| [Tests/SearchTests/ArcToolbarTests.swift](Tests/SearchTests/ArcToolbarTests.swift) | Verified | 100% | ArcToolbarTests.cs and ArcToolbar.WindowsTests.cs cover the seven release cases, including translucent grounds, mid-gray contrast, logo rejection, title attachment and both address modes. |
| [Tests/SearchTests/ArchiveTests.swift](Tests/SearchTests/ArchiveTests.swift) | Partial | 0% | ArchiveTests.cs, TabCloseTests.cs and SleepFrontTests.cs exercise expiry, deduplication, clearing, exemptions, split retirement and recovery. Additional session and timing cases remain. |
| [Tests/SearchTests/AtRestTests.swift](Tests/SearchTests/AtRestTests.swift) | Partial | 0% | AtRestTests.cs and AtRest.WindowsTests.cs cover registrable domains, ports, loopback HTTP, look-alikes, file names and hover presentation. |
| [Tests/SearchTests/AutoplayChoiceTests.swift](Tests/SearchTests/AutoplayChoiceTests.swift) | Verified | 100% | AutoplayChoiceTests.cs checks the release default, migration, persisted choices and which media must wait. |
| [Tests/SearchTests/BackupsWipeStrayTests.swift](Tests/SearchTests/BackupsWipeStrayTests.swift) | Open | 0% | — |
| [Tests/SearchTests/BarFolderIconsTests.swift](Tests/SearchTests/BarFolderIconsTests.swift) | Open | 0% | — |
| [Tests/SearchTests/BenchAuthorizationTests.swift](Tests/SearchTests/BenchAuthorizationTests.swift) | Open | 0% | — |
| [Tests/SearchTests/BenchOpenStoreTests.swift](Tests/SearchTests/BenchOpenStoreTests.swift) | Open | 0% | — |
| [Tests/SearchTests/BlankAheadTests.swift](Tests/SearchTests/BlankAheadTests.swift) | Open | 0% | — |
| [Tests/SearchTests/BlockedPopupsTests.swift](Tests/SearchTests/BlockedPopupsTests.swift) | Verified | 100% | BlockedPopupsTests.cs and WebsitePopupTests.cs cover distinct requests, gesture spending and middle clicks, site and frame boundaries, persisted versus private exceptions, navigation reset and opener-free WebView2 tabs. |
| [Tests/SearchTests/BookmarkAllTabsTests.swift](Tests/SearchTests/BookmarkAllTabsTests.swift) | Verified | 100% | BookmarkAllTabsTests.cs covers captured order, duplicates, profile ownership and filtering private or internal pages. |
| [Tests/SearchTests/BookmarkExtensionsDoorTests.swift](Tests/SearchTests/BookmarkExtensionsDoorTests.swift) | Open | 0% | — |
| [Tests/SearchTests/BookmarkFolderMemoryTests.swift](Tests/SearchTests/BookmarkFolderMemoryTests.swift) | Verified | 100% | BookmarkFolderMemoryTests.cs checks all four cases, including background tabs, typed new-tab addresses, last folder and profile isolation. |
| [Tests/SearchTests/BookmarkIconArrivalTests.swift](Tests/SearchTests/BookmarkIconArrivalTests.swift) | Open | 0% | — |
| [Tests/SearchTests/BookmarkMenuEverywhereTests.swift](Tests/SearchTests/BookmarkMenuEverywhereTests.swift) | Partial | 0% | BookmarkMenuEverywhereTests.cs checks top-level eligibility and cross-view moves. More WPF interaction checks remain. |
| [Tests/SearchTests/BookmarkOutlineNamesTests.swift](Tests/SearchTests/BookmarkOutlineNamesTests.swift) | Partial | 0% | BookmarkOutlineNamesTests.cs checks the stored projection. An editable WPF outline check remains. |
| [Tests/SearchTests/BookmarksAfterHistoryTests.swift](Tests/SearchTests/BookmarksAfterHistoryTests.swift) | Verified | 100% | BookmarksAfterHistoryTests.cs checks order, reservation and deduplication. ReturnTakesTopTests.cs checks the searchable control and saved preference. |
| [Tests/SearchTests/BookmarksBarFoldTests.swift](Tests/SearchTests/BookmarksBarFoldTests.swift) | Verified | 100% | BookmarksBarFoldTests.cs reproduces the release layout checks for the folded sidebar, toolbar and blank tabs. |
| [Tests/SearchTests/BookmarksBarMenuTests.swift](Tests/SearchTests/BookmarksBarMenuTests.swift) | Partial | 0% | BookmarksBarMenuTests.cs covers foreground private tabs, grouped opening and Split View with the release defaults. Disabled command variants remain. |
| [Tests/SearchTests/BookmarksBarUnderStripTests.swift](Tests/SearchTests/BookmarksBarUnderStripTests.swift) | Partial | 0% | BookmarksBarMenuTests.cs checks the bar appears below a horizontal tab strip. Compact and full-screen variants remain. |
| [Tests/SearchTests/BookmarksExportTests.swift](Tests/SearchTests/BookmarksExportTests.swift) | Verified | 100% | BookmarksExportTests.cs and BookmarksTests.cs cover the ten release cases, including empty exports, duplicate folder labels, HTML round trips, five backups, replacement warnings and profile naming. |
| [Tests/SearchTests/BrowserDiscoveryTests.swift](Tests/SearchTests/BrowserDiscoveryTests.swift) | Open | 0% | — |
| [Tests/SearchTests/BrowserImportBoundaryTests.swift](Tests/SearchTests/BrowserImportBoundaryTests.swift) | Open | 0% | — |
| [Tests/SearchTests/BrowserViewConstraintsTests.swift](Tests/SearchTests/BrowserViewConstraintsTests.swift) | Open | 0% | — |
| [Tests/SearchTests/CaptivePortalTests.swift](Tests/SearchTests/CaptivePortalTests.swift) | Verified | 100% | CaptivePortalTests.cs checks gateway failures, public names and the sign-in fallback. CaptivePortal.WindowsTests.cs exercises the OS status adapter and the WPF prompt. |
| [Tests/SearchTests/CaptureChoicesTests.swift](Tests/SearchTests/CaptureChoicesTests.swift) | Open | 0% | — |
| [Tests/SearchTests/CardFullScreenTests.swift](Tests/SearchTests/CardFullScreenTests.swift) | Partial | 0% | FullScreenEscapeTests.cs and InWindowFullScreenTests.cs check the default and card eligibility. The high refresh rate backing surface case has no Windows test yet. |
| [Tests/SearchTests/CertificateExceptionTests.swift](Tests/SearchTests/CertificateExceptionTests.swift) | Open | 0% | — |
| [Tests/SearchTests/ChromeThemeTests.swift](Tests/SearchTests/ChromeThemeTests.swift) | Open | 0% | — |
| [Tests/SearchTests/CleanLinkTests.swift](Tests/SearchTests/CleanLinkTests.swift) | Partial | 0% | `Tests/HistoryRegression/LibraryTests.cs` ports selected clean-link and blocker cases. |
| [Tests/SearchTests/ClearBrowsingDataTests.swift](Tests/SearchTests/ClearBrowsingDataTests.swift) | Open | 0% | — |
| [Tests/SearchTests/ClearHistorySpanTests.swift](Tests/SearchTests/ClearHistorySpanTests.swift) | Partial | 0% | ClearHistorySpanTests.cs covers cutoff choices, affected visits and downloads. Archive deletion still needs end-to-end coverage. |
| [Tests/SearchTests/ClearRecentlyClosedTests.swift](Tests/SearchTests/ClearRecentlyClosedTests.swift) | Partial | 0% | ClearRecentlyClosedTests.cs covers date cutoffs and profiles. Swift per-space history clearing remains. |
| [Tests/SearchTests/CloseBothTests.swift](Tests/SearchTests/CloseBothTests.swift) | Open | 0% | — |
| [Tests/SearchTests/CloseClickTests.swift](Tests/SearchTests/CloseClickTests.swift) | Open | 0% | — |
| [Tests/SearchTests/CloseKeysTests.swift](Tests/SearchTests/CloseKeysTests.swift) | Verified | 100% | CloseKeysTests.cs and TabCommandsTests.cs check the last page, other spaces, address field, grouped and selected tabs, and pinned pages. |
| [Tests/SearchTests/CloseTabsBelowTests.swift](Tests/SearchTests/CloseTabsBelowTests.swift) | Partial | 0% | CloseTabsBelowTests.cs exercises adjacent tabs, bulk undo, group and split restoration and Clear. Additional display orders and document review cases remain. |
| [Tests/SearchTests/ClosedRowKeyTests.swift](Tests/SearchTests/ClosedRowKeyTests.swift) | Open | 0% | — |
| [Tests/SearchTests/ClosedTabQuestionTests.swift](Tests/SearchTests/ClosedTabQuestionTests.swift) | Open | 0% | — |
| [Tests/SearchTests/ClosedWindowsHistoryTests.swift](Tests/SearchTests/ClosedWindowsHistoryTests.swift) | Verified | 100% | ClosedWindowsHistoryTests.cs verifies window snapshots, ordering, profile filtering, pinned restoration and cutoff rules. |
| [Tests/SearchTests/ColumnCarryTests.swift](Tests/SearchTests/ColumnCarryTests.swift) | Open | 0% | — |
| [Tests/SearchTests/ColumnCoverHoverTests.swift](Tests/SearchTests/ColumnCoverHoverTests.swift) | Open | 0% | — |
| [Tests/SearchTests/ColumnDragPaceTests.swift](Tests/SearchTests/ColumnDragPaceTests.swift) | Open | 0% | — |
| [Tests/SearchTests/ColumnDragTests.swift](Tests/SearchTests/ColumnDragTests.swift) | Open | 0% | — |
| [Tests/SearchTests/ColumnMenuReopenTests.swift](Tests/SearchTests/ColumnMenuReopenTests.swift) | Open | 0% | — |
| [Tests/SearchTests/ColumnWindowTests.swift](Tests/SearchTests/ColumnWindowTests.swift) | Verified | 100% | ColumnWindowTests.generated.cs runs all four release geometry cases. |
| [Tests/SearchTests/CompositionReturnTests.swift](Tests/SearchTests/CompositionReturnTests.swift) | Open | 0% | — |
| [Tests/SearchTests/ContactFillTests.swift](Tests/SearchTests/ContactFillTests.swift) | Open | 0% | — |
| [Tests/SearchTests/CopyAddressTabTests.swift](Tests/SearchTests/CopyAddressTabTests.swift) | Verified | 100% | CopyAddressTabTests.cs and TabCommandsTests.cs verify front, background, selected and peek address ownership without changing selection. |
| [Tests/SearchTests/CrashCountTests.swift](Tests/SearchTests/CrashCountTests.swift) | Verified | 100% | CrashCountTests.generated.cs translates every test in this release fixture and exercises the compiled Windows implementation in xUnit. |
| [Tests/SearchTests/CrashLoopTests.swift](Tests/SearchTests/CrashLoopTests.swift) | Open | 0% | — |
| [Tests/SearchTests/CrxLengthTests.swift](Tests/SearchTests/CrxLengthTests.swift) | Open | 0% | — |
| [Tests/SearchTests/CustomFiltersTests.swift](Tests/SearchTests/CustomFiltersTests.swift) | Partial | 0% | `CustomFiltersTests.cs` covers URL validation, disabled and offline operation, stale refreshes, cancellation and atomic list changes. Compiled startup cache reuse remains. |
| [Tests/SearchTests/CutShortTests.swift](Tests/SearchTests/CutShortTests.swift) | Open | 0% | — |
| [Tests/SearchTests/DNSRetryTests.swift](Tests/SearchTests/DNSRetryTests.swift) | Open | 0% | — |
| [Tests/SearchTests/DataLossTests.swift](Tests/SearchTests/DataLossTests.swift) | Open | 0% | — |
| [Tests/SearchTests/DataPagesTests.swift](Tests/SearchTests/DataPagesTests.swift) | Open | 0% | — |
| [Tests/SearchTests/DefaultsOnTests.swift](Tests/SearchTests/DefaultsOnTests.swift) | Open | 0% | — |
| [Tests/SearchTests/DevModeTests.swift](Tests/SearchTests/DevModeTests.swift) | Verified | 100% | DevModeTests.cs and DevMode.WindowsTests.cs cover local hosts, automatic mode, saved and private overrides, cache state, shortcuts, Settings and the displayed address. |
| [Tests/SearchTests/DevTools/DevToolsFullElementsTests.swift](Tests/SearchTests/DevTools/DevToolsFullElementsTests.swift) | Open | 0% | — |
| [Tests/SearchTests/DevTools/DevToolsFullPerformanceTests.swift](Tests/SearchTests/DevTools/DevToolsFullPerformanceTests.swift) | Open | 0% | — |
| [Tests/SearchTests/DevTools/DevToolsFullTests.swift](Tests/SearchTests/DevTools/DevToolsFullTests.swift) | Open | 0% | — |
| [Tests/SearchTests/DevTools/DevToolsTests.swift](Tests/SearchTests/DevTools/DevToolsTests.swift) | Open | 0% | — |
| [Tests/SearchTests/DevTools/SourceMapStallTests.swift](Tests/SearchTests/DevTools/SourceMapStallTests.swift) | Open | 0% | — |
| [Tests/SearchTests/DevToolsStageFocusTests.swift](Tests/SearchTests/DevToolsStageFocusTests.swift) | Open | 0% | — |
| [Tests/SearchTests/DockMenuTests.swift](Tests/SearchTests/DockMenuTests.swift) | Open | 0% | — |
| [Tests/SearchTests/DownloadDragOutTests.swift](Tests/SearchTests/DownloadDragOutTests.swift) | Open | 0% | — |
| [Tests/SearchTests/DownloadFlightTests.swift](Tests/SearchTests/DownloadFlightTests.swift) | Verified | 100% | DownloadFlightTests.cs covers the release geometry and timing cases, with real folded download and completion checks in WindowsDownloadSmoke.cs. |
| [Tests/SearchTests/DownloadFoldersTests.swift](Tests/SearchTests/DownloadFoldersTests.swift) | Partial | 0% | DownloadFoldersTests.cs and WindowsDownloadSmoke.cs cover per-space, per-profile and global destinations, reset, invalidation and private isolation. Native dialog interaction is simulated. |
| [Tests/SearchTests/DownloadLifecycleTests.swift](Tests/SearchTests/DownloadLifecycleTests.swift) | Partial | 0% | DownloadLifecycleTests.cs, DownloadLifecycleRulesTests.cs and WindowsDownloadSmoke.cs exercise interruption, retry, duplicate suppression, private visibility, speed, address clearing and replacement paths. Full profile deletion coverage remains. |
| [Tests/SearchTests/DownloadReplaceTests.swift](Tests/SearchTests/DownloadReplaceTests.swift) | Open | 0% | — |
| [Tests/SearchTests/DownloadTwiceTests.swift](Tests/SearchTests/DownloadTwiceTests.swift) | Partial | 0% | The sibling C# suite covers URL matching, in-progress precedence, history deletion, and defaults. WindowsDownloadSmoke.cs checks repeated active and completed downloads. The cross-profile scenario needs a regression. |
| [Tests/SearchTests/DownloadsAnchorTests.swift](Tests/SearchTests/DownloadsAnchorTests.swift) | Open | 0% | — |
| [Tests/SearchTests/DownloadsOpeningTests.swift](Tests/SearchTests/DownloadsOpeningTests.swift) | Partial | 0% | The desktop smoke test exercises all presentation modes, the default show shortcut, a custom side-panel shortcut, and button dismissal. Precise placement and small-window geometry checks remain. |
| [Tests/SearchTests/DragStripDoubleClickTests.swift](Tests/SearchTests/DragStripDoubleClickTests.swift) | Open | 0% | — |
| [Tests/SearchTests/DropTextTests.swift](Tests/SearchTests/DropTextTests.swift) | Open | 0% | — |
| [Tests/SearchTests/DuplicateTabHistoryTests.swift](Tests/SearchTests/DuplicateTabHistoryTests.swift) | Open | 0% | — |
| [Tests/SearchTests/DuskApartTests.swift](Tests/SearchTests/DuskApartTests.swift) | Open | 0% | — |
| [Tests/SearchTests/DuskGoogleEditorsTests.swift](Tests/SearchTests/DuskGoogleEditorsTests.swift) | Open | 0% | — |
| [Tests/SearchTests/DuskSwitchTests.swift](Tests/SearchTests/DuskSwitchTests.swift) | Verified | 100% | windows_tables.py imports the pinned colour engine. DuskSwitchTests.WindowsTests.cs and Glass.WindowsTests.cs verify real page adaptation, pause, frames, private isolation and transparent paper. |
| [Tests/SearchTests/EmailTypoTests.swift](Tests/SearchTests/EmailTypoTests.swift) | Partial | 0% | Three of four methods run in EmailTypoTests.generated.cs. Direct transposition-distance checks remain. |
| [Tests/SearchTests/EmptyHalfOpenTabsTests.swift](Tests/SearchTests/EmptyHalfOpenTabsTests.swift) | Open | 0% | — |
| [Tests/SearchTests/EngineSuggestTests.swift](Tests/SearchTests/EngineSuggestTests.swift) | Verified | 100% | EngineSuggestTests.cs and SiteSearchTests.cs exercise the release parser, eight engines, custom HTTPS and test-only loopback, privacy, site chips, keywords and query history. ReturnTakesTopTests.cs selects a response in WPF. |
| [Tests/SearchTests/EscapeBlankBackTests.swift](Tests/SearchTests/EscapeBlankBackTests.swift) | Open | 0% | — |
| [Tests/SearchTests/ExtensionClipboardTests.swift](Tests/SearchTests/ExtensionClipboardTests.swift) | Open | 0% | — |
| [Tests/SearchTests/ExtensionDownloadNameTests.swift](Tests/SearchTests/ExtensionDownloadNameTests.swift) | Open | 0% | — |
| [Tests/SearchTests/ExtensionDownloadPageTests.swift](Tests/SearchTests/ExtensionDownloadPageTests.swift) | Open | 0% | — |
| [Tests/SearchTests/ExtensionErrorsTests.swift](Tests/SearchTests/ExtensionErrorsTests.swift) | Open | 0% | — |
| [Tests/SearchTests/ExtensionExternalTests.swift](Tests/SearchTests/ExtensionExternalTests.swift) | Open | 0% | — |
| [Tests/SearchTests/ExtensionFetchTests.swift](Tests/SearchTests/ExtensionFetchTests.swift) | Open | 0% | — |
| [Tests/SearchTests/ExtensionFileAccessTests.swift](Tests/SearchTests/ExtensionFileAccessTests.swift) | Open | 0% | — |
| [Tests/SearchTests/ExtensionFolderLinkTests.swift](Tests/SearchTests/ExtensionFolderLinkTests.swift) | Open | 0% | — |
| [Tests/SearchTests/ExtensionIdentityShimTests.swift](Tests/SearchTests/ExtensionIdentityShimTests.swift) | Open | 0% | — |
| [Tests/SearchTests/ExtensionKeyWebKitTakesTests.swift](Tests/SearchTests/ExtensionKeyWebKitTakesTests.swift) | Open | 0% | — |
| [Tests/SearchTests/ExtensionLimitsTests.swift](Tests/SearchTests/ExtensionLimitsTests.swift) | Open | 0% | — |
| [Tests/SearchTests/ExtensionLoadRaceTests.swift](Tests/SearchTests/ExtensionLoadRaceTests.swift) | Open | 0% | — |
| [Tests/SearchTests/ExtensionNativePermissionTests.swift](Tests/SearchTests/ExtensionNativePermissionTests.swift) | Open | 0% | — |
| [Tests/SearchTests/ExtensionOptionalGrantsTests.swift](Tests/SearchTests/ExtensionOptionalGrantsTests.swift) | Open | 0% | — |
| [Tests/SearchTests/ExtensionPACTests.swift](Tests/SearchTests/ExtensionPACTests.swift) | Open | 0% | — |
| [Tests/SearchTests/ExtensionPagePolicyTests.swift](Tests/SearchTests/ExtensionPagePolicyTests.swift) | Open | 0% | — |
| [Tests/SearchTests/ExtensionPageScriptTests.swift](Tests/SearchTests/ExtensionPageScriptTests.swift) | Open | 0% | — |
| [Tests/SearchTests/ExtensionPeekPrivacyTests.swift](Tests/SearchTests/ExtensionPeekPrivacyTests.swift) | Open | 0% | — |
| [Tests/SearchTests/ExtensionPermissionQueryTests.swift](Tests/SearchTests/ExtensionPermissionQueryTests.swift) | Open | 0% | — |
| [Tests/SearchTests/ExtensionPinOrderTests.swift](Tests/SearchTests/ExtensionPinOrderTests.swift) | Verified | 100% | ExtensionPinOrderTests.generated.cs runs the seven v1.0.30 ordering tests. ExtensionPinOrderTests.cs checks drags, short moves and taps with both tile sizes and saves profile order. |
| [Tests/SearchTests/ExtensionPinnedTabTests.swift](Tests/SearchTests/ExtensionPinnedTabTests.swift) | Open | 0% | — |
| [Tests/SearchTests/ExtensionPopupMultiwindowTests.swift](Tests/SearchTests/ExtensionPopupMultiwindowTests.swift) | Open | 0% | — |
| [Tests/SearchTests/ExtensionPopupSizingTests.swift](Tests/SearchTests/ExtensionPopupSizingTests.swift) | Partial | 0% | ExtensionPagesTests.cs and ExtensionPopupSizingTests.cs cover bounds, removal, fixed scrollbars, flexible and delayed content and the 800 by 600 cap. Quirks mode and both scroll styles still need a Windows comparison. |
| [Tests/SearchTests/ExtensionPopupWindowTests.swift](Tests/SearchTests/ExtensionPopupWindowTests.swift) | Open | 0% | — |
| [Tests/SearchTests/ExtensionPortTests.swift](Tests/SearchTests/ExtensionPortTests.swift) | Open | 0% | — |
| [Tests/SearchTests/ExtensionProxyTests.swift](Tests/SearchTests/ExtensionProxyTests.swift) | Open | 0% | — |
| [Tests/SearchTests/ExtensionRuleRedirectTests.swift](Tests/SearchTests/ExtensionRuleRedirectTests.swift) | Open | 0% | — |
| [Tests/SearchTests/ExtensionSandboxTests.swift](Tests/SearchTests/ExtensionSandboxTests.swift) | Open | 0% | — |
| [Tests/SearchTests/ExtensionScriptingTests.swift](Tests/SearchTests/ExtensionScriptingTests.swift) | Open | 0% | — |
| [Tests/SearchTests/ExtensionShimGateTests.swift](Tests/SearchTests/ExtensionShimGateTests.swift) | Open | 0% | — |
| [Tests/SearchTests/ExtensionSiteAccessTests.swift](Tests/SearchTests/ExtensionSiteAccessTests.swift) | Partial | 0% | Windows tests cover manifest hosts, wildcard patterns, script exclusions and native extension enablement on local pages. Site-specific grants remain. |
| [Tests/SearchTests/ExtensionSiteGrantTests.swift](Tests/SearchTests/ExtensionSiteGrantTests.swift) | Partial | 0% | Windows tests cover manifest hosts, wildcard patterns, script exclusions and native extension enablement on local pages. Site-specific grants remain. |
| [Tests/SearchTests/ExtensionSitePatternsTests.swift](Tests/SearchTests/ExtensionSitePatternsTests.swift) | Partial | 0% | Windows tests cover manifest hosts, wildcard patterns, script exclusions and native extension enablement on local pages. Site-specific grants remain. |
| [Tests/SearchTests/ExtensionStaticHeaderRulesTests.swift](Tests/SearchTests/ExtensionStaticHeaderRulesTests.swift) | Open | 0% | — |
| [Tests/SearchTests/ExtensionUpdateTests.swift](Tests/SearchTests/ExtensionUpdateTests.swift) | Open | 0% | — |
| [Tests/SearchTests/ExtensionWakeInjectTests.swift](Tests/SearchTests/ExtensionWakeInjectTests.swift) | Open | 0% | — |
| [Tests/SearchTests/ExtensionWatchShimTests.swift](Tests/SearchTests/ExtensionWatchShimTests.swift) | Open | 0% | — |
| [Tests/SearchTests/ExtensionWatchTests.swift](Tests/SearchTests/ExtensionWatchTests.swift) | Open | 0% | — |
| [Tests/SearchTests/ExtensionWorkerLinkTests.swift](Tests/SearchTests/ExtensionWorkerLinkTests.swift) | Open | 0% | — |
| [Tests/SearchTests/ExtensionWorkerPortTests.swift](Tests/SearchTests/ExtensionWorkerPortTests.swift) | Open | 0% | — |
| [Tests/SearchTests/ExtensionWorkerRestartsTests.swift](Tests/SearchTests/ExtensionWorkerRestartsTests.swift) | Open | 0% | — |
| [Tests/SearchTests/ExtensionsAtAddressTests.swift](Tests/SearchTests/ExtensionsAtAddressTests.swift) | Open | 0% | — |
| [Tests/SearchTests/ExtensionsAtTopTests.swift](Tests/SearchTests/ExtensionsAtTopTests.swift) | Open | 0% | — |
| [Tests/SearchTests/FaviconMemoryTests.swift](Tests/SearchTests/FaviconMemoryTests.swift) | Partial | 0% | FaviconMemory.WindowsTests.cs checks a live icon change, clearing one profile while keeping open pages, late responses and size limits with or without a declared length. Private redraw after eviction remains. |
| [Tests/SearchTests/FetchEntryTests.swift](Tests/SearchTests/FetchEntryTests.swift) | Open | 0% | — |
| [Tests/SearchTests/FieldFinishTests.swift](Tests/SearchTests/FieldFinishTests.swift) | Verified | 100% | FieldFinishTests.cs checks completion matches, canonical destinations and host exclusions. LauncherTests.cs checks the original www destination and Shift+Enter with and without a separate engine. |
| [Tests/SearchTests/FileChoiceTests.swift](Tests/SearchTests/FileChoiceTests.swift) | Open | 0% | — |
| [Tests/SearchTests/FileReadRootTests.swift](Tests/SearchTests/FileReadRootTests.swift) | Open | 0% | — |
| [Tests/SearchTests/FilterResponsesTests.swift](Tests/SearchTests/FilterResponsesTests.swift) | Partial | 0% | `FilterResponsesTests.cs` and `WindowsFilterSmoke.cs` exercise conditional and direct rules, local MIME types, Fetch methods, XHR, site exceptions and pauses. Conflicting responses still need an end-to-end check. |
| [Tests/SearchTests/FilterRulesTests.swift](Tests/SearchTests/FilterRulesTests.swift) | Partial | 0% | `FilterRulesTests.cs` exercises anchors, resource constraints, wildcards, regular expressions, unsupported input and list caps. Larger fixture and WebView2 match tests remain. |
| [Tests/SearchTests/FilterRulesWebKitMatchTests.swift](Tests/SearchTests/FilterRulesWebKitMatchTests.swift) | Open | 0% | — |
| [Tests/SearchTests/FindReturnTests.swift](Tests/SearchTests/FindReturnTests.swift) | Verified | 100% | FindReturnTests.cs verifies Return, Shift+Return and the no-event default, plus field sizing for narrow panes. |
| [Tests/SearchTests/FindStageTests.swift](Tests/SearchTests/FindStageTests.swift) | Verified | 100% | FindStageTests.cs exercises status changes, close-button hit testing, caret retention, focus movement between two WebView2 panes and preserving the query. |
| [Tests/SearchTests/FloatDisplaysTests.swift](Tests/SearchTests/FloatDisplaysTests.swift) | Partial | 0% | FloatControls.WindowsTests.cs and the resize fixtures exercise native player geometry, docking and edge constraints. Physical devices and desktop transitions need validation. |
| [Tests/SearchTests/FloatResizeTests.swift](Tests/SearchTests/FloatResizeTests.swift) | Partial | 0% | FloatControls.WindowsTests.cs and the resize fixtures exercise native player geometry, docking and edge constraints. Physical devices and desktop transitions need validation. |
| [Tests/SearchTests/FloatUnseenTests.swift](Tests/SearchTests/FloatUnseenTests.swift) | Partial | 0% | FloatUnseenTests.cs checks automatic and explicit floating with a real local video, returning to a split or another space, compact mode and same-origin frames. Timing and system picture-in-picture cases remain. |
| [Tests/SearchTests/FloatingAddressCommandTests.swift](Tests/SearchTests/FloatingAddressCommandTests.swift) | Verified | 100% | FloatingAddressCommandTests.cs checks Ctrl+L and click independently in three layouts, settings search, enablement, defaults and persistence in the Windows desktop suite. |
| [Tests/SearchTests/FloatingSidebarShortcutTests.swift](Tests/SearchTests/FloatingSidebarShortcutTests.swift) | Open | 0% | — |
| [Tests/SearchTests/FoldDwellTests.swift](Tests/SearchTests/FoldDwellTests.swift) | Verified | 100% | Seven release methods translated into FoldDwellTests.generated.cs plus the adjacent-display case in FoldDwellTests.cs. FoldIconsEdgeTests.cs checks page hit targets. |
| [Tests/SearchTests/FoldFlingTests.swift](Tests/SearchTests/FoldFlingTests.swift) | Verified | 100% | Four Swift geometry cases run in `FoldFlingTests.generated.cs`. `FoldFlingTests.cs` tests the monitor boundary and negative monitor coordinates. |
| [Tests/SearchTests/FoldGlassTests.swift](Tests/SearchTests/FoldGlassTests.swift) | macOS only | — | Test for an Apple-specific platform exclusion. |
| [Tests/SearchTests/FoldIconsEdgeTests.swift](Tests/SearchTests/FoldIconsEdgeTests.swift) | Partial | 0% | FoldIconsEdgeTests.cs tests Ctrl+S, compact titles over a fixed page, opt-out, both edges and interrupted slides. Exact icon tile positions and additional folded state changes remain. |
| [Tests/SearchTests/FoldIconsSwitchTests.swift](Tests/SearchTests/FoldIconsSwitchTests.swift) | Open | 0% | — |
| [Tests/SearchTests/FoldStaysPutTests.swift](Tests/SearchTests/FoldStaysPutTests.swift) | Verified | 100% | `FoldStaysPutTests.generated.cs` covers all five edge policies. `WindowsTabsSmoke.cs` toggles the setting and verifies Ctrl+S folding and restoring. |
| [Tests/SearchTests/FoldTitleTests.swift](Tests/SearchTests/FoldTitleTests.swift) | Verified | 100% | FoldTitleTests.generated.cs runs all three release cases against the automatically translated Browser.foldTitle used in the main menu. |
| [Tests/SearchTests/FoldedColumnDragTests.swift](Tests/SearchTests/FoldedColumnDragTests.swift) | Open | 0% | — |
| [Tests/SearchTests/FollowFileTests.swift](Tests/SearchTests/FollowFileTests.swift) | Open | 0% | — |
| [Tests/SearchTests/FormFieldCorpusTests.swift](Tests/SearchTests/FormFieldCorpusTests.swift) | Open | 0% | — |
| [Tests/SearchTests/FormFrameTests.swift](Tests/SearchTests/FormFrameTests.swift) | Open | 0% | — |
| [Tests/SearchTests/FormRelayOriginTests.swift](Tests/SearchTests/FormRelayOriginTests.swift) | Verified | 100% | FormRelayOriginTests.generated.cs translates every test in this release fixture and exercises the compiled Windows implementation in xUnit. |
| [Tests/SearchTests/FrameZoomTests.swift](Tests/SearchTests/FrameZoomTests.swift) | Verified | 100% | FrameZoomTests.cs verifies CSS metrics and real WebView2 screenshot pixel positions at 90 and 110 percent, including frames created while hidden. |
| [Tests/SearchTests/FreshAgainTests.swift](Tests/SearchTests/FreshAgainTests.swift) | Verified | 100% | FreshAgainTests.cs exercises the release scenario plus one-step recovery, prior selection and parked spaces. |
| [Tests/SearchTests/FullScreenLightsTests.swift](Tests/SearchTests/FullScreenLightsTests.swift) | Partial | 0% | InWindowFullScreenTests.cs covers positions, suppression, minimize state, exit and returning video to its pane. Native Mac event routing differs. |
| [Tests/SearchTests/FullScreenReturnTests.swift](Tests/SearchTests/FullScreenReturnTests.swift) | Partial | 0% | InWindowFullScreenTests.cs exercises browser controls, a detached video and returning it to the original pane. Additional macOS window lifecycle and foreground cases need Windows coverage. |
| [Tests/SearchTests/FullScreenRevealRebindTests.swift](Tests/SearchTests/FullScreenRevealRebindTests.swift) | Open | 0% | — |
| [Tests/SearchTests/FullScreenTitleTests.swift](Tests/SearchTests/FullScreenTitleTests.swift) | Verified | 100% | FullScreenTitleTests.generated.cs covers title fallbacks. InWindowFullScreenTests.cs reads the actual playback HWND and checks sibling isolation. |
| [Tests/SearchTests/FullScreenTransitionTests.swift](Tests/SearchTests/FullScreenTransitionTests.swift) | Open | 0% | — |
| [Tests/SearchTests/GeckoTabsTests.swift](Tests/SearchTests/GeckoTabsTests.swift) | Open | 0% | — |
| [Tests/SearchTests/GlassColumnEdgeTests.swift](Tests/SearchTests/GlassColumnEdgeTests.swift) | macOS only | — | Test for an Apple-specific platform exclusion. |
| [Tests/SearchTests/GlassPanesTests.swift](Tests/SearchTests/GlassPanesTests.swift) | macOS only | — | Test for an Apple-specific platform exclusion. |
| [Tests/SearchTests/GroundedMenuTests.swift](Tests/SearchTests/GroundedMenuTests.swift) | Open | 0% | — |
| [Tests/SearchTests/GroupCommandLinksTests.swift](Tests/SearchTests/GroupCommandLinksTests.swift) | Verified | 100% | `GroupCommandLinksTests.cs` covers Ctrl-click, Ctrl+Shift-click, split partners, existing groups and excluded pins and private pages. `WindowsTabsSmoke.cs` clicks a real WebView2 link. |
| [Tests/SearchTests/GroupCrossClosesTests.swift](Tests/SearchTests/GroupCrossClosesTests.swift) | Open | 0% | — |
| [Tests/SearchTests/GroupHeadingDropTests.swift](Tests/SearchTests/GroupHeadingDropTests.swift) | Open | 0% | — |
| [Tests/SearchTests/GroupPeekTests.swift](Tests/SearchTests/GroupPeekTests.swift) | Partial | 0% | `GroupPeekTests.cs` checks enabled, collapsed, removed, nested, top layout, recency and ties. Renaming and foreground window scenarios remain. |
| [Tests/SearchTests/GroupWindowTests.swift](Tests/SearchTests/GroupWindowTests.swift) | Open | 0% | — |
| [Tests/SearchTests/HTTPAuthPageHostTests.swift](Tests/SearchTests/HTTPAuthPageHostTests.swift) | Verified | 100% | HTTPAuthPageHostTests.generated.cs translates every test in this release fixture and exercises the compiled Windows implementation in xUnit. |
| [Tests/SearchTests/HTTPAuthenticationTests.swift](Tests/SearchTests/HTTPAuthenticationTests.swift) | Open | 0% | — |
| [Tests/SearchTests/HTTPSFirstLocalTests.swift](Tests/SearchTests/HTTPSFirstLocalTests.swift) | Verified | 100% | HTTPSFirstLocalTests.cs verifies local names, LAN addresses and public web upgrades. |
| [Tests/SearchTests/HTTPSGuessTests.swift](Tests/SearchTests/HTTPSGuessTests.swift) | Partial | 0% | Explicit HTTPS stays HTTPS. WebView2 distinguishes connection refusals but generic handshake failures keep their original error page to protect TLS. |
| [Tests/SearchTests/HandoffTests.swift](Tests/SearchTests/HandoffTests.swift) | macOS only | — | Test for an Apple-specific platform exclusion. |
| [Tests/SearchTests/HelmAlignTests.swift](Tests/SearchTests/HelmAlignTests.swift) | Open | 0% | — |
| [Tests/SearchTests/HiddenPanelTests.swift](Tests/SearchTests/HiddenPanelTests.swift) | Verified | 100% | HiddenPanelTests.cs checks initial placement and drag bounds. The WebView2 test restores an individual row and clears the site. |
| [Tests/SearchTests/HidePatternTests.swift](Tests/SearchTests/HidePatternTests.swift) | Verified | 100% | HidePatternTests.cs and CurtainTests.cs exercise class selection, exclusions for generated class names, the class limit, matching and undo. |
| [Tests/SearchTests/HistoryBatchRemovalTests.swift](Tests/SearchTests/HistoryBatchRemovalTests.swift) | Verified | 100% | HistoryBatchRemovalTests.cs checks removing many selected keys and keeping unrelated visits with the synchronous loader. |
| [Tests/SearchTests/HistoryCapTests.swift](Tests/SearchTests/HistoryCapTests.swift) | Verified | 100% | HistoryCapTests.cs checks both retention limits, newest and frequent pages, ranking and score decay. |
| [Tests/SearchTests/HistoryClickTests.swift](Tests/SearchTests/HistoryClickTests.swift) | Verified | 100% | HistoryClickTests.cs uses a WebView2 window to exercise click, background and foreground commands. |
| [Tests/SearchTests/HistoryExportTests.swift](Tests/SearchTests/HistoryExportTests.swift) | Verified | 100% | HistoryExportTests.cs exercises all seven release transfer cases against the profile library. |
| [Tests/SearchTests/HistoryLoadingTests.swift](Tests/SearchTests/HistoryLoadingTests.swift) | Open | 0% | — |
| [Tests/SearchTests/HistoryMenuKeysTests.swift](Tests/SearchTests/HistoryMenuKeysTests.swift) | Open | 0% | — |
| [Tests/SearchTests/HistoryMultiSelectTests.swift](Tests/SearchTests/HistoryMultiSelectTests.swift) | Verified | 100% | HistoryPickTests.cs covers ordered selections, Ctrl toggles, Shift ranges, keyboard movement and surviving results. |
| [Tests/SearchTests/HistoryQuitTests.swift](Tests/SearchTests/HistoryQuitTests.swift) | Open | 0% | — |
| [Tests/SearchTests/HistoryRemovalSuggestionTests.swift](Tests/SearchTests/HistoryRemovalSuggestionTests.swift) | Partial | 0% | HistoryBatchRemovalTests.cs checks that removed visits disappear from suggestions. Cached favicon removal still needs coverage. |
| [Tests/SearchTests/HomeBackgroundSidebarTests.swift](Tests/SearchTests/HomeBackgroundSidebarTests.swift) | Verified | 100% | The HomeGrid, HomeTiles, HomeBackgroundSidebar and HomeFieldTuning xUnit fixtures cover layout, data limits and isolation. HomeTiles.WindowsTests.cs exercises the live WPF controls and page transitions. |
| [Tests/SearchTests/HomeFieldTuningTests.swift](Tests/SearchTests/HomeFieldTuningTests.swift) | Verified | 100% | The HomeGrid, HomeTiles, HomeBackgroundSidebar and HomeFieldTuning xUnit fixtures cover layout, data limits and isolation. HomeTiles.WindowsTests.cs exercises the live WPF controls and page transitions. |
| [Tests/SearchTests/HomeGridTests.swift](Tests/SearchTests/HomeGridTests.swift) | Verified | 100% | The HomeGrid, HomeTiles, HomeBackgroundSidebar and HomeFieldTuning xUnit fixtures cover layout, data limits and isolation. HomeTiles.WindowsTests.cs exercises the live WPF controls and page transitions. |
| [Tests/SearchTests/HomeTilesTests.swift](Tests/SearchTests/HomeTilesTests.swift) | Verified | 100% | The HomeGrid, HomeTiles, HomeBackgroundSidebar and HomeFieldTuning xUnit fixtures cover layout, data limits and isolation. HomeTiles.WindowsTests.cs exercises the live WPF controls and page transitions. |
| [Tests/SearchTests/HostPipeTests.swift](Tests/SearchTests/HostPipeTests.swift) | Open | 0% | — |
| [Tests/SearchTests/HungPageReloadTests.swift](Tests/SearchTests/HungPageReloadTests.swift) | Open | 0% | — |
| [Tests/SearchTests/ICloudSyncTests.swift](Tests/SearchTests/ICloudSyncTests.swift) | macOS only | — | Test for an Apple-specific platform exclusion. |
| [Tests/SearchTests/IPhoneAskTests.swift](Tests/SearchTests/IPhoneAskTests.swift) | Open | 0% | — |
| [Tests/SearchTests/IconBackdropTests.swift](Tests/SearchTests/IconBackdropTests.swift) | Verified | 100% | IconBackdrop.Windows.cs, IconBackdropTests.cs and IconBackdrop.WindowsTests.cs check complete image decoding, changing icons, plate decisions, color fields and active rims across layouts. |
| [Tests/SearchTests/IconColumnTests.swift](Tests/SearchTests/IconColumnTests.swift) | Partial | 0% | IconCloseTests.cs exercises middle and corner placement, dwell and background closure with the Windows controls. Split tiles and pointer drag cases remain. |
| [Tests/SearchTests/ImageBackdropTests.swift](Tests/SearchTests/ImageBackdropTests.swift) | Open | 0% | — |
| [Tests/SearchTests/ImportFileTests.swift](Tests/SearchTests/ImportFileTests.swift) | Partial | 0% | ImportFileTests.cs covers HTML, ZIP, one-level directory scans, cancellation and merging while editing. Additional import types remain. |
| [Tests/SearchTests/ImportSidebarsTests.swift](Tests/SearchTests/ImportSidebarsTests.swift) | Partial | 0% | ImportSidebarsTests.cs and ZenImportTests.cs check synthetic browser files, WAL, malformed inputs and recovery formats. Profile discovery and protected Mac databases remain. |
| [Tests/SearchTests/InWindowFullScreenTests.swift](Tests/SearchTests/InWindowFullScreenTests.swift) | Verified | 100% | The fullscreen mode is available in WPF. FullScreenEscapeTests.cs and InWindowFullScreenTests.cs verify its preference, mutual exclusion and actual WebView2 entry and return. |
| [Tests/SearchTests/IncreasedContrastTests.swift](Tests/SearchTests/IncreasedContrastTests.swift) | Open | 0% | — |
| [Tests/SearchTests/InspectorDockTests.swift](Tests/SearchTests/InspectorDockTests.swift) | Verified | 100% | InspectorDockTests.cs, InspectorKeysTests.cs and Inspector.WindowsTests.cs cover dock constraints, focused Find keys and a live docked page. |
| [Tests/SearchTests/InspectorKeysTests.swift](Tests/SearchTests/InspectorKeysTests.swift) | Verified | 100% | InspectorDockTests.cs, InspectorKeysTests.cs and Inspector.WindowsTests.cs cover dock constraints, focused Find keys and a live docked page. |
| [Tests/SearchTests/InstalledListGuardTests.swift](Tests/SearchTests/InstalledListGuardTests.swift) | Open | 0% | — |
| [Tests/SearchTests/KeepAwakeTests.swift](Tests/SearchTests/KeepAwakeTests.swift) | Partial | 0% | KeepAwakeTests.cs covers exact domains, privacy, preferences and exemptions. The desktop test exercises kept tabs. Retirement and changes during pending checks need more coverage. |
| [Tests/SearchTests/KeptPictureTests.swift](Tests/SearchTests/KeptPictureTests.swift) | Open | 0% | — |
| [Tests/SearchTests/KeyLayoutTests.swift](Tests/SearchTests/KeyLayoutTests.swift) | Open | 0% | — |
| [Tests/SearchTests/KeywordAddressTests.swift](Tests/SearchTests/KeywordAddressTests.swift) | Verified | 100% | KeywordAddressTests.cs checks implicit HTTPS, existing schemes, empty input and invalid templates. |
| [Tests/SearchTests/LastTabNewTabTests.swift](Tests/SearchTests/LastTabNewTabTests.swift) | Partial | 0% | TabCloseParityTests.cs and TabCloseParity.WindowsTests.cs check last-tab retention, empty tabs, visible and hidden pins and Ctrl+W behavior. |
| [Tests/SearchTests/LaunchFocusTests.swift](Tests/SearchTests/LaunchFocusTests.swift) | Open | 0% | — |
| [Tests/SearchTests/LauncherTests.swift](Tests/SearchTests/LauncherTests.swift) | Verified | 100% | LauncherTests.cs exercises the Windows equivalents of registration, shortcut persistence, reserved keys, foreground options, focus return policy, and Enter selection in a native launcher. |
| [Tests/SearchTests/LightsTests.swift](Tests/SearchTests/LightsTests.swift) | Partial | 0% | SideBar.WindowsTests.cs and WindowsTabsSmoke.cs verify placement and caption activation. Rebinding and floating window cases remain. |
| [Tests/SearchTests/LikeArcTests.swift](Tests/SearchTests/LikeArcTests.swift) | Verified | 100% | LikeArcTests.cs exercises the complete list of changes, preserving non-default choices, repeat setup and undo. SettingsScrollKeptTests.cs verifies searches using arc, auto archive and peek. |
| [Tests/SearchTests/LinkChooserTests.swift](Tests/SearchTests/LinkChooserTests.swift) | Verified | 100% | LinkChooserTests.cs exercises the release model cases. LinkChooserPanelTests.cs tests live external link routing, space persistence and remembered rules. |
| [Tests/SearchTests/LiquidLensTests.swift](Tests/SearchTests/LiquidLensTests.swift) | Open | 0% | — |
| [Tests/SearchTests/LiquidPinTests.swift](Tests/SearchTests/LiquidPinTests.swift) | macOS only | — | Test for an Apple-specific platform exclusion. |
| [Tests/SearchTests/ListedPinsTilesTests.swift](Tests/SearchTests/ListedPinsTilesTests.swift) | Verified | 100% | `ListedPinsTilesTests.cs` covers defaults, uniform cells and nearest placement. `WindowsPinsSmoke.cs` exercises settings search and layout conditions. |
| [Tests/SearchTests/LittleKeepTests.swift](Tests/SearchTests/LittleKeepTests.swift) | Open | 0% | — |
| [Tests/SearchTests/LittleLinksDefaultTests.swift](Tests/SearchTests/LittleLinksDefaultTests.swift) | Verified | 100% | LittleLinksDefaultTests.cs verifies small windows for fresh profiles, tabs for existing profiles and both explicit choices across serialization. |
| [Tests/SearchTests/LittleTitleBarTests.swift](Tests/SearchTests/LittleTitleBarTests.swift) | Open | 0% | — |
| [Tests/SearchTests/LittleWindowCommandsTests.swift](Tests/SearchTests/LittleWindowCommandsTests.swift) | Open | 0% | — |
| [Tests/SearchTests/LittleWindowFrameTests.swift](Tests/SearchTests/LittleWindowFrameTests.swift) | Partial | 0% | LittleWindowFrameTests.cs and LittleWindow.WindowsTests.cs exercise remembered size, navigation, transfer and reopen. Physical screen changes remain untested. |
| [Tests/SearchTests/LiveFoldersTests.swift](Tests/SearchTests/LiveFoldersTests.swift) | Verified | 100% | `LiveFoldersTests.cs` covers RSS, Atom, RDF, titles, limits, identity, persistence, invalid posts and folder restrictions. `WindowsPinsSmoke.cs` checks anonymous discovery, folding, retained posts and opening links. |
| [Tests/SearchTests/LiveIconTests.swift](Tests/SearchTests/LiveIconTests.swift) | Open | 0% | — |
| [Tests/SearchTests/LocalDownloadServer.swift](Tests/SearchTests/LocalDownloadServer.swift) | Open | 0% | — |
| [Tests/SearchTests/LocalMarkdownPreviewTests.swift](Tests/SearchTests/LocalMarkdownPreviewTests.swift) | Verified | 100% | LocalMarkdownPreviewTests.cs, MarkdownDocumentTests.cs and MarkdownRoutingTests.cs exercise budget guards, file revisions, draft lifetime, remote responses and explicit attachments. |
| [Tests/SearchTests/LocalPageServer.swift](Tests/SearchTests/LocalPageServer.swift) | Open | 0% | — |
| [Tests/SearchTests/LocalServersTests.swift](Tests/SearchTests/LocalServersTests.swift) | Open | 0% | — |
| [Tests/SearchTests/LooseRowTests.swift](Tests/SearchTests/LooseRowTests.swift) | Open | 0% | — |
| [Tests/SearchTests/ManualBookmarkTests.swift](Tests/SearchTests/ManualBookmarkTests.swift) | Verified | 100% | ManualBookmarkTests.cs checks all three release cases, including invalid addresses, naming, normalization and keeping existing locations. |
| [Tests/SearchTests/MarkDownloadedTests.swift](Tests/SearchTests/MarkDownloadedTests.swift) | Open | 0% | — |
| [Tests/SearchTests/MarkdownDocumentTests.swift](Tests/SearchTests/MarkdownDocumentTests.swift) | Verified | 100% | LocalMarkdownPreviewTests.cs, MarkdownDocumentTests.cs and MarkdownRoutingTests.cs exercise budget guards, file revisions, draft lifetime, remote responses and explicit attachments. |
| [Tests/SearchTests/MarkdownRoutingTests.swift](Tests/SearchTests/MarkdownRoutingTests.swift) | Partial | 0% | MarkdownRoutingTests.cs uses real file links, back and forward, reload, Save As, invalid files, dropped documents, superseded opening and response guards. Additional races remain. |
| [Tests/SearchTests/MarkdownTests.swift](Tests/SearchTests/MarkdownTests.swift) | Verified | 100% | All 34 pinned XCTest cases run as generated xUnit tests in MarkdownTests.generated.cs. |
| [Tests/SearchTests/MediaKeysKeeperTests.swift](Tests/SearchTests/MediaKeysKeeperTests.swift) | Partial | 0% | MediaKeysKeeperTests.cs exercises the ten-second release, foreground hold, setting changes, playing priority, and track replacement. The Windows handoff uses system transport controls. |
| [Tests/SearchTests/MeetPiPTests.swift](Tests/SearchTests/MeetPiPTests.swift) | Partial | 0% | MeetPiPTests.cs limits call detection by origin and validates site settings, grounding and privacy. No live call is exercised. |
| [Tests/SearchTests/MenuBarOverPageTests.swift](Tests/SearchTests/MenuBarOverPageTests.swift) | Open | 0% | — |
| [Tests/SearchTests/MenuImagesTests.swift](Tests/SearchTests/MenuImagesTests.swift) | Open | 0% | — |
| [Tests/SearchTests/MessageCodeTargetTests.swift](Tests/SearchTests/MessageCodeTargetTests.swift) | Partial | 0% | MessageCodeTargetTests.cs and MessageCodeTarget.WindowsTests.cs cover target eligibility, stale documents, focus and selection through the real WebView2 edit menu with a synthetic clipboard. Direct OS suggestions and segmented fields remain. |
| [Tests/SearchTests/MovePickedTests.swift](Tests/SearchTests/MovePickedTests.swift) | Open | 0% | — |
| [Tests/SearchTests/MoveToSpaceFollowsTests.swift](Tests/SearchTests/MoveToSpaceFollowsTests.swift) | Open | 0% | — |
| [Tests/SearchTests/MutedTabRestoreTests.swift](Tests/SearchTests/MutedTabRestoreTests.swift) | Partial | 0% | `MutedTabRestoreTests.cs` covers grouped and individual undo, sleeping pages, legacy default and session restore. Saving automatically after a mute toggle still needs a standalone check. |
| [Tests/SearchTests/NamedTabReopenTests.swift](Tests/SearchTests/NamedTabReopenTests.swift) | Verified | 100% | `NamedTabReopenTests.cs` checks named and unnamed pages in single and batch reopen operations, including tab order. |
| [Tests/SearchTests/NarrowColumnTests.swift](Tests/SearchTests/NarrowColumnTests.swift) | Open | 0% | — |
| [Tests/SearchTests/NarrowStripTests.swift](Tests/SearchTests/NarrowStripTests.swift) | Verified | 100% | NarrowStripTests.cs and the desktop suite exercise persistence, release widths and thresholds, restoring titles with Ctrl+S and optional navigation versus Icons only. |
| [Tests/SearchTests/NativePiPTests.swift](Tests/SearchTests/NativePiPTests.swift) | Open | 0% | — |
| [Tests/SearchTests/NewTabAfterCurrentTests.swift](Tests/SearchTests/NewTabAfterCurrentTests.swift) | Verified | 100% | `NewTabAfterCurrentTests.cs` checks all positions, blank reuse, pins, groups and splits. `WindowsTabsSmoke.cs` tests the shortcut. |
| [Tests/SearchTests/NewTabAndEscapeTests.swift](Tests/SearchTests/NewTabAndEscapeTests.swift) | Verified | 100% | `NewTabAndEscapeTests.cs` covers both defaults, repeated launch and drafts. `WindowsTabsSmoke.cs` stops a real in-progress navigation. |
| [Tests/SearchTests/NewTabFieldFocusTests.swift](Tests/SearchTests/NewTabFieldFocusTests.swift) | Open | 0% | — |
| [Tests/SearchTests/NewTabsPrivateTests.swift](Tests/SearchTests/NewTabsPrivateTests.swift) | Verified | 100% | `NewTabsPrivateTests.cs` covers the default, regular blank replacement, retained drafts, grouped and split tabs, and closing the last page. `PrivateWindowTests.cs` moves typed text from Ctrl+L to private Ctrl+T. |
| [Tests/SearchTests/NoWindowsTests.swift](Tests/SearchTests/NoWindowsTests.swift) | Open | 0% | — |
| [Tests/SearchTests/NoisyRehomeTests.swift](Tests/SearchTests/NoisyRehomeTests.swift) | Open | 0% | — |
| [Tests/SearchTests/NotificationTabTests.swift](Tests/SearchTests/NotificationTabTests.swift) | Open | 0% | — |
| [Tests/SearchTests/OmniboxTransitionTests.swift](Tests/SearchTests/OmniboxTransitionTests.swift) | Open | 0% | — |
| [Tests/SearchTests/OneWindowFitTests.swift](Tests/SearchTests/OneWindowFitTests.swift) | Partial | 0% | OneWindow.WindowsTests.cs verifies window visibility and geometry, controller retention and switches in full screen. Intermediate transitions and mixed displays remain. |
| [Tests/SearchTests/OneWindowFullScreenTests.swift](Tests/SearchTests/OneWindowFullScreenTests.swift) | Partial | 0% | OneWindow.WindowsTests.cs verifies window visibility and geometry, controller retention and switches in full screen. Intermediate transitions and mixed displays remain. |
| [Tests/SearchTests/OneWindowGlideTests.swift](Tests/SearchTests/OneWindowGlideTests.swift) | Open | 0% | — |
| [Tests/SearchTests/OneWindowRehostTests.swift](Tests/SearchTests/OneWindowRehostTests.swift) | Partial | 0% | OneWindow.WindowsTests.cs verifies window visibility and geometry, controller retention and switches in full screen. Intermediate transitions and mixed displays remain. |
| [Tests/SearchTests/OneWindowSwipeTests.swift](Tests/SearchTests/OneWindowSwipeTests.swift) | Open | 0% | — |
| [Tests/SearchTests/OneWindowTests.swift](Tests/SearchTests/OneWindowTests.swift) | Partial | 0% | OneWindowTests.cs covers opt-in, legacy records, retention and restore. OneWindow.WindowsTests.cs handles profile changes. Virtual desktop transitions remain. |
| [Tests/SearchTests/OpenMenusTests.swift](Tests/SearchTests/OpenMenusTests.swift) | Open | 0% | — |
| [Tests/SearchTests/OpenedBehindNoticeTests.swift](Tests/SearchTests/OpenedBehindNoticeTests.swift) | Verified | 100% | OpenedBehindNoticeTests.cs runs all five release cases with WebView2 link clicks, checks activation, the folded state, suppressing notices and selecting the announced tab. |
| [Tests/SearchTests/OptInTests.swift](Tests/SearchTests/OptInTests.swift) | Verified | 100% | OptInTests.cs covers the release rules, email validation, request bodies, headers, failures and stored flags using an isolated HTTP handler. |
| [Tests/SearchTests/OptionClickTests.swift](Tests/SearchTests/OptionClickTests.swift) | Open | 0% | — |
| [Tests/SearchTests/OtherBrowsersTests.swift](Tests/SearchTests/OtherBrowsersTests.swift) | Partial | 0% | OtherBrowsers.cs reads registered Windows browsers. BookmarksBarMenuTests.cs and BookmarkNativeMenu.WindowsTests.cs verify offers, exclusions and intercepted handoff. Live external browser delivery remains. |
| [Tests/SearchTests/OwnPageMetricsTests.swift](Tests/SearchTests/OwnPageMetricsTests.swift) | Verified | 100% | OwnPageMetricsTests.generated.cs translates every test in this release fixture and exercises the compiled Windows implementation in xUnit. |
| [Tests/SearchTests/OwnPageMouseButtonsTests.swift](Tests/SearchTests/OwnPageMouseButtonsTests.swift) | Open | 0% | — |
| [Tests/SearchTests/OwnPageZoomTests.swift](Tests/SearchTests/OwnPageZoomTests.swift) | Partial | 0% | OwnPageZoomTests.cs and PageZoomTests.cs check site and default zoom controls, keyboard variants, Settings and other own pages, private isolation and live peeks. The space overview remains. |
| [Tests/SearchTests/PDFBehindFitTests.swift](Tests/SearchTests/PDFBehindFitTests.swift) | Open | 0% | — |
| [Tests/SearchTests/PDFExportTests.swift](Tests/SearchTests/PDFExportTests.swift) | Open | 0% | — |
| [Tests/SearchTests/PageDraftTests.swift](Tests/SearchTests/PageDraftTests.swift) | Open | 0% | — |
| [Tests/SearchTests/PageRoomSeenTests.swift](Tests/SearchTests/PageRoomSeenTests.swift) | Open | 0% | — |
| [Tests/SearchTests/PageSaveTests.swift](Tests/SearchTests/PageSaveTests.swift) | Open | 0% | — |
| [Tests/SearchTests/PairSeparateTests.swift](Tests/SearchTests/PairSeparateTests.swift) | Open | 0% | — |
| [Tests/SearchTests/PaneLayersGeometryTests.swift](Tests/SearchTests/PaneLayersGeometryTests.swift) | Open | 0% | — |
| [Tests/SearchTests/PanelFrameFallbackTests.swift](Tests/SearchTests/PanelFrameFallbackTests.swift) | Open | 0% | — |
| [Tests/SearchTests/PanelOwnSitesTests.swift](Tests/SearchTests/PanelOwnSitesTests.swift) | Verified | 100% | PanelOwnSitesTests.generated.cs checks four data rules. SidePanel.WindowsTests.cs saves the active page and rejects private pages. |
| [Tests/SearchTests/PasskeyAssertionTests.swift](Tests/SearchTests/PasskeyAssertionTests.swift) | Open | 0% | — |
| [Tests/SearchTests/PasskeyAttestationTests.swift](Tests/SearchTests/PasskeyAttestationTests.swift) | Open | 0% | — |
| [Tests/SearchTests/PasskeyDelegationTests.swift](Tests/SearchTests/PasskeyDelegationTests.swift) | Open | 0% | — |
| [Tests/SearchTests/PasskeyPageOriginTests.swift](Tests/SearchTests/PasskeyPageOriginTests.swift) | Verified | 100% | PasskeyPageOriginTests.generated.cs translates every test in this release fixture and exercises the compiled Windows implementation in xUnit. |
| [Tests/SearchTests/PasskeysOfferedTests.swift](Tests/SearchTests/PasskeysOfferedTests.swift) | Open | 0% | — |
| [Tests/SearchTests/PasswordOfferShapesTests.swift](Tests/SearchTests/PasswordOfferShapesTests.swift) | Open | 0% | — |
| [Tests/SearchTests/PasteAndGoTests.swift](Tests/SearchTests/PasteAndGoTests.swift) | Open | 0% | — |
| [Tests/SearchTests/PeekAddressTests.swift](Tests/SearchTests/PeekAddressTests.swift) | Partial | 0% | PeekStackTests.cs checks Ctrl+L inline and floating, Ctrl+K, repeated focus, Return, Escape and field ownership on tab switches. More layout variants remain. |
| [Tests/SearchTests/PeekBeyondTests.swift](Tests/SearchTests/PeekBeyondTests.swift) | Open | 0% | — |
| [Tests/SearchTests/PeekMissionTests.swift](Tests/SearchTests/PeekMissionTests.swift) | Partial | 0% | PeekStackTests.cs checks the overview list, foreground order, picking an underlying page and closing all stacks without affecting tabs. Large and narrow grid cases remain. |
| [Tests/SearchTests/PeekReloadTests.swift](Tests/SearchTests/PeekReloadTests.swift) | Verified | 100% | PeekStackTests.cs uses live document markers to test reload and reload from origin against the top peek, then normal reload against the opener after closing. |
| [Tests/SearchTests/PeekSkeletonTests.swift](Tests/SearchTests/PeekSkeletonTests.swift) | Open | 0% | — |
| [Tests/SearchTests/PeekStackTests.swift](Tests/SearchTests/PeekStackTests.swift) | Partial | 0% | PeekStackTests.cs exercises target-blank activation, background stacks, visibility, muting, order and live promotion. Cross-window handoff and covered-page permission cases remain. |
| [Tests/SearchTests/PictureMenuTests.swift](Tests/SearchTests/PictureMenuTests.swift) | Open | 0% | — |
| [Tests/SearchTests/PinAwakeRingTests.swift](Tests/SearchTests/PinAwakeRingTests.swift) | Open | 0% | — |
| [Tests/SearchTests/PinCarriedTests.swift](Tests/SearchTests/PinCarriedTests.swift) | Partial | 0% | PinCarriedTests.generated.cs runs the two pure layout cases. The pointer-hold case remains. |
| [Tests/SearchTests/PinCommandClickTests.swift](Tests/SearchTests/PinCommandClickTests.swift) | Verified | 100% | `PinCommandClickTests.cs` covers active and background pins, names, folders and selection. `WindowsPinsSmoke.cs` checks the detached WebView2 retains JavaScript state. |
| [Tests/SearchTests/PinCrossTests.swift](Tests/SearchTests/PinCrossTests.swift) | Open | 0% | — |
| [Tests/SearchTests/PinDoubleTests.swift](Tests/SearchTests/PinDoubleTests.swift) | Partial | 0% | `PinDoubleTests.cs` exercises second-press decisions. Driving an actual WPF double-click is pending. |
| [Tests/SearchTests/PinDragTests.swift](Tests/SearchTests/PinDragTests.swift) | Partial | 0% | Zones, row and grid slots, shared order, reordering and split pairs pass in `PinDragTests.cs`. Real pointer drags remain. |
| [Tests/SearchTests/PinFolderColumnTests.swift](Tests/SearchTests/PinFolderColumnTests.swift) | Open | 0% | — |
| [Tests/SearchTests/PinFoldersTests.swift](Tests/SearchTests/PinFoldersTests.swift) | Partial | 0% | `PinFoldersTests.cs` covers ordering, malformed parent chains, repeated IDs, five-level limits, moving and folded visibility. Legacy folder files and complete placement tests remain. |
| [Tests/SearchTests/PinKeyTests.swift](Tests/SearchTests/PinKeyTests.swift) | Open | 0% | — |
| [Tests/SearchTests/PinLinkWayTests.swift](Tests/SearchTests/PinLinkWayTests.swift) | Verified | 100% | `PinLinkWayTests.cs` checks ordinary links, redirect hosts, new windows, blank pages, same-site navigation and tab precedence. A trusted click runs in `WindowsPinsSmoke.cs`. |
| [Tests/SearchTests/PinLoadingCloseTests.swift](Tests/SearchTests/PinLoadingCloseTests.swift) | Open | 0% | — |
| [Tests/SearchTests/PinLookTests.swift](Tests/SearchTests/PinLookTests.swift) | Verified | 100% | `PinLookTests.cs` covers defaults, corner ratios, layout and sizes. `WindowsPinsSmoke.cs` checks settings lookup, availability and rendered corners. |
| [Tests/SearchTests/PinLooksAwakeTests.swift](Tests/SearchTests/PinLooksAwakeTests.swift) | Verified | 100% | PinLooksAwakeTests.cs verifies default and opt-in waiting rules. PinSleepAppearance.WindowsTests.cs tests actual WebView2 suspension, retained state, restoration and row, square and shared-pin rendering. |
| [Tests/SearchTests/PinNumberBackTests.swift](Tests/SearchTests/PinNumberBackTests.swift) | Verified | 100% | `PinNumberBackTests.cs` covers the default, pin return and stay option. `WindowsPinsSmoke.cs` exercises repeated number keys in the browser. |
| [Tests/SearchTests/PinPreviewTests.swift](Tests/SearchTests/PinPreviewTests.swift) | Partial | 0% | `PinPreviewTests.cs` and `WindowsPinsSmoke.cs` cover mailbox parsing, defaults, live and suspended pages, private tabs and settings lookup. Pointer dismissal scenarios remain. |
| [Tests/SearchTests/PinRowCrossTests.swift](Tests/SearchTests/PinRowCrossTests.swift) | Verified | 100% | `PinRowCrossTests.cs` covers marks, close eligibility, sleeping split partners, deletion, reopening and session restore. `WindowsPinsSmoke.cs` checks page disposal on Ctrl+W. |
| [Tests/SearchTests/PinSlashTests.swift](Tests/SearchTests/PinSlashTests.swift) | Partial | 0% | `PinSlashTests.cs` checks home replacement and away detection. `WindowsPinsSmoke.cs` verifies lookup and the rendered slash. Home-change announcements remain. |
| [Tests/SearchTests/PinSleepTests.swift](Tests/SearchTests/PinSleepTests.swift) | Open | 0% | — |
| [Tests/SearchTests/PinSpeakerClickTests.swift](Tests/SearchTests/PinSpeakerClickTests.swift) | Verified | 100% | The matching WPF test invokes mute and unmute on a pinned square in both layouts and verifies the WebView2 state and unchanged active page. |
| [Tests/SearchTests/PinSpeakerTests.swift](Tests/SearchTests/PinSpeakerTests.swift) | Partial | 0% | `PinSpeakerTests.cs` checks playing, muted and quiet state. Native clicks are covered separately. Screenshot comparisons across themes remain. |
| [Tests/SearchTests/PinSplitTests.swift](Tests/SearchTests/PinSplitTests.swift) | Open | 0% | — |
| [Tests/SearchTests/PinStuckTests.swift](Tests/SearchTests/PinStuckTests.swift) | Open | 0% | — |
| [Tests/SearchTests/PinToSiteTests.swift](Tests/SearchTests/PinToSiteTests.swift) | Open | 0% | — |
| [Tests/SearchTests/PinlessWindowTests.swift](Tests/SearchTests/PinlessWindowTests.swift) | Verified | 100% | PinlessWindowTests.cs ports all four release cases. PinlessWindow.WindowsTests.cs checks both layouts, shared pins, active page handoff and preserved DOM state. |
| [Tests/SearchTests/PlayerTests.swift](Tests/SearchTests/PlayerTests.swift) | Partial | 0% | PlayerTests.cs, PlayerRowTests.cs and SpotifyTests.cs cover HTML media, frame commands and simulated Windows transport sessions. Live Spotify and cross-profile cases remain. |
| [Tests/SearchTests/PointerLockTests.swift](Tests/SearchTests/PointerLockTests.swift) | Verified | 100% | PointerLockTests.generated.cs runs both release tests against the translated refusal method and the recent-input window. |
| [Tests/SearchTests/PopoverSideTests.swift](Tests/SearchTests/PopoverSideTests.swift) | Open | 0% | — |
| [Tests/SearchTests/PopupGestureRelayTests.swift](Tests/SearchTests/PopupGestureRelayTests.swift) | Partial | 0% | PopupGestureRelayTests.cs checks two WebView2 views, synthetic and trusted input, duplicate suppression and a live background page. Extension, little-window and peek routing cases remain. |
| [Tests/SearchTests/PopupGestureTests.swift](Tests/SearchTests/PopupGestureTests.swift) | Verified | 100% | PopupGestureTests.generated.cs binds 18 release tests. PopupGestureTests.cs and PopupGestureRelayTests.cs cover the other seven through relay messages, the original listener in WebView2, fragment changes and pop-under rules. |
| [Tests/SearchTests/PrintJobTests.swift](Tests/SearchTests/PrintJobTests.swift) | Open | 0% | — |
| [Tests/SearchTests/PrintOriginTests.swift](Tests/SearchTests/PrintOriginTests.swift) | Open | 0% | — |
| [Tests/SearchTests/PrivacyPermissionListTests.swift](Tests/SearchTests/PrivacyPermissionListTests.swift) | Partial | 0% | PrivacyPermissionListTests.cs verifies individual resets against a real WebView2 profile across permissions and ports. WebView2 canonicalizes a spelled-out default port, unlike the Swift legacy store. |
| [Tests/SearchTests/PrivateVeilTests.swift](Tests/SearchTests/PrivateVeilTests.swift) | Partial | 0% | PrivateVeilTests.cs checks document-only private picks and prevents persistence. Private lists omit previously saved regular selections. |
| [Tests/SearchTests/PrivateWindowTests.swift](Tests/SearchTests/PrivateWindowTests.swift) | Verified | 100% | `PrivateWindowTests.cs` exercises WPF windows, per-profile reuse, regular Settings and extension routing, private WebView2, absent folders and headings, and session filtering. |
| [Tests/SearchTests/ProfileSwapFrameTests.swift](Tests/SearchTests/ProfileSwapFrameTests.swift) | Open | 0% | — |
| [Tests/SearchTests/ProfilesTests.swift](Tests/SearchTests/ProfilesTests.swift) | Partial | 0% | The desktop routing fixture moves a profile down and back, verifies chooser order and keeps the current profile. Deletion, legacy files and home-space migration still need equivalence. |
| [Tests/SearchTests/ProxyTests.swift](Tests/SearchTests/ProxyTests.swift) | Partial | 0% | ProxyTests.cs and Proxy.WindowsTests.cs cover validation, HTTP, CONNECT, SOCKS5 and failure without direct fallback. PAC, private routes and startup in a real proxy environment remain. |
| [Tests/SearchTests/PullRequestStatusTests.swift](Tests/SearchTests/PullRequestStatusTests.swift) | Partial | 0% | PullRequestStatusTests.cs and PullRequestStatus.WindowsTests.cs exercise URLs, eleven local GitHub header fixtures, navigation, cancellation, layouts and glyph overlap at both scales. A translation-specific row badge remains absent. |
| [Tests/SearchTests/PuzzleListTests.swift](Tests/SearchTests/PuzzleListTests.swift) | Open | 0% | — |
| [Tests/SearchTests/QuitConfirmationTests.swift](Tests/SearchTests/QuitConfirmationTests.swift) | Verified | 100% | QuitConfirmation.WindowsTests.cs exercises the WPF dialog in Links.cs, including preference persistence, safe default, cancellation, acceptance, repeated quit, active downloads and an existing sheet. |
| [Tests/SearchTests/ReaderGuessTests.swift](Tests/SearchTests/ReaderGuessTests.swift) | Verified | 100% | ReaderGuessTests.cs covers article selection, comments, media, bylines, strong references, page styles and native light and dark controls. |
| [Tests/SearchTests/ReaderTwinTests.swift](Tests/SearchTests/ReaderTwinTests.swift) | Verified | 100% | ReaderTwinTests.cs and ReaderGuessTests.cs exercise Markdown metadata, guesses, MIME and status guards, local rendering, fallback and reuse of a preview without a second request. |
| [Tests/SearchTests/RedirectGroupsTests.swift](Tests/SearchTests/RedirectGroupsTests.swift) | Open | 0% | — |
| [Tests/SearchTests/ReduceAnimationsTests.swift](Tests/SearchTests/ReduceAnimationsTests.swift) | Open | 0% | — |
| [Tests/SearchTests/RelaunchTests.swift](Tests/SearchTests/RelaunchTests.swift) | Open | 0% | — |
| [Tests/SearchTests/ReloadSelectedTests.swift](Tests/SearchTests/ReloadSelectedTests.swift) | Open | 0% | — |
| [Tests/SearchTests/ReopenHistoryTests.swift](Tests/SearchTests/ReopenHistoryTests.swift) | Open | 0% | — |
| [Tests/SearchTests/ResizeEdgeLetGoTests.swift](Tests/SearchTests/ResizeEdgeLetGoTests.swift) | Open | 0% | — |
| [Tests/SearchTests/RestingInkTests.swift](Tests/SearchTests/RestingInkTests.swift) | Open | 0% | — |
| [Tests/SearchTests/RestingLightsTests.swift](Tests/SearchTests/RestingLightsTests.swift) | Verified | 100% | RestingLights.WindowsTests.cs checks group tracking over gaps, exit, reset, disabled minimize, inactive fills and hover signs in both orientations at 100%, 150% and 200%. |
| [Tests/SearchTests/ReturnTakesTopTests.swift](Tests/SearchTests/ReturnTakesTopTests.swift) | Verified | 100% | ReturnTakesTopTests.cs checks all six cases against the WPF list and a local WebView2 test server, including Up and Down, literal addresses and searches. |
| [Tests/SearchTests/RoomySquaresTests.swift](Tests/SearchTests/RoomySquaresTests.swift) | Open | 0% | — |
| [Tests/SearchTests/RowCarryTests.swift](Tests/SearchTests/RowCarryTests.swift) | Open | 0% | — |
| [Tests/SearchTests/SafariAppTwinTests.swift](Tests/SearchTests/SafariAppTwinTests.swift) | Open | 0% | — |
| [Tests/SearchTests/SameSiteFrameSignInTests.swift](Tests/SearchTests/SameSiteFrameSignInTests.swift) | Open | 0% | — |
| [Tests/SearchTests/SavedCardsTests.swift](Tests/SearchTests/SavedCardsTests.swift) | Open | 0% | — |
| [Tests/SearchTests/SceneSlotSizingTests.swift](Tests/SearchTests/SceneSlotSizingTests.swift) | Open | 0% | — |
| [Tests/SearchTests/ScreenPermissionTests.swift](Tests/SearchTests/ScreenPermissionTests.swift) | Open | 0% | — |
| [Tests/SearchTests/ScreenshotsTests.swift](Tests/SearchTests/ScreenshotsTests.swift) | Partial | 0% | WindowsDownloadSmoke.cs exercises enabling the setting and adding newly saved images. Alternative location and screenshot attribution cases remain. |
| [Tests/SearchTests/ScriptLittleWindowTests.swift](Tests/SearchTests/ScriptLittleWindowTests.swift) | Open | 0% | — |
| [Tests/SearchTests/ScriptProfilesTests.swift](Tests/SearchTests/ScriptProfilesTests.swift) | Open | 0% | — |
| [Tests/SearchTests/ScrollRelayTests.swift](Tests/SearchTests/ScrollRelayTests.swift) | Open | 0% | — |
| [Tests/SearchTests/ScrollbarsTests.swift](Tests/SearchTests/ScrollbarsTests.swift) | Verified | 100% | ScrollbarsTests.cs and Scrollbars.WindowsTests.cs verify default off, live updates, native and browser overlays, nested two-axis scrolling, frame updates, restoration and subsequent navigation. |
| [Tests/SearchTests/SearchWebsiteTests.swift](Tests/SearchTests/SearchWebsiteTests.swift) | Open | 0% | — |
| [Tests/SearchTests/SecureInputReleaseTests.swift](Tests/SearchTests/SecureInputReleaseTests.swift) | Open | 0% | — |
| [Tests/SearchTests/SelectedAddressTests.swift](Tests/SearchTests/SelectedAddressTests.swift) | Verified | 100% | GoToSelection.cs and SelectedAddressTests.cs cover address selection, punctuation, multiple links and ambiguity. BookmarkNativeMenu.WindowsTests.cs dispatches a real page selection. |
| [Tests/SearchTests/SessionCookiesTests.swift](Tests/SearchTests/SessionCookiesTests.swift) | Partial | 0% | SessionCookiesTests.cs checks isolated WebView2 profiles and a clean runtime restart. A persistent marker survived, while a session-only marker did not. The release cookie replay tests remain. |
| [Tests/SearchTests/SessionImportTests.swift](Tests/SearchTests/SessionImportTests.swift) | Open | 0% | — |
| [Tests/SearchTests/SessionSnapshotTests.swift](Tests/SearchTests/SessionSnapshotTests.swift) | Open | 0% | — |
| [Tests/SearchTests/SettingsFindTimingTests.swift](Tests/SearchTests/SettingsFindTimingTests.swift) | Partial | 0% | SettingsParity.WindowsTests.cs and the settings search fixtures wait for delayed results and check navigation. A release timing benchmark remains. |
| [Tests/SearchTests/SettingsIndexTests.swift](Tests/SearchTests/SettingsIndexTests.swift) | Open | 0% | — |
| [Tests/SearchTests/SettingsScrollKeptTests.swift](Tests/SearchTests/SettingsScrollKeptTests.swift) | Verified | 100% | SettingsScrollKeptTests.cs exercises the Windows settings control after category changes, searches, leaving the tab and returning. |
| [Tests/SearchTests/SettingsTransferTests.swift](Tests/SearchTests/SettingsTransferTests.swift) | Verified | 100% | `SettingsTransferTests.cs` exercises round trips, rejected files, defaults, protection warnings and duplicate subscriptions. The symlink check runs when Windows permits creating links. |
| [Tests/SearchTests/SharedPinReuseTests.swift](Tests/SearchTests/SharedPinReuseTests.swift) | Open | 0% | — |
| [Tests/SearchTests/SharedPinSplitTests.swift](Tests/SearchTests/SharedPinSplitTests.swift) | Open | 0% | — |
| [Tests/SearchTests/SharedPinsTests.swift](Tests/SearchTests/SharedPinsTests.swift) | Partial | 0% | SharedPinsTests.cs checks pin behavior with and without site retention. Additional cross-window interactions remain. |
| [Tests/SearchTests/SharedSignInsTests.swift](Tests/SearchTests/SharedSignInsTests.swift) | Partial | 0% | SharedSignInsTests.cs and SharedSignIns.WindowsTests.cs exercise site boundaries, separate WebView2 stores, sign-out, private tabs and profile isolation. SharedSignInsSettings.WindowsTests.cs exercises the picker. More conflict cases remain. |
| [Tests/SearchTests/ShieldTests.swift](Tests/SearchTests/ShieldTests.swift) | Partial | 0% | `Tests/HistoryRegression/LibraryTests.cs` ports selected clean-link and blocker cases. |
| [Tests/SearchTests/ShortcutHuntTests.swift](Tests/SearchTests/ShortcutHuntTests.swift) | Partial | 0% | SettingsParity.WindowsTests.cs verifies filtering by displayed key and updating recorded shortcuts. The full upstream synonym set remains. |
| [Tests/SearchTests/ShortcutTests.swift](Tests/SearchTests/ShortcutTests.swift) | Open | 0% | — |
| [Tests/SearchTests/ShutHushTests.swift](Tests/SearchTests/ShutHushTests.swift) | Open | 0% | — |
| [Tests/SearchTests/SideBookmarksTests.swift](Tests/SearchTests/SideBookmarksTests.swift) | Partial | 0% | SideBookmarksTests.cs and BookmarksTests.cs exercise sidebar switching, inline folders and persistence. Tile sizing variants remain. |
| [Tests/SearchTests/SideDividerTests.swift](Tests/SearchTests/SideDividerTests.swift) | Open | 0% | — |
| [Tests/SearchTests/SidePanelKeysTests.swift](Tests/SearchTests/SidePanelKeysTests.swift) | Open | 0% | — |
| [Tests/SearchTests/SidePanelPrivacyTests.swift](Tests/SearchTests/SidePanelPrivacyTests.swift) | Open | 0% | — |
| [Tests/SearchTests/SidePanelRetirementTests.swift](Tests/SearchTests/SidePanelRetirementTests.swift) | Open | 0% | — |
| [Tests/SearchTests/SidePanelShieldTests.swift](Tests/SearchTests/SidePanelShieldTests.swift) | Open | 0% | — |
| [Tests/SearchTests/SidePanelToolbarTests.swift](Tests/SearchTests/SidePanelToolbarTests.swift) | Partial | 0% | Generated tests cover web-only destinations and editing. The full long-site layout needs verification. |
| [Tests/SearchTests/SidebarDefaultTests.swift](Tests/SearchTests/SidebarDefaultTests.swift) | Open | 0% | — |
| [Tests/SearchTests/SidebarMergeTests.swift](Tests/SearchTests/SidebarMergeTests.swift) | Open | 0% | — |
| [Tests/SearchTests/SidebarPressTests.swift](Tests/SearchTests/SidebarPressTests.swift) | Open | 0% | — |
| [Tests/SearchTests/SidebarSplitDragTests.swift](Tests/SearchTests/SidebarSplitDragTests.swift) | Open | 0% | — |
| [Tests/SearchTests/SignedScrollTests.swift](Tests/SearchTests/SignedScrollTests.swift) | Open | 0% | — |
| [Tests/SearchTests/SiteCardPlacementTests.swift](Tests/SearchTests/SiteCardPlacementTests.swift) | Open | 0% | — |
| [Tests/SearchTests/SiteDataReloadTests.swift](Tests/SearchTests/SiteDataReloadTests.swift) | Open | 0% | — |
| [Tests/SearchTests/SiteInteractionTests.swift](Tests/SearchTests/SiteInteractionTests.swift) | Open | 0% | — |
| [Tests/SearchTests/SitePanelFrameRateTests.swift](Tests/SearchTests/SitePanelFrameRateTests.swift) | Partial | 0% | SitePanelFrameRateTests.cs checks panel animation, visibility, selection and the WebView2 frame divider. Hardware refresh measurements remain unverified. |
| [Tests/SearchTests/SitePanelPrivacySignalTests.swift](Tests/SearchTests/SitePanelPrivacySignalTests.swift) | Verified | 100% | ConsumerPrivacy.WindowsTests.cs changes the privacy signal on an open website panel and checks subsequent loads. |
| [Tests/SearchTests/SitePanelScriptsTests.swift](Tests/SearchTests/SitePanelScriptsTests.swift) | Open | 0% | — |
| [Tests/SearchTests/SitePanelStylesTests.swift](Tests/SearchTests/SitePanelStylesTests.swift) | Open | 0% | — |
| [Tests/SearchTests/SiteSearchTests.swift](Tests/SearchTests/SiteSearchTests.swift) | Verified | 100% | SiteSearchTests.generated.cs runs all four release keyword and encoded path tests in addition to the Windows suite. |
| [Tests/SearchTests/SiteSearchVisitTests.swift](Tests/SearchTests/SiteSearchVisitTests.swift) | Verified | 100% | SiteSearchVisitTests.cs verifies shared hosts count visits once and an exact site name avoids a history read. |
| [Tests/SearchTests/SiteStylesTests.swift](Tests/SearchTests/SiteStylesTests.swift) | Verified | 100% | SiteStylesTests.cs and SiteStyles.WindowsTests.cs cover all seven release cases, including removal and edits to a live tab. |
| [Tests/SearchTests/SleepFrontTests.swift](Tests/SearchTests/SleepFrontTests.swift) | Partial | 0% | SleepFrontTests.cs checks leaving the foreground page, suspend, preserved state, protecting kept sites, and wake. Shortcut registration needs a dedicated test. |
| [Tests/SearchTests/SleepPaceTests.swift](Tests/SearchTests/SleepPaceTests.swift) | Verified | 100% | SleepPaceTests.cs covers the 120, 30 and 10 minute intervals, power and memory limits. The desktop test checks the Energy Saver override on a running tab. |
| [Tests/SearchTests/SleepPausedPlayerTests.swift](Tests/SearchTests/SleepPausedPlayerTests.swift) | Verified | 100% | SleepPausedPlayerTests.cs checks paused tracks stay warm until the release time limit. |
| [Tests/SearchTests/SleepPowerTests.swift](Tests/SearchTests/SleepPowerTests.swift) | Partial | 0% | SleepFrontTests.cs covers real tab suspension during inactivity, low power, hidden windows, main and child frame guards and safe reactivation. Full device and lifecycle coverage remains. |
| [Tests/SearchTests/SleepShutOrderTests.swift](Tests/SearchTests/SleepShutOrderTests.swift) | Open | 0% | — |
| [Tests/SearchTests/SleepTypedTests.swift](Tests/SearchTests/SleepTypedTests.swift) | Partial | 0% | SleepFrontTests.cs covers real tab suspension during inactivity, low power, hidden windows, main and child frame guards and safe reactivation. Full device and lifecycle coverage remains. |
| [Tests/SearchTests/SleepingWindowTests.swift](Tests/SearchTests/SleepingWindowTests.swift) | Partial | 0% | SleepFrontTests.cs covers real tab suspension during inactivity, low power, hidden windows, main and child frame guards and safe reactivation. Full device and lifecycle coverage remains. |
| [Tests/SearchTests/SmartZoomTests.swift](Tests/SearchTests/SmartZoomTests.swift) | Open | 0% | — |
| [Tests/SearchTests/SnapGeometryTests.swift](Tests/SearchTests/SnapGeometryTests.swift) | Verified | 100% | CaptureGeometryTests.cs checks sizing, clipping, timestamped filenames and output policy. CapturePageTests.cs checks the Windows equivalent of the PDF raster tests, including the last pixels of a full page, copy-only output and settings availability. |
| [Tests/SearchTests/SnappySpacesTests.swift](Tests/SearchTests/SnappySpacesTests.swift) | Verified | 100% | Two generated spring tests and WindowsTabsSmoke.cs verify the speed override, settling in both directions, settings search, default omission and persisted opt-in. |
| [Tests/SearchTests/SoundCloudAdsTests.swift](Tests/SearchTests/SoundCloudAdsTests.swift) | Open | 0% | — |
| [Tests/SearchTests/SpaceButtonsDragTests.swift](Tests/SearchTests/SpaceButtonsDragTests.swift) | Verified | 100% | `SpaceButtonsDragTests.cs` exercises all five Swift scenarios for measured widths, center crossings, dots, edge clamping and the optional plus. |
| [Tests/SearchTests/SpaceCardTests.swift](Tests/SearchTests/SpaceCardTests.swift) | Open | 0% | — |
| [Tests/SearchTests/SpaceFloatTests.swift](Tests/SearchTests/SpaceFloatTests.swift) | Open | 0% | — |
| [Tests/SearchTests/SpaceGradientTests.swift](Tests/SearchTests/SpaceGradientTests.swift) | Partial | 0% | `SpaceGradientTests.cs` covers persistence, mixing, gamut, strength, contrast and geometry. `WindowsSpacesSmoke.cs` checks live preview and cancellation. Additional picker cases remain. iCloud is excluded. |
| [Tests/SearchTests/SpaceHeadingTests.swift](Tests/SearchTests/SpaceHeadingTests.swift) | Open | 0% | — |
| [Tests/SearchTests/SpaceLookPreviewTests.swift](Tests/SearchTests/SpaceLookPreviewTests.swift) | Open | 0% | — |
| [Tests/SearchTests/SpaceRoutesTests.swift](Tests/SearchTests/SpaceRoutesTests.swift) | Verified | 100% | `SpaceRoutesTests.cs` covers normalization, precedence, stale rules, local sites, opt-in and persistence. `WindowsRoutingSmoke.cs` checks all search terms, trusted Ctrl-click, middle-click, target=_blank and profile storage. |
| [Tests/SearchTests/SpaceShortcutHintTests.swift](Tests/SearchTests/SpaceShortcutHintTests.swift) | Partial | 0% | SpaceShortcutHintTests.cs checks order and exchanging modifiers between spaces and tabs. The carried-name and all positioning assertions remain. |
| [Tests/SearchTests/SpaceWashTests.swift](Tests/SearchTests/SpaceWashTests.swift) | Open | 0% | — |
| [Tests/SearchTests/SpaceWheelTests.swift](Tests/SearchTests/SpaceWheelTests.swift) | Partial | 0% | SpaceWheelTests.cs exercises notch pacing, rest, reversal, pen input, phase filtering and smoothing. The physical tablet and driver checks remain. |
| [Tests/SearchTests/SpacesExportTests.swift](Tests/SearchTests/SpacesExportTests.swift) | Verified | 100% | SpacesExportTests.cs verifies sorted JSON, exact HTML hierarchy, aliases, sharing, private exclusions and saved-tab fallback. WindowsSpacesSmoke.cs exercises file transfer. |
| [Tests/SearchTests/SpacesWrapTests.swift](Tests/SearchTests/SpacesWrapTests.swift) | Open | 0% | — |
| [Tests/SearchTests/SpeechUsageSentenceTests.swift](Tests/SearchTests/SpeechUsageSentenceTests.swift) | Open | 0% | — |
| [Tests/SearchTests/SpeedBenchTests.swift](Tests/SearchTests/SpeedBenchTests.swift) | Open | 0% | — |
| [Tests/SearchTests/SplitKeyTests.swift](Tests/SearchTests/SplitKeyTests.swift) | Verified | 100% | SplitResize.WindowsTests.cs drives Ctrl+Alt+N for a new pane and for separation. SplitKeyTests.cs exercises pairing selected pages alongside an existing pair, focus, page order, pins and eligibility checks. |
| [Tests/SearchTests/SplitLayoutTests.swift](Tests/SearchTests/SplitLayoutTests.swift) | Partial | 0% | SplitLayoutTests.cs and SplitResize.WindowsTests.cs exercise minimum widths, multiple panes, equal sizes, snapping and hidden panes. Vertical stacks and 2-by-2 remain. |
| [Tests/SearchTests/SplitManyTests.swift](Tests/SearchTests/SplitManyTests.swift) | Partial | 0% | SplitLayoutTests.cs and SplitControlsTests.cs exercise up to four pages, width retention and resizing, tab order, grouping, menus and removal. Additional layout and drag variants remain. |
| [Tests/SearchTests/SplitStageFrameTests.swift](Tests/SearchTests/SplitStageFrameTests.swift) | Open | 0% | — |
| [Tests/SearchTests/SplitTabCrossTests.swift](Tests/SearchTests/SplitTabCrossTests.swift) | Verified | 100% | SplitControlsTests.cs checks each end of the shared row, which close control is visible on hover, and the empty state when the pointer leaves. |
| [Tests/SearchTests/SplitZonesTests.swift](Tests/SearchTests/SplitZonesTests.swift) | Partial | 0% | SplitLayoutTests.cs and SplitResize.WindowsTests.cs exercise drop zones, multi-pane geometry and replacement. Manual cross-window drops remain. |
| [Tests/SearchTests/SpotifyTests.swift](Tests/SearchTests/SpotifyTests.swift) | Partial | 0% | PlayerTests.cs, PlayerRowTests.cs and SpotifyTests.cs cover HTML media, frame commands and simulated Windows transport sessions. Live Spotify and cross-profile cases remain. |
| [Tests/SearchTests/StageCoverTests.swift](Tests/SearchTests/StageCoverTests.swift) | Open | 0% | — |
| [Tests/SearchTests/StageFullScreenTests.swift](Tests/SearchTests/StageFullScreenTests.swift) | Partial | 0% | InWindowFullScreenTests.cs exercises browser controls, a detached video and returning it to the original pane. Additional macOS window lifecycle and foreground cases need Windows coverage. |
| [Tests/SearchTests/StartupModeTests.swift](Tests/SearchTests/StartupModeTests.swift) | Verified | 100% | StartupModeTests.cs checks the default, old boolean key, picker persistence, cold launch, multi-window retention, complete splits and privacy. |
| [Tests/SearchTests/StayInSearchTests.swift](Tests/SearchTests/StayInSearchTests.swift) | Open | 0% | — |
| [Tests/SearchTests/SuggestionRowWordsTests.swift](Tests/SearchTests/SuggestionRowWordsTests.swift) | Partial | 0% | SuggestionRowWordsTests.cs and AddressField.WindowsTests.cs cover title and detail order, duplicate addresses and the rendered list. Some source variants remain. |
| [Tests/SearchTests/SummonHeldTests.swift](Tests/SearchTests/SummonHeldTests.swift) | Open | 0% | — |
| [Tests/SearchTests/SwipeBackClosesTests.swift](Tests/SearchTests/SwipeBackClosesTests.swift) | Verified | 100% | SwipeBackClosesTests.cs and Swipe.WindowsTests.cs cover link origins, sized windows, private and pinned state, preference changes, first-page closure, explicit Back, and the most recently viewed tab even with unseen background tabs. |
| [Tests/SearchTests/SwipeVerticalScrollTests.swift](Tests/SearchTests/SwipeVerticalScrollTests.swift) | Open | 0% | — |
| [Tests/SearchTests/SyncDefaultTests.swift](Tests/SearchTests/SyncDefaultTests.swift) | Open | 0% | — |
| [Tests/SearchTests/SyncTests.swift](Tests/SearchTests/SyncTests.swift) | Partial | 0% | SyncTests.cs and Sync.WindowsTests.cs exercise merge ordering, device files, deletion, recovery, moves and UI lifecycle. More pinned fixtures and mixed OS testing remain. |
| [Tests/SearchTests/TabBarCrossTests.swift](Tests/SearchTests/TabBarCrossTests.swift) | Open | 0% | — |
| [Tests/SearchTests/TabCaptureTests.swift](Tests/SearchTests/TabCaptureTests.swift) | Open | 0% | — |
| [Tests/SearchTests/TabCloseTests.swift](Tests/SearchTests/TabCloseTests.swift) | Partial | 0% | ArchiveTests.cs, TabCloseTests.cs and SleepFrontTests.cs exercise expiry, deduplication, clearing, exemptions, split retirement and recovery. Additional session and timing cases remain. |
| [Tests/SearchTests/TabEditAsideTests.swift](Tests/SearchTests/TabEditAsideTests.swift) | Open | 0% | — |
| [Tests/SearchTests/TabEditObserverTests.swift](Tests/SearchTests/TabEditObserverTests.swift) | Open | 0% | — |
| [Tests/SearchTests/TabGroupDragOutTests.swift](Tests/SearchTests/TabGroupDragOutTests.swift) | Open | 0% | — |
| [Tests/SearchTests/TabGroupDropTests.swift](Tests/SearchTests/TabGroupDropTests.swift) | Open | 0% | — |
| [Tests/SearchTests/TabGroupWindowShimTests.swift](Tests/SearchTests/TabGroupWindowShimTests.swift) | Open | 0% | — |
| [Tests/SearchTests/TabJumpsTests.swift](Tests/SearchTests/TabJumpsTests.swift) | Verified | 100% | TabJumpsTests.cs covers the complete traversal and browser sequences, including repeated Back, branching, closed rows and the bounded trail. SpaceShortcutHintTests.cs exercises the menu commands on a live window. |
| [Tests/SearchTests/TabKeysPinsTests.swift](Tests/SearchTests/TabKeysPinsTests.swift) | Partial | 0% | `TabKeysPinsTests.cs` covers inclusion choices and next/previous navigation. Legacy key migration remains. |
| [Tests/SearchTests/TabLinksTests.swift](Tests/SearchTests/TabLinksTests.swift) | Verified | 100% | TabLinksTests.cs sends Tab and Shift+Tab through WebView2, checks link and field focus and switches the setting on a live document. |
| [Tests/SearchTests/TabListeningTests.swift](Tests/SearchTests/TabListeningTests.swift) | Open | 0% | — |
| [Tests/SearchTests/TabNavigationTests.swift](Tests/SearchTests/TabNavigationTests.swift) | Open | 0% | — |
| [Tests/SearchTests/TabRenameTests.swift](Tests/SearchTests/TabRenameTests.swift) | Open | 0% | — |
| [Tests/SearchTests/TabRunWheelTests.swift](Tests/SearchTests/TabRunWheelTests.swift) | Verified | 100% | TabRunWheelTests.generated.cs binds the three calculation tests. TabRunWheelTests.cs sends wheel input to the WPF strip, checks overflow and clipping, and exercises space switching. |
| [Tests/SearchTests/TabSelectionTests.swift](Tests/SearchTests/TabSelectionTests.swift) | Open | 0% | — |
| [Tests/SearchTests/TabShareTests.swift](Tests/SearchTests/TabShareTests.swift) | Verified | 100% | TabShare.WindowsTests.cs checks tab targeting, link safety and single and multiple link packages using Windows DataTransferManager. |
| [Tests/SearchTests/TabShortcutHintTests.swift](Tests/SearchTests/TabShortcutHintTests.swift) | Partial | 0% | TabShortcutHintTests.cs and SpaceShortcutHintTests.cs cover persisted settings, numbering, modifier changes, selected destinations and folded groups. Physical key delivery and foreground changes need verification. |
| [Tests/SearchTests/TabSpeakerClickTests.swift](Tests/SearchTests/TabSpeakerClickTests.swift) | Verified | 100% | The matching WPF test invokes the ordinary tab speaker in the column and strip, checks WebView2 mute state and preserves selection. |
| [Tests/SearchTests/TabSwitchFocusTests.swift](Tests/SearchTests/TabSwitchFocusTests.swift) | Open | 0% | — |
| [Tests/SearchTests/TabSwitcherTests.swift](Tests/SearchTests/TabSwitcherTests.swift) | Partial | 0% | TabSwitcherTests.cs and SwitcherVisuals.WindowsTests.cs exercise ordering, focus, split and small windows, and actions. Live capture remains untested. |
| [Tests/SearchTests/TabTearOffTests.swift](Tests/SearchTests/TabTearOffTests.swift) | Open | 0% | — |
| [Tests/SearchTests/TestWorld.swift](Tests/SearchTests/TestWorld.swift) | Open | 0% | — |
| [Tests/SearchTests/TidyTitlesSearchTests.swift](Tests/SearchTests/TidyTitlesSearchTests.swift) | Verified | 100% | TidyTitlesSearchTests.cs and TidyTitles.WindowsTests.cs check matching the original title and using it for copied Markdown links and new-tab tiles. |
| [Tests/SearchTests/TidyTitlesTests.swift](Tests/SearchTests/TidyTitlesTests.swift) | Verified | 100% | TidyTitlesTests.cs covers title cleanup, origin minimization, privacy, counted and named tabs, stale work cancellation, eligibility and request coalescing using a controlled local engine. |
| [Tests/SearchTests/TilePinTests.swift](Tests/SearchTests/TilePinTests.swift) | Open | 0% | — |
| [Tests/SearchTests/ToolbarTests.swift](Tests/SearchTests/ToolbarTests.swift) | Partial | 0% | ToolbarTests.cs and live WPF cases verify availability, placement, toggling and folded access. The exact menu and title placement cases remain. |
| [Tests/SearchTests/TopEdgeTests.swift](Tests/SearchTests/TopEdgeTests.swift) | Open | 0% | — |
| [Tests/SearchTests/TopRowStillTests.swift](Tests/SearchTests/TopRowStillTests.swift) | Verified | 100% | TopRowStillTests.generated.cs translates every test in this release fixture and exercises the compiled Windows implementation in xUnit. |
| [Tests/SearchTests/TranslateTests.swift](Tests/SearchTests/TranslateTests.swift) | Partial | 0% | TranslateTests.cs covers markers, fallback, cancellation and language codes. Translate.WindowsTests.cs checks document changes while translation runs. Real language detection and installed language pairs still need testing. |
| [Tests/SearchTests/TrustAnswersTests.swift](Tests/SearchTests/TrustAnswersTests.swift) | Open | 0% | — |
| [Tests/SearchTests/TwinsTests.swift](Tests/SearchTests/TwinsTests.swift) | Partial | 0% | TwinsTests.cs and Twins.WindowsTests.cs cover grouping, cleanup, live controller handoff, pin and private isolation and split views. Additional Swift scenarios remain. |
| [Tests/SearchTests/TypedAddressHistoryTests.swift](Tests/SearchTests/TypedAddressHistoryTests.swift) | Open | 0% | — |
| [Tests/SearchTests/TypedPasswordTests.swift](Tests/SearchTests/TypedPasswordTests.swift) | Open | 0% | — |
| [Tests/SearchTests/UnpackedIDTests.swift](Tests/SearchTests/UnpackedIDTests.swift) | Open | 0% | — |
| [Tests/SearchTests/UnreadTests.swift](Tests/SearchTests/UnreadTests.swift) | Verified | 100% | UnreadTests.generated.cs translates every test in this release fixture and exercises the compiled Windows implementation in xUnit. |
| [Tests/SearchTests/UpdateNoticeTests.swift](Tests/SearchTests/UpdateNoticeTests.swift) | Open | 0% | — |
| [Tests/SearchTests/UpdateQuitTabsTests.swift](Tests/SearchTests/UpdateQuitTabsTests.swift) | Open | 0% | — |
| [Tests/SearchTests/UpdaterPostQuantumTests.swift](Tests/SearchTests/UpdaterPostQuantumTests.swift) | Open | 0% | — |
| [Tests/SearchTests/UserScriptsTests.swift](Tests/SearchTests/UserScriptsTests.swift) | Partial | 0% | UserScriptsTests.cs and UserScripts.WindowsTests.cs verify metadata, timing, file limits, scopes, encoded exclusions, frame policies, private isolation and reloading. The full set of hostile page replacements of built-ins remains. |
| [Tests/SearchTests/VaultAndUpdaterTests.swift](Tests/SearchTests/VaultAndUpdaterTests.swift) | Open | 0% | — |
| [Tests/SearchTests/VaultMatchingTests.swift](Tests/SearchTests/VaultMatchingTests.swift) | Open | 0% | — |
| [Tests/SearchTests/VeilingTabSwitchTests.swift](Tests/SearchTests/VeilingTabSwitchTests.swift) | Verified | 100% | VeilingTabSwitchTests.cs verifies switching tabs dismisses picking and only the active picker can end the action. |
| [Tests/SearchTests/WakeLatencyTests.swift](Tests/SearchTests/WakeLatencyTests.swift) | Open | 0% | — |
| [Tests/SearchTests/WebFontPreferencesTests.swift](Tests/SearchTests/WebFontPreferencesTests.swift) | Open | 0% | — |
| [Tests/SearchTests/WebKitImportTests.swift](Tests/SearchTests/WebKitImportTests.swift) | Partial | 0% | WebKitImportTests.cs covers written dates, direct WebKit history snapshots and visit ordering. Orion favorites and browser discovery remain. |
| [Tests/SearchTests/WebMIDIInputTests.swift](Tests/SearchTests/WebMIDIInputTests.swift) | Verified | 100% | WebMIDIInputTests.cs and WebMIDI.WindowsTests.cs cover the off default, private denial and required user gesture in WebView2. |
| [Tests/SearchTests/WebmailTests.swift](Tests/SearchTests/WebmailTests.swift) | Verified | 100% | WebmailTests.cs exercises the release mailto parser, recipient fields, provider compose URLs and length limits. WebmailRoutingTests.cs covers launch and confirmation policy with test handlers. |
| [Tests/SearchTests/WebsitePopupTests.swift](Tests/SearchTests/WebsitePopupTests.swift) | Verified | 100% | WebsitePopupTests.cs checks requested bounds, popup ownership, single cancellation of pending permission decisions, real WebView2 openers, profile inheritance and absence from saved windows. |
| [Tests/SearchTests/WhatsNewTests.swift](Tests/SearchTests/WhatsNewTests.swift) | Partial | 0% | WhatsNewTests.cs and WhatsNew.WindowsTests.cs exercise version selection, unread state, update opt-out and opening release notes. The email form and all highlights remain. |
| [Tests/SearchTests/WheelZoomTests.swift](Tests/SearchTests/WheelZoomTests.swift) | Verified | 100% | WheelZoomTests.generated.cs translates every test in this release fixture and exercises the compiled Windows implementation in xUnit. |
| [Tests/SearchTests/WindowCarryTests.swift](Tests/SearchTests/WindowCarryTests.swift) | Open | 0% | — |
| [Tests/SearchTests/WindowCornersTests.swift](Tests/SearchTests/WindowCornersTests.swift) | Verified | 100% | WindowCorners.cs and WindowCorners.WindowsTests.cs cover native Windows rounding, the outline, resize grips and square maximized and full-screen frames. Desktop composition controls the exterior shadow. |
| [Tests/SearchTests/WindowFieldColumnTests.swift](Tests/SearchTests/WindowFieldColumnTests.swift) | Verified | 100% | `WindowFieldColumnTests.generated.cs` tests sizing and centering thresholds, and `WindowsTabsSmoke.cs` checks actual WPF placement on both sides. |
| [Tests/SearchTests/WindowMoveDraftTests.swift](Tests/SearchTests/WindowMoveDraftTests.swift) | Open | 0% | — |
| [Tests/SearchTests/WindowRoomTests.swift](Tests/SearchTests/WindowRoomTests.swift) | Open | 0% | — |
| [Tests/SearchTests/WindowTitleTests.swift](Tests/SearchTests/WindowTitleTests.swift) | Open | 0% | — |
| [Tests/SearchTests/YouTubeAdsTests.swift](Tests/SearchTests/YouTubeAdsTests.swift) | Open | 0% | — |
| [Tests/SearchTests/YouTubeAmbientTests.swift](Tests/SearchTests/YouTubeAmbientTests.swift) | Open | 0% | — |
| [Tests/SearchTests/YouTubePiPSkipTests.swift](Tests/SearchTests/YouTubePiPSkipTests.swift) | Open | 0% | — |
| [Tests/SearchTests/ZenImportTests.swift](Tests/SearchTests/ZenImportTests.swift) | Partial | 0% | ImportSidebarsTests.cs and ZenImportTests.cs check synthetic browser files, WAL, malformed inputs and recovery formats. Profile discovery and protected Mac databases remain. |
| [Tests/pbguard.swift](Tests/pbguard.swift) | Open | 0% | — |
| [scripts/mldsa.swift](scripts/mldsa.swift) | Open | 0% | — |
