<!-- [savannah] begin: savannah's own README. Search's, as Search writes it, is README-Search.md; refresh that copy at each merge and keep this one. -->
# savannah

A quiet Mac browser on Liquid Glass, with its tabs down the side. savannah
is [Search](https://github.com/driceroland/Search), the small WebKit browser
by [Office Commun](https://officecommun.com), with the oasis work laid on
top:

- Spoof Mode for the sites that watch you;
- a floating address field, as Zen has one;
- a sidebar drawn the way Arc, Zen and Dia draw theirs.

macOS 14 or later. Liquid Glass needs macOS 26; before that the glass is
dark. Free and MIT licensed.

---

## What savannah adds

### The look

- **Clean look.** The sidebar drawn plainly and roomily, as the newest
  glass browsers draw theirs:
  - the window's buttons set in from the corner, with back, forward and
    reload as chevrons at the far end;
  - the site alone in the address bar;
  - New Tab on top;
  - a dashed line between the pinned tiles and the tabs.

  It's on for a new install.
- **Liquid Glass sidebar.** The address bar, the pinned squares and the tab
  you're on are the Mac's own Liquid Glass. The pinned square you're on is
  tinted with its favicon's colour.
- **Arc mode.** Settings › Appearance › Window. The tabs go in a column on
  the left and the page sits on a rounded, lifted card. A space with no
  colour of its own gets a soft gradient.
- **Glass tuning** (experimental). Set by hand how much the window's glass
  blurs, how saturated and how light it is, and a colour over it. Each space
  keeps its own Transparency and Grain.
- **Sidebar sizing** (experimental). Set the column's row, title, pinned
  square and gap sizes yourself.
- **The space's colour picker.** Pick a colour by seeing it: a field of
  colours you drag a dot across, with + for a gradient and Subtle, Rich or
  Vivid.
- **Everything that pops up is on glass.** That covers the copy toast,
  Find, the site's questions, the panels and the popovers. Each one is
  tinted the space's colour and pops in with a small spring.
- **Squircles, not pills.** Every capsule is a rounded rectangle with
  Apple's continuous corners.
- **Small touches:**
  - grey traffic lights at rest (optional);
  - icons beside every item in right-click menus;
  - three bars that dance on a tab playing sound;
  - a dashed edge around a private window;
  - the page's card kept with the sidebar folded away;
  - Find on Page centred on glass, with every match marked down the edge.

### The address

- **New tab, as oasis has it.** ⌘T raises a search field over the page. No
  tab is made until you press Return or pick a suggestion.
- **The address, as Zen opens it.** A click on the address bar, or ⌘L,
  opens the floating field right where the bar is. It's wider, with the
  address selected and the suggestions under it. Escape puts it away.
- **The address bar's panel.** A Liquid Glass card that hangs from the
  address bar. It holds quick actions, your extensions as tiles, the site's
  switches, and its connection.
- **Search selected words.** Select some words on a page and a small Search
  button comes up over them, as in Dia and Arc.
- **Copying, as Dia does it.** ⇧⌘C and Copy as Markdown Link leave out
  tracking parameters, and say so when they did. Several tabs copy as a
  list of Markdown links.

### Spoof Mode

Spoof Mode is per website, as in oasis and Prism, and lets you choose what
the site sees. Turn it on in three ways:

- with ⌥⌘S;
- from the site card;
- with the theatre masks in the address bar's panel.

What it can hide or change:

- **Focus and visibility:** the page always looks visible and focused.
- **Fullscreen:** the page always looks fullscreen.
- **Keys:** keyboard shortcuts are hidden from the page.
- **Clipboard:** copy, cut and paste events are hidden from page scripts.
- **Right-click and selection:** the context menu can't be blocked, and
  selection always works.
- **Screen sharing:** the share can be reported as this tab or a whole
  screen, and the pointer is kept inside a shared tab's edge.
- **DRM:** the chosen browser's DRM support is reported.
- **Stay active:** you don't get set away on Teams and pages like it.
- **Identity:** the OS and browser the site sees, kept the same in the
  header, `navigator` and `userAgentData`.

**Type Clipboard** (⌃⌘V) types the clipboard into a field one character at
a time, on a spoofed site.

Spoof Mode is best effort. savannah runs on WebKit, not Chromium. The full
table of features and their limits is in [SAVANNAH.md](SAVANNAH.md).

### Tabs and pages

- **Reload Every.** Right-click a tab and pick an interval. The tab reloads
  on its own, for a dashboard or a queue left open. It never reloads a page
  you've typed into.
- **Unload Tab.** Puts a tab, or a pin, to sleep by hand. It stays asleep
  across launches.
- **A real error page.** A page that didn't load says what went wrong, with
  Reload and Go back. For a certificate problem, or a site without HTTPS,
  there's a way on under Advanced.
- **An empty window is allowed.** Closing the last tab doesn't open a new
  blank one.

### And everything Search does

Everything below comes from Search:

- the one field;
- tabs down the side, pins, spaces and profiles;
- split view and peek;
- an ad blocker that runs before the page;
- Hide Anything, reading mode and floating video;
- passwords and passkeys in the keychain;
- Chrome extensions on WebKit;
- sync between your Macs.

Search's own README, kept as Search writes it, is in
[README-Search.md](README-Search.md).

## What it doesn't do

- **It sends nothing of its own.** savannah adds no network requests to
  Search's. The only things that leave your Mac are the pages you ask for,
  their icons, and what you turn on yourself: Sync, Handoff, and the AI
  add-on's provider. Search's privacy table is in
  [README-Search.md](README-Search.md#privacy-concretely).
- **It doesn't update itself.** savannah turns off Search's updater,
  because Search's feed would replace savannah with Search. Pull and build
  again to update.
- **It doesn't ask about the iPhone beta.** That waitlist is Search's.

## Keyboard

savannah keeps Search's keys ([README-Search.md](README-Search.md#keyboard))
and adds these:

| Keys | What they do |
| --- | --- |
| `⌘T` | the floating new tab field |
| `⌘L` | the floating address field, over the bar |
| `⌥⌘S` | Spoof Mode for this site |
| `⌃⌘V` | Type Clipboard |
| `⇧⌘C` | copy the address, without its tracking |

## Building it

You need macOS 14 or later and the Swift 6 toolchain (Xcode 16 or newer).

```sh
./build.sh debug                 # build/Search.app, and [savannah].app beside it
./build.sh release dmg           # build/Savannah-<version>-<arch>.dmg
SEARCH_ARCH=x86_64 ./build.sh …  # Intel, under build/intel/
swift test                       # the unit tests, savannah's included
```

Copy `[savannah].app` to Applications. It shares a local Search build's
bundle identifier, and so its browser data. The build isn't notarized, so
the first launch needs a right-click → Open.

savannah's probes (Python, against a built app) are in `Tests/savannah/`,
next to Search's in `Tests/`. They run through the bench socket described in
[README-Search.md](README-Search.md#testing-it-without-closing-it).

## How it is kept

savannah patches Search; it doesn't fork it apart. Every new Search is
merged in from [`driceroland/Search`](https://github.com/driceroland/Search):

- **savannah's own code** is in `Sources/Search/Savannah/`.
- **Changes to Search's files** are as small as they can be, and each one is
  marked `// [savannah]`. Running `./savannah.sh untagged` lists any change
  that isn't marked.
- **Where Search and savannah overlap**, Search's code wins only where it
  does the same thing better.

| File | What's in it |
| --- | --- |
| [SAVANNAH.md](SAVANNAH.md) | every feature in detail, and how it's built |
| [PATCHES.md](PATCHES.md) | every patch, its hooks, and what to check at a merge |
| [CHANGELOG-savannah.md](CHANGELOG-savannah.md) | savannah's changes ([CHANGELOG.md](CHANGELOG.md) is Search's) |
| [CONTRIBUTING.md](CONTRIBUTING.md) | how to change it |

A very experimental port to Linux and Windows, in Rust, lives apart on the
[`port-rust`](https://github.com/imbencetsx/savannah/tree/port-rust) branch.

## Licence

MIT, as Search is; see [LICENSE](LICENSE). Search's code is © Office Commun.
"Search" and its icon are Office Commun's, which is why this fork goes by
another name and icon.
<!-- [savannah] end -->
