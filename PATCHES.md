# Patches

savannah is **Search with patches on top**. Search
([driceroland/Search](https://github.com/driceroland/Search), the `upstream`
remote) is the browser; savannah is the set of changes laid over it. Every
new Search is merged in, so the patches are kept small, kept apart from
Search's own code, and marked where they have to touch it.

## The rule for conflicts

When a merge brings in something from Search that savannah also does, **Search's
code wins only where it does the same thing as savannah's, and does it
better.** Then savannah's patch goes, and the change says so in
CHANGELOG-savannah.md. Where Search's does less, or something different, savannah's
stays, and the overlap is noted in the table below so the next merge looks at
it again.

Merged so far under that rule:

- **Liquid Glass on pinned squares** (Search 1.0.25): Search's
  `LiquidTab.glassOnPin` and its Settings switch, Glass on pinned squares
  (`tabs.liquid.pins`), replaced savannah's own pin glass.
- **The narrow column** (Search 1.0.25): Search's back, forward and reload
  going down under the lights below 176 points is the base; Sidebar sizing
  only sizes it (`SideBar.savannahHelmBelow` and the rest in
  SidebarSizing.swift).

Overlaps kept on savannah's side at Search 1.0.26, to look at again:

- **⌃Tab switcher's glass** (Search's #2092 `PanelGround`): savannah's
  `SwitcherPane` stays, always Liquid Glass and roomier; Search's follows
  Settings › Glass. Same look with savannah's default glass on.
- **⌘L in the floating field** (Search's #2231 `address.floatingOnCommand`):
  savannah's Zen-style floating address (`FloatingAddress`) still decides
  where a click and ⌘L edit; Search's switch, when on, also sends ⌘L to
  the floating field. `Browser.edit(inAddressLine:)` keeps Search's
  signature.
- **The field over a pane** (Search's #2120 rounded cover, #2254 inset):
  carried over to `OasisOmnibox` (`corner`, `squareTop`); the inset is
  nought while the field is anchored over the bar.
- **`Browser.closeGoing`** is no longer private: Close Duplicate Tabs
  closes through it, as Close Tabs Below does.
- **The field's clearance** (#2254): `App.windowFieldInset` asks
  `OasisOmnibox.clearsColumn`, the same rule for savannah's wider field.
- **Settings' section, erased**: `AnyView(content)` in `SettingsPanel.tabbed`;
  with savannah's narrow-tab rows, Swift 6.2 found `body`'s type defined in
  terms of itself. Try without it at the next merge.

## Where savannah's code goes

| What | Where |
| --- | --- |
| Anything Search doesn't have | `Sources/Search/Savannah/` |
| Its unit tests | `Tests/SearchTests/Savannah/` |
| Its probes (Python, against a built app) | `Tests/savannah/` |
| Its notes | `README.md`, `SAVANNAH.md`, `CHANGELOG-savannah.md`, this file |
| Search's README, as Search writes it | `README-Search.md`: at each merge, copy Search's new `README.md` over it (`git show upstream/main:README.md > README-Search.md`) and keep savannah's `README.md` |
| Its icon | `Icon/AppIcon.icon`, `Icon/AppIcon.icns` |

Search's own files (everything else) keep Search's code and comments. Where
savannah has to change one, it hooks in as briefly as it can and marks the
hook:

- `// [savannah]` at the end of a line savannah wrote or changed, with a few
  words on why where it isn't obvious (`# [savannah]` in shell and Python,
  `<!-- [savannah] -->` in XML and Markdown).
- `// [savannah] begin: what` … `// [savannah] end` around a block.
- Where savannah takes Search's line out, a marker comment stays in its
  place saying what Search had (`// [savannah] Search: if activeID == nil { newTab() }`).
- Search's comments stay as Search wrote them. A comment that no longer
  holds for savannah gets a `[savannah]` line after it, not a rewrite.

`./savannah.sh untagged` lists every line changed in Search's files with no
mark of its own or block around it (a mark on the line before doesn't
cover the next), files not yet added to git included; it should say "every change to Search is marked
[savannah]" before anything is committed. `./savannah.sh footprint` shows how
much of Search savannah changes, file by file.

### Ways to hook in, smallest first

1. **An extension in a Savannah file.** A computed property or method on
   Search's type (`extension Tab` in ConnectionWarnings.swift, `extension
   Preferences` in SidebarSizing.swift, `extension PageView` in
   SpoofPageLock.swift). Stored properties and overrides can't go in an
   extension: they stay in the class, in a marked block.
2. **A hook that answers nil for "Search's answer".** Search's function asks
   savannah first, in one line, and goes on as Search wrote it when savannah
   has nothing to say: `SavannahSettings.applies`, `needs`, `apply`;
   `SavannahBench.handles`.
3. **A static that reads savannah's setting.** `SideBar.gap` and
   `SideBar.pinGap` became computed statics reading Sidebar sizing, so the
   forty-odd lines of Search's that use them are untouched.
4. **Words keyed to Search's text.** `SavannahSettings.named` puts savannah's
   name where Search's words mean the app, and `patched` changes the few rows
   savannah says differently, matched on Search's own text: when Search
   rewrites a line, savannah's change falls away instead of conflicting.
5. **A view of savannah's own beside Search's.** Where savannah replaced a
   whole view, Search's stays as Search has it, and savannah's is a separate
   type the call sites switch to with a marked line:

   | Search's | savannah's | What to check at a merge |
   | --- | --- | --- |
   | `Omnibox` | `OasisOmnibox` (OasisOmnibox.swift) | Search's fixes to `Omnibox` don't reach `OasisOmnibox`: read Omnibox.swift's diff and carry over what applies |
   | `Trouble` (Stage.swift) | `ConnectionErrorPage` | the same, for the error page |
   | `RestingLights` (Stage.swift) | `GreyLights` | the same, for the window's buttons while the app is behind; savannah's grey them at rest only with Grey traffic lights on (off by default) |
   | `SiteCard`'s popover | `SiteHub` in `SiteHubPanel` | `SiteCardPanel` hands over to `SiteHubPanel` from marked lines |

6. **Marked lines in place.** For behaviour inside Search's own functions
   (closing the last tab, the connection warnings in Browser's navigation
   delegate, the switcher's glass), there is no way round it: the lines are
   changed where they are, each marked.

## The patches

| Patch | Savannah's files | Hooks in Search's files | Overlap with Search |
| --- | --- | --- | --- |
| Name and icon | Brand.swift (`BrowserBrand`), `Icon/` | Window and menu titles, About, Settings words (`SavannahSettings.named`), build.sh's `BRAND` and the Info.plist | Search's `Logomark` and `Icon/icon.swift` are left unused |
| Spoof Mode | Spoof*.swift, DisplayCapture, WebViewCapture*, WindowCaptureActivity, SpoofCardRows | Tab (scripts per navigation, the page lock block), Browser (User-Agent per navigation, popups), Sleep (reasons to stay awake), Settings (its page), SiteCard (`showsSpoof`), Shortcuts, Bench | none in Search |
| Type Clipboard | ClipboardTyping.swift | Shortcuts (its command, ⌃⌘V) | none in Search |
| The ⌘T overlay and address field | OasisOmnibox.swift | App, SplitView, AddressLine, HomeGrid, HomeTiles, IPhoneAsk (call sites); Omnibox's `AddressField` (centred placeholder, text colour) | Search's Omnibox; see above |
| The address opened as Zen's | FloatingAddress.swift, OasisOmnibox (`anchor`), SavannahSettings, SavannahSettingsControls | Prefs (`addressFloats`), Browser (`edit`'s `inlineEdit`, `fieldOnWindow`, `take` over a peek, `launch`'s guard), App (the window's field at the bar), AddressLine (the click, where each bar is, the keys settled, the site chip inline), Omnibox (`keysToShown`), Bench (`ui inline`, `suggest`'s `inline`) | Search's ⌘L field over a page is the base; savannah opens it from the address bar too, where Search edits in place. Search's ⌘T under a peek opened a blank tab beneath it; savannah's floats the field over the peek |
| The address bar's panel | SiteHub.swift, SiteHubPanel.swift | AddressLine's button, SiteCard's panel | Search's site card stays for a click on the tab |
| Connection warnings | ConnectionWarnings.swift, ConnectionErrorPage.swift | Tab (`connection`), Browser (`decidePolicyFor`, `fail`), Dialogs (certificates), Privacy (HTTPSFirst's `allowHTTP` and `insecureFallback`) | Search's certificate exceptions (`Dialogs.excused`) are the base; savannah adds going on past a failure, and over HTTP once |
| Addresses | — | Address.swift: every IPv4 and IPv6 literal, and a short host with a port, over HTTP | Search sends only this Mac and the private ranges over HTTP; savannah's does more, so it stays |
| The window left empty | — | Browser (`showNothing`, closing the last tab, ⌘W, Return, the switcher from an empty window), App's field | Search's Leave a new tab when the last tab closes (`tabs.newAfterLast`) is the base; savannah's default is off (Defaults.swift) |
| Unload Tab | — | Sleep (`unload`, `manual`), Tab (`manuallyUnloaded`, kept in the session), TabBar's menu, the marks dimmed and greyed | Search 1.0.25's Put to Sleep does part of it; savannah's also takes a pin, marks the tab and keeps that across launches, so it stays in its place |
| Sidebar sizing | SidebarSizing.swift, SavannahSettings, SavannahSettingsControls | Prefs (stored settings), Side (`gap`, `pinGap`, `inset`, the helm), TabBar (`Helm`'s width, the inset), AddressLine, Lights (`centre` 16 in rather than 26, set by Sidebar sizing; `shift`), Design's `Metrics` | Search's Roomier tabs and the narrow column are the base |
| Arc mode | ArcMode.swift, SavannahSettings, SavannahSettingsControls | Prefs (`arcMode`), Design (`Greys.chrome`: the raised greys), Spaces (`Browser.wash`: the gradient where a space has none), App (the card's corners, its shadow through CardEdge's `lifted`, CardHead's corners), PaneStage (the stage's cards' shadow, `ArcMode.lift`), Toolbar (CardHead's `corner`), Side (the live row's edge, the pinned squares' even grid, kept squares in a wide column, the spare room at the row's end), SplitTabItem (readable dim ink, the focused half's edge, Sidebar sizing's icon, a narrow one-line split's mark alone in the middle of its share, its cross in the mark's place) and AtRestLine (the port gives way before the host); sizes through SidebarSizing's defaults | Search's column, cards, space gradients and Liquid Glass are the base; Set Up Like Arc (Arc's habits) is Search's and stays apart |
| The card with the sidebar closed | FoldedCard.swift | App (`edgeToEdge` answers no while `FoldedCard.keeps`); Tests/fold_card.py (folded: a card, gap and corners) | Search goes edge to edge and square with the column folded away; savannah keeps the card, as Zen and Arc do. Square window corners with the column folded away is still Search's setting |
| Find on Page on glass | FindGlass.swift | Find (the pill on SwiftUI's Liquid Glass, centred); App (the bar's overlay centred, the marks' overlay); PaneStage (the bar centred, the marks' strip); PageFind (`marks`/`at` on Result, the page script's `savannahFlash` and `savannahMarks`, the match scrolled to the middle); FindStageTests (centred expectations) | Search puts the bar in the top trailing corner on white and scrolls a match only far enough to show it; savannah centres the bar on the Mac's Liquid Glass, marks every match down the edge, and centres and flashes the current one |
| Liquid Glass sidebar | SideGlass.swift (FaviconTint too) | Prefs (`sideGlass`, read and read again); App (the `sideGlass` environment, and `sideGlassTab` for the pane's favicon colour); AddressLine (the column's address bar on glass); Side (PinSquare: each square a tile of glass, the live one brightest); LiquidTab (LiquidPane: SwiftUI's glass for the tab you're on, the spring's clock from a view of its own); SavannahSettings and its controls (the switch); FollowFileTests, SavannahSettingsTests | Search lays greys under the address bar and pinned squares and a clear AppKit pane under the tab you're on; savannah, with the switch on, puts all three on SwiftUI's Liquid Glass: clear for the address bar and the pins, regular for what you're on, with a breath of white, or the favourite's own favicon colour, slightly |
| Clean look, the sidebar's side | CleanLook.swift (SidebarSide too), SavannahSettings, SavannahSettingsControls | Prefs (`cleanLook`, read and read again, put back as Arc mode is); App (the `cleanLook` environment); Side (back, forward and reload at the lights' row's far end, KeepLine dashed and shown under the pinned squares too, Clean look's New Tab row, Door's larger lighter symbols); TabBar (Helm's chevrons and its symbols' size); ColumnMenu (Move Sidebar to the Right or Left); Side's FoldDoor and `foldDoor` (as wide as back, forward and reload, Navigation icon size); AddressLine (the site in semibold, its buttons under the pointer); sizes through SidebarSizing's defaults; FollowFileTests | Search's column, its New tab position, the fold door and the keep line are the base; savannah's switch sets them the way the newest glass browsers lay out their sidebar, and puts them back |
| Icons in right-click menus | MenuIcons.swift, SavannahSettings, SavannahSettingsControls, SavannahBench (`popmenu`) | Links (started at launch) | none in Search; macOS 27 hides menu pictures unless an item asks, so each item dressed asks |
| The looks, shown | LookShowcase.swift | Settings (`section`: the three looks at the top of Appearance, one tagged line) | none in Search |
| The welcome, cleaner | WelcomeClean.swift, SavannahBench (`welcomepage`) | Welcome (the page on one pane of SwiftUI's glass; the first page's line; the third page, Make it yours, in place of Two ways to hold it and Coming from Arc?; the shortcuts folded under one line); Welcome and OptIn (higher contrast text over the welcome's glass); App (the page it opens at, for the bench) | Search's welcome pages are the base; Set Up Like Arc stays in Settings › Spaces & Pins |
| Glass tuning, Transparency's range, the folded column's glass | GlassTune.swift, SavannahSettings | Glass (marked blocks), Prefs, Fold | Search's Glass, Transparency and Grain are the base |
| The switcher's glass look | — | TabSwitcher (one marked region) | Search's switcher, restyled |
| Copied address toast (⇧⌘C) | — | Browser (`announcedAddress`), App (the toast) | Search's "Address copied" line, replaced |
| savannah's defaults | Defaults.swift | Prefs (`register` as it starts, after a new install is told from an old one and before any read, outside test worlds; Sidebar sizing's sizes and Glass tuning's kept even when empty, so the defaults don't come back; `newTabAfterLast`, links as tabs, pin after the last tab) | Search's defaults stay in Search's code; savannah's look (the clean look on Liquid Glass, Sidebar sizing's sizes, Glass tuning, the column's foot bare, tabs in high contrast and new ones on top, Spaces) is registered over them, with the sidebar on Search's left |
| A private window's dashed edge | PrivateBorder.swift | App (one overlay over the window's view) | none in Search: a private window or tab looks like any other |
| The space's colour picker | SpaceColourPicker.swift, SavannahBench (`spacecolour`) | SpaceGradient (`SpaceLookPopover.show`: savannah's picker as the popover's view, dark, above a click low in the window, shown for a run asked to be seen) | Search's SpaceLookPicker stays, unused; its look editing (`chooseLook`, `editGradient`, `setSpaceStrength`) is the base |
| The New Tab menu | CleanNewTabMenu.swift (Close Duplicate Tabs too), CleanLook, SavannahBench (`newtabmenu`) | none: Browser's `summon`, `recentlyClosed`, `reopen`, `clearTabs` and `closingTogether` are called as they are | Search's Clear is its Close All Tabs |
| The address bar's loading glow | AddressGlow.swift | AddressLine.swift: one `.overlay` on the bar | Search's loading line runs along the window's top and lets go once the document is in; the glow fills the bar until the page has loaded |
| Copying without trackers, the keys' hint, picked tabs as Markdown | Copying.swift | Browser.swift: copyAddress and copyMarkdownLink clean the address; TabBar.swift: one menu item | Search cleans only Copy Clean Link (⌥⇧⌘C); Dia cleans every copy |
| Reload Every | ReloadEvery.swift | TabBar.swift: one menu in the tab's menu | Search has no timed reload |
| Tab groups among the tabs, polished | GroupPolish.swift | Side.swift: the column plan adds the groups under the line, the line's counts, a card behind each group; TabGroups.swift: the heading's dot, folded icons and count, and its + | Search keeps groups above the line with the pins (Clear keeps both); savannah lays them among the tabs, Clear still keeping them. Off in Settings, Search's place |
| The sound bars | SoundBars.swift | Side.swift: Speaker draws them while the tab plays | Search shows a still speaker |
| Popups on tinted Liquid Glass | ToastGlass.swift | App.swift: the bottom line and the hint; Sharing.swift: ⇧⌘C's toast; Little.swift: the small window's line | Search draws them on its white ground |
| Squircles, not pills | Squircle.swift (a `Capsule` of the module's own, found before SwiftUI's); OasisOmnibox.swift (the field, its send button, its list); SelectionSearch.swift | none: Search's `Capsule()` and `Capsule(style:)` draw savannah's | Search draws pills with SwiftUI's capsule; savannah draws every one as a squircle. A merge that adds a capsule gets one too; `SwiftUI.Capsule` keeps a real pill |
| Lighter dark glass | OasisOmnibox.swift (`DarkGlass`, the field's glass); SelectionSearch.swift (its button) | none | savannah's own glass, lighter than Search's dark field |
| Every popup on the toast's glass | ToastGlass.swift (PopupGlass, PopoverGlass, `popupTint`); FindGlass.swift (the find bar's) | App.swift: the window's `popupTint`, the new space card, the import card; PageQuestions, CardsUI, TabOffers, StatusLine, CaptivePortalBar, ExtensionsUI, AIAssist, AgentBanner, LinkChooserPanel, SplitView, Stage, DevMode, Spaces, SpaceSettings, Little, DownloadFlight, Plate: `.popupGlass(in:)` for the ground, hairline and shadow; Find.swift: no hairline or shadow; Design.swift: PopoverGround's macOS 26 branch | Search draws its popups white with a hairline and a shadow; savannah draws every one on tinted Liquid Glass. A merge that adds one fails `testNoPopupIsLeftOnTheWhite` until it is on the glass too |
| Popups in the field's glass, popping in | ToastGlass.swift (the field's tint, PopIn); OasisOmnibox.swift (DarkGlass.tint(with:dark:), frost; the field light in light mode) | App.swift: the copy toast and ⌘F pop on their glass, the asks spring quicker (PopIn.spring) | Search fades and slides its popups in; savannah's spring in where they stand |
| Popups replay their pop | ToastGlass.swift (PopIn's replay, PopAgain, `popAgain`); FindGlass.swift (⌘F's findFocus) | Browser.swift: `announce` counts for the window; App.swift: the toast and the line take the count | Search changes a line's words in place; savannah pops it again |
| The Search button over selected words | SelectionSearch.swift; SavannahSettings.swift and its controls (the switch) | Tab.swift: the handler claimed and released, and the page script | Search offers Search with … only in the page's menu; savannah also puts a button over the words |
| No iPhone beta asks | none | IPhoneAsk.swift: `on` is false; Welcome.swift: the last page only with it; WhatsNew.swift: the card's block only with it; IPhoneAskTests, WhatsNewTests: turn it on | Search asks for its iPhone beta in About, Help, a blank tab, the welcome and What's New; savannah has none of them |
| The welcome's stage | WelcomeStage.swift (WelcomeStyle: off unless `welcome.stage`); WelcomeClean.swift: the colour row | Welcome.swift: the backdrop, the icon, the title and the dots, and `plainGlass` | Search's welcome stands on its plain ground, which is also savannah's default; the stage is opt-in |
| Each space's own glass | SpaceGlass.swift; SpaceColourPicker.swift: its sliders | Glass.swift: GlassGround's `space:` and its Transparency and Grain from it; App.swift, Side.swift: the window's space passed in; SpaceGradient.swift: Search's picker's sliders and preview; Spaces.swift: deleteSpace forgets it | Search's Transparency and Grain are one for every space; savannah keeps one each, Settings' the default |
| Real Liquid Glass | ToastGlass.swift (RealGlass, `glassCards`); GroupPolish.swift (GroupCard); LookShowcase.swift (CardGlass); WelcomeClean.swift | Welcome.swift: the Sync pane and Big button on it; Side.swift: no wash behind a group on glass | Search draws its panes and buttons with fills; savannah, on macOS 26, puts them on SwiftUI's glass |
| The live pinned square's corners | — | LiquidTab (`LiveLensMark.corner`, the pane's radius), Side (`LiveMatch`'s corner, the pinned square's own) | Search's pane is 9 round for rows and squares alike |
| Settings switch to VoiceOver, Settings in a narrow tab | SettingsFit.swift | Settings (`Switch`: its toggle role, On or Off, Space flips it, named after its `SettingRow`; the tab measured at its pane's width, its sections in a menu over the pane when too narrow for the rail, Find keeping its words and the keys as the rail comes and goes, `SettingRow`'s control under its words in a very narrow tab), Plate (`Line`: its switch named, its control under its words too), ExtensionsUI (an extension's switch named) | Search's own control, made a toggle to assistive technology and the keyboard as SwiftUI's Toggle is |
| Updates off | — | Updater (`enabled`, off by the Info.plist's `SearchAllowsUpstreamUpdates`), Settings and the menu leave Updates out | savannah has no update feed of its own |
| Sidebar row visibility | — | Side (`ColumnWindow.shown`) | Search's row plan and drag geometry are the base; savannah reduces the offscreen buffer and prepares a viewport around the selected tab |

## Merging a new Search

0. Once per clone, add Search as the `upstream` remote (a fresh clone has
   only savannah's, and the merge stops until it's there):
   `git remote add upstream https://github.com/driceroland/Search.git`
1. `./savannah.sh merge`: fetches Search, merges its main on a branch of its
   own, `merge-search-<version>`, and lists the conflicts.
2. For each conflict, find the patch above and keep it, or apply the rule:
   Search's code wins where it does the same thing, better.
3. Read Search's changes to `Omnibox`, `Trouble`, `RestingLights` and
   `SiteCard` and carry what applies over to savannah's own versions.
4. `swift build`, `swift test` (compare failures with Search's own: a test
   that fails in Search fails here too, and a few tests drive the real mouse
   and fail where nobody is at the Mac), `./savannah.sh untagged`. While
   the merge is still open (conflicts settled, not yet committed) it counts
   against the Search being merged, `MERGE_HEAD`, so Search's own incoming
   changes (its `VERSION`, say) are never taken for unmarked patches; once
   committed, against the merge base as ever.
5. CHANGELOG-savannah.md says what changed for savannah; CHANGELOG.md stays Search's.
