# savannah changelog

What savannah adds to Search, and changes in it, newest first. Search's own
changes are in [CHANGELOG.md](CHANGELOG.md), which stays exactly as Search
writes it, so merging a new Search never conflicts there. Every line here is
a patch listed in [PATCHES.md](PATCHES.md).

## Unreleased

### Added

- A popup asked for again replays its pop: ⇧⌘C pressed over and over
  (or any line put up again) springs the one toast up once more, and ⌘F
  with the bar open does the same, never a second one. `swift test
  --filter GroupPolishTests`
- Popups wear the floating field's own glass: in dark mode its smoke,
  in light mode white frost with a soft shadow (the new tab field too),
  the space's colour in either. They pop in at once, from a touch smaller
  with a little spring, where they faded or slid up. `swift test --filter
  GroupPolishTests`
- Every popup is on the copy toast's glass: the site's questions (camera,
  microphone, passwords, cards), ⌘F, the tab offers, the status line, the
  captive portal and extension bars, the AI and agent cards, the link
  chooser, the panels (bookmarks, passwords, archive) and the popovers are
  Liquid Glass tinted the space's colour, not Search's white with a shadow.
  ⌘F stays where it was. `swift test --filter GroupPolishTests`
- savannah's dark glass is lighter: the floating address field and the
  Search button over selected words carry one shade of black (`DarkGlass`,
  0.42 where it was 0.6), so the page shows through them like smoke.
  `swift test --filter SelectionSearchTests`
- Squircles, not pills, all through the app: every capsule, Search's and
  savannah's, is a rounded rectangle with Apple's continuous corners, its
  corners a share of its height (small dots and bars stay round). The
  floating address field is one, and the Search button over selected words
  is bigger and one too. `swift test --filter SquircleTests`
- Select words on a page and a small Search button comes up over them, on
  the dark Liquid Glass of the floating new tab field, as Dia and Arc offer
  it; a click searches them in a new tab. It goes with the selection, or on
  a click, a key or a scroll, and leaves words in a field alone. Settings ›
  Links › Search button on selected words. `swift test --filter SelectionSearchTests`
- The tab column keeps fewer offscreen rows mounted when scrolling large
  tab lists or switching spaces.
- No more asks for Search's iPhone beta: not under the version in About, in
  Help, on a blank tab, as the welcome's last page, or in What's New.
  (Settings › About keeps its field, in case you want it.)
- The welcome is Search's own plain monochrome one again by default: its
  ground, mark, name, dots and greys. The stage (evening lights, rising
  icon, glass panes) is still there, on with
  `defaults write <bundle id> welcome.stage -bool true`.
  `swift test --filter WelcomeStyleTests`
- Each space keeps its own Transparency and Grain: moving them in one
  space's Colour picker leaves the other spaces as they are. A space you
  haven't set wears Settings' (the default for every space).
  `swift test --filter SpaceGlassTests`
- Real Liquid Glass in place of drawn glass: the welcome's pane, its
  Continue and Back, and its look cards; the tab groups' cards; and the
  popups, lighter tinted and answering the pointer.
- The welcome's evening is in oranges and greens: the savanna's sun and
  its grass.
- The welcome is a stage: a savanna's evening of slow-drifting lights
  under a fine grain behind its pane of glass, the icon rising in with a
  breathing glow, the name set down a letter at a time, and the page
  you're on a longer dot. Make it yours has a colour for the first space,
  and the lights turn to it. Still with Reduce Motion.
  `swift test --filter WelcomeStageTests`
- Tab groups lie among the tabs, under the dashed line and over the New
  Tab row, not up with the pins; Clear still keeps them. Each is set apart
  by a soft card, a rail down its tabs in its colour and a dot by its
  name; folded, it shows its tabs' icons and how many; under the pointer,
  a + opens a new tab in it. Settings › Appearance › Tabs › Tab groups
  among the tabs puts them back above the line.
- A tab playing sound shows three little bars rising and falling where
  the speaker was; the speaker comes back under the pointer, to mute it.
- Every popup, ⇧⌘C's, the line at the bottom, the small window's and the
  hiding mode's hint, is on Liquid Glass tinted the space's colour, with
  rounded corners. `swift test --filter GroupPolishTests`
- Small things done as Dia does them:
  - ⇧⌘C and Copy as Markdown Link leave out what only tracks a click
    (utm_source, fbclid and the like), and the line says "Copied a clean
    link, without trackers" when they did. Settings › Browsing › Links ›
    Copy links without trackers turns it off.
  - Copy Address from a right-click menu says "Next time, ⇧⌘C", the first
    three times.
  - Tabs picked together: Copy as Markdown Links, one linked title a line.
  - A tab's menu has Reload Every: 1, 5, 15 or 30 minutes, or an hour. A
    page asleep, still loading or with something typed into it is left
    alone. `swift test --filter "CopyingTests|ReloadEveryTests"`
- While a page loads, a refresh as much as a link, the address bar's
  foot, the straight edge between its curves, fills from the left as far
  as the page has come, in the space's colour and a whitened tint of it
  flowing along with a white glint (white and greys in a dark window
  with no colour, a soft dark line in a light one); once the page is in, the
  light runs to the end and fades. Still with Reduce Motion. `swift test --filter "AddressGlowTests|LoadProgressTests"`

### Changed

- The README is savannah's: what savannah adds, what it doesn't do, its
  keys, how to build it and how it's kept on top of Search. Search's own
  README is kept word for word in README-Search.md.
- Dark welcome pages use brighter text and a deeper glass pane for the import, iCloud, and setup controls.
- The space colour picker's dots each have VoiceOver controls (their
  hue round in steps, more or less colour), and Grain no longer changes a
  plain colour into a gradient or misses VoiceOver's steps.
- Close Duplicate Tabs closes grouped duplicates too, rather than putting
  them away, and ⇧⌘T brings them back.
- Choosing the Clean look with Arc mode also on lays the column out again;
  ⌘T's field centred on the window keeps clear of the column by its own
  width.
- Search 1.0.26 merged in, with savannah's patches kept: Search's sleep
  moon shows on a tab unloaded by hand too, Bold is a fourth strength in
  the space colour picker, Split View's pinned pair and the icons column's
  titles keep Sidebar sizing's sizes, the field over a split's pane is cut
  to the page's rounded corners, and a swipe between spaces carries the
  colour on savannah's glass as well.
- A space's Colour… is a picker you can see: a field of the colours
  themselves, one dot a colour (+ for a gradient of two or three), how
  strongly it shows above it, the colours and ready-made gradients in a
  row, grain on a wave, the gradient's way on a dial and, on glass, the
  transparency. It opens where its menu was opened, on dark glass.
- The ⌘T and ⌘L field and its list are dark glass, white type, whatever
  the page behind: a white page no longer washes them out.
- Clean look's New Tab chevron opens Search Tabs…, Open Tabs and Recently
  Closed lists, New Tab, Window and Private Tab, Close Duplicate Tabs
  and Close All Tabs, each with its icon. Pictures SwiftUI gives menu
  items show on macOS 27 too.
- The pinned square you're on, on Liquid Glass, has the same corners as
  the others.
- A private window, or a window showing a private tab, has a dashed line
  round its edge, on its corners, so it is told apart at a glance.
- savannah starts with its own look: the Clean look on Liquid Glass, with
  Sidebar sizing's tuned sizes, the window's glass tuned darker and
  clearer, the column's foot without bookmarks, extensions or profile, tabs
  in high contrast with new ones on top, Spaces on, the loading line with
  the column folded, fading scroll bars, animated downloads, and the Mac's
  own picture in picture. The sidebar stays on the left. A choice already
  made stands; every one can still be changed in Settings.
- The traffic lights are the Mac's own again, in colour while the window
  is in front. The grey ones are a switch now, off unless turned on
  (Settings › Appearance › Grey traffic lights).
- With the Liquid Glass sidebar, the favourite you're on is glass slightly
  tinted with its own favicon's colour, and every favicon is at full
  strength again, not dimmed while you're not on it.
- Sidebar sizing has Navigation icon size: back, forward, reload and the
  sidebar's button, whose width now follows Navigation button width too.
- A right-click on the sidebar moves it to the window's other side (Move
  Sidebar to the Right, or Left).
- Settings › Appearance opens with the three looks side by side,
  [savannah], Arc mode and Clean look, each a small picture of the window;
  a click puts one on.
- The welcome is cleaner: each page on one pane of Liquid Glass, a
  one-line hello, and a Make it yours page with the three looks, light or
  dark (each its own picture) and where the tabs go. The long list of
  shortcuts is folded under one line.
- Clean look (Settings › Appearance): one switch for a roomy, plain
  sidebar. The window's buttons sit 25 in and 23.5 down with the sidebar's
  button beside them, and back, forward and reload are chevrons at the far
  end. The address bar is 34 tall and shows the site alone in semibold,
  with its buttons only under the pointer. The pinned tiles are 40 tall
  with 6 between them, then a dashed line, then New Tab on top with a menu
  of the other ways to open one. The column is 240 wide, on Liquid Glass
  where the window is. Turning it off puts back what it changed.
- Right-click menus have a symbol beside each item: the tabs', the pins',
  the sidebar's and the page's. On unless turned off (Settings ›
  Appearance › Icons in right-click menus). On macOS 27, which hides menu
  pictures unless asked, each item asks.
- Find on Page (⌘F) sits centred at the top of the page, on the Mac's own
  Liquid Glass (SwiftUI's glass, as the Mac's own controls are). Every match
  is marked down the page's right edge, the one you're on larger and
  orange, and each step brings that match to the middle of the screen and
  flashes it.
- With the sidebar closed (⌘S), the page stays a card: its gap all round
  and its rounded corners, as in Zen and Arc, rather than edge to edge
  with square corners.
- In Arc mode, with the address bar in sight, the tab you're on shows its
  title, not the address again, in the column and in a split's row alike; a
  page that isn't secure still says so. A port is shown whole or not at all.
- savannah is kept as patches on Search: what is only savannah's lives in
  `Sources/Search/Savannah/`, `Tests/SearchTests/Savannah/` and
  `Tests/savannah/`, and Search's own files carry only short hooks into it,
  each marked `[savannah]`. `./savannah.sh` shows how much of Search it
  touches, finds a change left unmarked, and merges a new Search.
  PATCHES.md lists every patch, its hooks and where it overlaps Search;
  README.md is Search's again, and savannah's own page is SAVANNAH.md.
- Search 1.0.25 merged. Its Liquid Glass on pinned squares (Settings ›
  Glass on pinned squares) replaces savannah's own glass on the live pin:
  the same thing, gliding from square to square. Back, forward and reload
  go down to a row of their own under 176 points, as in Search, sized by
  Sidebar sizing.

### Added

- Settings › Appearance › Tabs › Liquid Glass sidebar, on unless turned off:
  the address bar, each pinned square and the tab you're on stand on the
  Mac's own Liquid Glass (SwiftUI) instead of grey. The address bar and the
  pinned squares are the same clear glass, a square you're not on with its
  icon quieter; the square and the tab you're on are the regular glass, more
  there with only a breath of white, gliding from tab to tab. Only while the window
  is Liquid Glass, with titles in the column. `swift test --filter SideGlassTests`
- A click on the address bar, or ⌘L, opens the floating field right where
  the bar is, as Zen's does: wider than the bar, on glass, the address
  chosen to type over and the suggestions under it, the bar's own words
  stepping aside beneath it (Settings › Window ›
  Clicking the address opens the floating field, on unless turned off).
  `swift test --filter FloatingAddressTests`,
  `python3 Tests/savannah/floating_address.py OUT`
- The field in the middle says where Return goes, This tab or New tab,
  while there are words in it.
- The floating field and its suggestions are the Mac's own Liquid Glass
  from macOS 26, in the window's light or dark.
- Arc mode (Settings › Window): the window drawn as Arc, Zen and Dia draw
  theirs. Turned on, the tabs go into a column on the left and the page onto
  a card; turned off, what was there comes back. While it is on, the tab
  you're on is raised off the column, the pinned tabs are tiles, the rows
  are roomier, the card is rounder with a shadow, and a space with no colour
  is washed with a soft gradient (a regular window's only: a private one
  keeps its own look). With Liquid Glass on, the rows and tiles are glass.
  Two pages side by side are lifted too, turning it off puts back the side
  and the icons the column had, and the pinned squares follow Bigger pinned
  squares. The tab you're on has a fine edge, the pinned squares keep one
  size from row to row, and the dimmer text reads at 4.5:1 on the colour.
  `swift test --filter ArcModeTests`; `Tests/savannah/look.py` pictures the
  window in each state.
- Spoof Mode › Stay active, off until you turn it on: the page moves the pointer a little now and then on spoofed websites, and while the Mac is idle the app moves it into the page in the window in front, to help Teams and similar sites keep showing you available. `swift test --filter SpoofStayActiveTests`, `python3 Tests/savannah/spoof_presence.py`
- Settings › Appearance › Window › Glass tuning (Experimental), off unless turned on: the glass's own blur and saturation, its brightness, and a colour of your own over it, Frosted or Liquid Glass. `swift test --filter GlassTuneTests`
- Settings › Appearance › Tabs › Sidebar sizing (Experimental), off unless turned on: the column's rows, gaps, icons, address bar and top bar in points, and where the traffic lights sit. `swift test --filter SidebarLightsTests`
- Closing the last tab goes to a pin, or leaves the window empty, rather than a tab called New tab. `swift test --filter LastTabNewTabTests`
- The window's buttons show their colours under the pointer, and the address bar's placeholder reads on glass.
- Links from other apps open as a full tab in the window you were in.
- Default browser: any copy of the app counts as savannah, and the copy that
  asks is the one links go to.
- ⌃Tab switcher on Liquid Glass, as the Mac's ⌘Tab.
- Spoof Mode lets plain keys reach the page, so a video player's own keys work.
- The address bar's panel: the site's switches, its extensions and quick
  actions in a popover of Liquid Glass (SiteHub).
- Spoof Mode, per website, with tab and screen sharing; Type Clipboard
  (`⌃⌘V`); oasis's ⌘T field over the page. See SAVANNAH.md.

### Fixed

- Settings in a tab under 500 points wide: the pictures in Appearance wrap
  onto a second line instead of running off the edge, and every line under
  a row stacks its control under its words. ⌘T's floating field over a
  narrow page fits it, and says "Peek" when it will open in the peek.
- A peek's floating field keeps the address under the page it was opened
  over, as wide as that page, on a page Settings or History draws too.
- The split line in a narrow sidebar: a page that plays or loads shows that
  in the mark's place, and the cross takes the mark's place on hover.
- Review fixes (PR #18): a bookmark row saves only what was changed in it;
  the pairing code field is reachable with VoiceOver; tabs moved to another
  window keep their order and aren't swallowed as blanks; form filling
  skips hidden fields; a space swipe that another one overtook no longer
  glides; History's spread opens the page it lists; full-screen honours
  Reduce Motion; PDF exports wait their turn and keep the side scroll;
  connection warnings clear with the page; the grey lights follow the
  window becoming key; the navigation buttons under the lights fit a narrow
  column; scripts for subframes run in subframes; a YouTube video paused
  at its start, or after a stall, stays paused; an agent's session asking
  for a space that is gone is refused before it is admitted.
- A user script that waits for the page to load runs only if the page is
  still at the address it was checked on (one moved to an excluded path
  first doesn't get it); a release's feed replaces the last one only once
  it is signed; a native host's helper found as its connection ended is
  still stopped if Search quits first.
- More from the review of #18: a camera or microphone yes held while the
  tab has them paused is refused if the site was blocked meanwhile, and
  a location or notification yes is never held; an agent asking for a
  space its window can't go to is refused; a bookmark row saves only the
  field you edited; a file's tab going from a window of pins leaves the
  window open; Spoof Mode off for a site a parent's rule covers opens
  Settings, with the card closed first; the address bar panel's Secure
  is the page's on screen; the floating field from the address bar hides
  the page when set to, says "New tab" from ⌘K, and keeps its colours on
  selected words; Arc mode off puts back icons ⌘S made, and is put back
  the same way when turned off from outside; each switch beside a label
  says its own name; a script's @match keeps its query as written; a
  release's feed goes with its own payloads, and publish.sh checks them.
- A password typed into a sign-in the page then hides and sends by itself
  is offered as it was typed while it showed, never read from the hidden
  box; "Always allow" for an agent is remembered only once it has reached
  its space; a private window's camera yes, held while paused, waits too.
- Settings in a very narrow tab puts each row's control under its words,
  which broke a letter to a line beside a picker; the sections' menu and
  Find a setting stay inside the tab, whatever the section's width, and
  Find keeps its words and the keys as the tab narrows or widens past the
  list of sections.
- The switches in Extensions say their names to VoiceOver too.
- ⌘T's floating field over a page too narrow for it (a wide sidebar in a
  small window) is the window's, high up, as in a narrow split's pane.
- A four-page split on one line in a narrow sidebar keeps every icon, each
  in the middle of its share.
- Arc mode keeps no empty places beside a row of pinned squares alone, so
  widening the sidebar never halves a lone pin.

- Settings in a tab too narrow for its section list beside it (a wide
  sidebar in a small window) has the sections in a menu above the page,
  beside Find a setting, rather than the list taking the whole tab.
- Every switch in Settings says its setting's name to VoiceOver.
- A Spoof Mode website's Subdomains switch keeps the keys when it's
  flipped with Space: the row lays out by the name's widest, so switching
  never moves it, and it's the same switch whichever way the row is laid.
- Widening the sidebar in Arc mode never shrinks the pinned squares: they
  stop at 2.4 times their height and the room left goes at the row's end.
- A split on one line in a narrow sidebar shows each page's icon alone,
  its cross in the icon's place under the pointer, never running under
  the page.

- Settings' switches are switches to VoiceOver (a toggle, On or Off) and
  to the keyboard (Space flips one), and the site panel's symbol tiles say
  what they do.
- Spoof Mode's websites in a narrow Settings window: the name has its own
  line and the controls keep together under it, never a word at a time.
- Arc mode: a private window keeps Search's greys (no raised rows, no live
  row's edge), pinned squares in a wide column stay squares with the spare
  room at the rows' end, a split's focused half has the live row's edge
  and Sidebar sizing's icon size, and Copy Address and Site Settings read
  at 3:1 on a Vivid wash.
- Sidebar width in Settings starts at 120, the narrowest the column with
  its titles is drawn.
- ⌘T's field over a peek keeps its width when the peek is closed under it.

- Shift-Return over a peek searches in the peek, as Return goes there,
  rather than in the tab behind it; so does a suggestion clicked there.
- The field opened from the address bar goes to the bar in sight: after
  the tabs move to the top or the column to the other side it no longer
  opens where the bar was. Above the page it stays clear of the window's
  buttons on either side of it, and where that leaves too little room it
  opens under them.
- A click beside that field puts it away, a locked site with it, where
  Escape lets go of the site first.
- A blank tab's address bar, clicked, is edited in the bar, not in the
  field in the middle, with what was typed there, and a locked site shows
  in the bar too. ⌘L straight after opening a blank tab no longer leaves
  the keys with the window; they are given back only while the window
  itself holds them, never taken from a page or another field.
- ⌘T in a split's pane too narrow for the field opens it over the window,
  decided as it opens: resizing the window while typing no longer moves it
  and selects what was typed.
- ⌘T with a peek in front opens the floating field over the peek, not a
  blank tab under it. Return opens the new tab and puts the peek away, as
  choosing another tab does (unless Peek stays with its tab), Shift-Return
  too, and closing the peek while typing leaves the field and its words
  where they are. ⌘L after ⌘T there edits the peek, and the field keeps
  clear of the peek's buttons beside it.
- The window no longer redraws its content twice per step of a sidebar
  drag while the field is closed.
- A site chip in a narrow field no longer leaves the words no room: its
  name gives way first.
- The picked suggestion's second line reads on the light selection.
- The address bar's panel no longer says Secure for a page whose certificate
  was let through under Advanced, and leaves out its Settings heading when
  the site has no switch to show.
- Spoof Mode for This Site no longer takes Spoof Mode off every subdomain of
  a parent domain's rule: it opens Settings › Spoof Mode, where that rule is.
- Settings' find field shows Spoof Mode's switches as they stand, not as
  Always on.
- ⌘T in a window left empty is the floating field; Escape leaves the window
  empty rather than with a blank tab.
- In a narrow column the address keeps its room (Copy Address steps aside;
  ⇧⌘C still copies), and Sidebar sizing keeps the window's buttons inside the
  top bar, off back, forward and reload.
- Typing works on pages Spoof Mode is on for. Text selection hid the caret of
  the box being typed in too, so editors such as ChatGPT's put each letter at
  the start and Backspace deleted nothing. A page now sees the caret where you
  type; text selected elsewhere on the page stays hidden from it
  (`Tests/savannah/spoof_editing.py`).
- Failed loads show a full-page error with retry and Back. Eligible insecure connections offer a certificate-specific exception or a one-time HTTP retry under Advanced.
- The folded sidebar keeps its Liquid Glass surface when it hovers over a page, follows the window's corner radius, and shades the page beneath the glass with a fade past its inner edge.
- The address bar opens short hosts with a port and IP addresses directly over HTTP. A bare short name such as `lab-02` still searches.
- YouTube's unread count stays out of the tab bar and sidebar. Instagram uses a compact badge beside its title.
- The window buttons keep their native shape and shading in gray until the pointer reaches them.
- Closing the last regular tab selects a pinned tab if one is available, or leaves the window empty when there are no tabs left. Putting away the last open pin leaves the pins available in the sidebar.
