# Sticky Notes: plan

Short notes and reminders kept on a page or on a whole site, shown as a tiny
sticky-note mark in the address field of whichever tab carries one. Off until
the person turns on **Settings › Use Sticky Notes**.

> Do not use this feature for storing usernames and/or passwords. It's just
> for informational notes and reminders. (Passwords belong in Passwords.)

---

## 1. What a note is

```swift
struct PageNote: Codable, Identifiable, Equatable {
    enum Scope: String, Codable { case page, site }
    var id: UUID
    var scope: Scope
    var key: String        // page: History.identity(for: url); site: registrable domain
    var url: String?       // page notes: the address it was left on (to open it again)
    var title: String      // the page's title, or the site, when it was written
    var text: String       // plain text of the note: search, previews, the Notes list
    var rich: Data?        // built: RTF of bold, italic, links and lists only, nil for plain text;
                           // each picture a U+E000 marker (RTF drops U+FFFC), never its bytes
    var images: [UUID]?    // built: the pictures, in the markers' order (NoteImages, below)
    var created: Date
    var edited: Date
    var deleted: Bool?     // tombstone so a delete syncs; dropped after 30 days
}
```

- **Page note**: keyed the way History already matches a page
  (`History.identity(for:)`, History.swift:64), so `#fragments` and the
  usual noise don't make a second note, and with a leading `www.` dropped,
  so `www.site.com/a` and `site.com/a` are one page.
- **Site note**: keyed by `Registrable.domain(of:isSuffix:)`
  (Registrable.swift:4), the registrable domain (eTLD+1). So
  `www.site.com`, `site.com` and `shop.site.com` share one site note, and
  `bbc.co.uk` is handled correctly where "the TLD" taken literally would not
  be. Decided: every subdomain shares the site note.
- A page can have **both** a page note and a site note; they show as two
  stickies stacked (§5).
- Not on `search://` pages, `file:`, `data:`, `about:`, or a blank tab.

## 2. Storage

- New `StickyNotes` (`ObservableObject`) per profile, owned by `Browser`
  next to `bookmarks`, `history` and `archive`, with a lookup for the active
  tab: `notes(for url) -> (page: PageNote?, site: PageNote?)`.
- Kept in its own file in the profile folder (`Notes.json`, written the way
  BookmarksFile.swift writes bookmarks: atomic, debounced, kept on quit).
- *(Built, step 3: in `note-images/` for Personal and `note-images-<uuid>/`
  for other profiles, beside notes.json; tidied when the notes are read at
  launch, never while running, so an undone delete keeps its pictures. A
  picture given only as a link is not fetched yet: it goes in as a link.)*
- **Images dropped into a note** go in `Notes/Images/<uuid>.jpg|png` beside
  it, scaled down on the way in (longest side ≤ 1600 px, re-encoded, so
  no page metadata or tracking pixels come along), at most 20 per note.
  An image no note refers to any more is deleted at the next tidy.
  Dragged images are taken from the drag's own data; an image only given
  as a link is fetched once with the tab's own session, then kept.
- **Clear History does not clear notes** (they're things you wrote, like
  bookmarks). Deleting a profile deletes its notes. Settings gets a
  "Delete All Notes…" button with a confirmation.
- **Private windows and private tabs: notes are hidden entirely.** No mark
  in the address field, no sticky, no Add/Edit Note in any menu, command or
  shortcut, no Notes button in the tray and no Notes page; the store isn't
  even read for them. A note can't be made from a private tab, so nothing
  records that you were there. (Same check every touch point uses:
  `prefs.stickyNotes && !browser.privateWindow && !tab.shy`.)

## 3. The setting

- `Prefs.stickyNotes: Bool`, key `notes.on`, **off** by default
  (Prefs.swift, beside the other `@Published` prefs).
- Settings section (Settings.swift) "Sticky Notes":
  - Toggle **Use Sticky Notes**.
  - The warning, always visible under the toggle, in the caution style:
    *"Do not use this feature for storing usernames &/or passwords. It's just
    for informational notes & reminders."*
  - Sub-toggle **Sync notes** (only shown when Sync with iCloud or Sync Macs
    through a folder is on).
  - Pill **Show All Notes…** and **Delete All Notes…**.
- SettingsIndex.swift entry so it's findable ("note", "sticky", "reminder",
  "annotate", "memo").
- Turned off: every mark, menu item, the tray button and the page disappear;
  the notes themselves are kept (and keep syncing nowhere) until deleted.

## 4. The mark in the address field

A tiny sticky note (custom 12 pt glyph: a yellow square with a folded
corner; SF Symbol `note.text` as the fallback), **always there** on any
page a note can be left on (setting on, not private, not a `search://` or
blank page), in the same place whether or not the page has a note:

- **No note**: faint, in the field's grey (about the Helm's dimmed 0.5),
  outline only. Click: a new, one-line sticky opens on the page, ready to
  type into or drop on.
- **Has a note** (page or site): the full light-yellow glyph. Click: the
  sticky opens with the note.

It never moves or appears/disappears as notes come and go, only changes
fill, so the field doesn't shift. It belongs to *that field's tab*,
so each place the address shows carries its own:

| Where the address shows | File | How |
|---|---|---|
| Sidebar tab row (the active tab is the field) | TabBar.swift:1223 `titled` | `NoteSign(tab:)` after `TranslateSign` |
| Address line across the top | AddressLine.swift | `NoteSign` in its trailing buttons |
| Field over the page / high in the window | App.swift:1149, 1164 (`Omnibox`) | `NoteSign` in the Omnibox's trailing row |
| **Each pane of a split** | SplitView.swift:224 (`Omnibox(…, tab: tab.id)`) | bound to that pane's tab, so the left and right panes each show their own |
| Address field in other windows | per window `Browser` | the same view, so every window follows its own active tab |

- `NoteSign` observes the tab's `address` and the `StickyNotes` store, so it
  goes faint or full as you navigate (same pattern as `BookmarkDoor.Kept`,
  Bookmarks.swift:1382).
- Hidden while the field is being typed in.
- Hover: `help` shows the first line of the note, or "Add a note" when
  there is none. Click: opens the sticky on the page (§5); clicked again
  while it's open, it closes it. A new sticky closed while still empty
  leaves no note behind.

## 5. The sticky on the page (editor)

Not a popover: clicking the mark **puts a light-yellow sticky across the
top of that tab's page**, and the page sits below it. It's a native view
laid over the top of the tab's web view (in the tab's page container, so a
split pane gets its own sticky over its own page), **not** HTML put into
the page: the site can't read it, restyle it or break it, and it works on
every site.

- **Height follows the content.** It grows as you type or drop things in, up
  to about 40% of the page's height, then scrolls inside itself. The page
  below moves down by the sticky's height (web view inset), so nothing on
  the page is hidden.
- **A brand-new note starts about one address-field high** (one line, with
  "Write a note, or drag text or images here" as placeholder), ready to be
  typed in or dropped on.
- **Drag in from the page**: selected text, links, and images (and images
  or text from other apps or Finder). Text keeps simple formatting (bold,
  italic, links, lists); images keep a size that fits the sticky's width,
  can be resized by their corner, and click to open full size. Paste works
  the same as drop.
- **Close** with the × in the sticky's corner (or Escape while in it). The
  note stays saved; the mark in the address field brings it back. Whether
  it's open is remembered per tab, so switching tabs and returning keeps it
  as you left it.
- **Page note and site note: two stickies, stacked.** The site's on top
  (it's the broader one, the same on every page of the site), the page's
  under it, a hairline between. Each grows with its own content; together
  they still stop at about 40% of the page's height, each then scrolling
  inside itself.
- Each sticky has a thin strip at its top: its label (**This site ·
  google.com** or **This page**), "Edited 3 Dec", a ⋯ menu (Copy Note,
  Delete Note, Add a Note for This Site / This Page when the other doesn't
  exist yet, Show All Notes), and its own ×.
- The mark opens and closes both together; each × closes only its own
  sticky (the mark then reopens both).
- Saved as you type (debounced); Delete is undoable from Edit › Undo and
  the Notes page.
- The warning in small grey text at the sticky's foot while it's being
  written in (hidden once the note has text and you've left it, so it
  doesn't nag).
- **Never opens by itself.** Arriving on a page with a note shows only the
  mark in the address field; the sticky opens when you click it or choose
  Add/Edit Note.
- Colours: light yellow in light mode, a dimmed warm yellow in dark mode,
  ink always readable (contrast checked as the High Contrast Text pref
  does).
- Light guard: if the text looks like a credential (`password:`, `pw:`,
  `pin:`, `login:` followed by text) a yellow line says "Passwords belong in
  Passwords, not in a note." with a button to open Passwords. Never blocks
  saving.

## 6. Every place to add or edit a note

Rule: **wherever you can bookmark a page, you can leave a note on it.**
Each item reads "Add Note…" or "Edit Note…" depending on whether one exists,
as a submenu, "Note on This Page… / Note on site.com…", which opens that
sticky on the page.

| Touch point | Today's bookmark item | File |
|---|---|---|
| Bookmarks menu (menu bar) | Add This Page / Edit Bookmark… | App.swift:473 |
| Keyboard shortcut + command | `bookmarks.add` ⇧⌘B | Shortcuts.swift:369 → new `notes.add` (key to pick, e.g. ⌥⌘N, checked against Shortcuts) |
| Command field ("> note") | `bookmarks.add` keywords | AddressCommands.swift:143-149 |
| Tab right-click (sidebar / tab bar) | Bookmark This Tab | TabBar.swift:2304 (`TabMenu`) |
| Page right-click | Bookmark This Page | Tab.swift:3434 |
| **Address field right-click** | none yet | Omnibox.swift:1073 & 1096 (`WebsiteAddressField` / `AddressEditor.menu`) — add Note items, also when not editing |
| Bookmarks panel foot | Add This Page / Edit This Bookmark… | Bookmarks.swift:1566 |
| Pinned tab right-click | (pins' menu) | TabBar.swift `PinLine` / pin menus |
| Split pane's own menu | — | SplitView.swift |
| Bookmarks bar item right-click | Edit Address… | BookmarksBar.swift:266 → "Note…" for that bookmark's page |
| History row right-click | — | History panel rows |
| Archived Tabs row right-click | — | Archive.swift:288 `Row` |
| Home tile chip right-click | edit/remove | HomeTiles.swift |
| Link right-click | (Open Link…) | Tab.swift context menu → "Add Note to Linked Page…" (later) |

All gated by `prefs.stickyNotes`.

*(Built, step 4, StickyNotesMenus.swift: the Bookmarks menu (Add/Edit Note
and Show Note), `notes.toggle` ⌥⌘K and "note" in the command field, the tab
menu (so the sidebar, the tab bar, pins and split items), the page's
right-click, the address line's right-click (shown and while typing in it),
the Bookmarks popover's foot, bookmark rows in the bar and the panel, Home
tiles, and History and Archived Tabs rows, which had no right-click menu
before. Not yet: Add Note to Linked Page on a link.)*

## 7. Notes in the spread tray and as a page

- `SpreadPlace` (SpacesSpread.swift:33) gains `.notes` **after `.archive`**,
  `least: 460`.
- Tray button after Archive, in both branches (SpacesSpread.swift:670 and
  679): `TrayButton(icon: "note.text", label: "Notes", …)`; only while the
  setting is on.
- Content switch (SpacesSpread.swift:786): `NotesPanel(browser:, notes:)`.
- Its own page too, like History: `InternalPage.Kind` gains a new case.
  **Name clash**: `.notes` already means What's New
  (`case notes = "release-notes"`, InternalPages.swift:20). Use
  `case stickies = "notes"` → `search://notes`, title "Notes", icon
  `note.text`, and leave What's New's case alone.
- Menu bar: **History › Notes** (or Bookmarks › Show All Notes) with a
  shortcut; `takenBySpread(.notes)` like the others.

*(Built, step 5, StickyNotesPage.swift: `SpreadPlace.notes` and the tray's
Notes button after Archive while notes are on, `InternalPage.Kind.stickies`
at search://notes, Bookmarks › Show All Notes… (`notes.show`, no key until
you give one). Not yet: selecting several rows to delete together.)*

### The Notes page (modelled on History)

- Newest to oldest by **last edited**, grouped by day (Today, Yesterday,
  This Week, then months), as History groups visits.
- Search field filtering on note text, title and address.
- Filter: All · Pages · Sites.
- Row: favicon, page title (or site), address in grey, scope badge
  (Page/Site), first two lines of the note, edited time.
- Click opens the page (site notes open the site's root); ⌘-click in a new
  tab; right-click: Open, Open in New Tab, Edit Note…, Copy Note, Copy
  Address, Delete. Multi-select + Delete, with Undo.
- Empty state: what notes are, how to add one, and the warning.

## 8. Sync

### iCloud (Sync with iCloud, ICloudSync.swift)

Per SYNC.md: **one record type, new things get new record names, never new
fields.**

- New record name `notes` (and `notes.2`, `notes.3`… exactly like
  "Big bookmark lists"), holding `[PageNote]` JSON in
  `encryptedValues["data"]`: end-to-end encrypted, same as bookmarks.
- Merge per note by `id`, newest `edited` wins; tombstones carry deletes;
  site notes with the same `key` written on two devices are merged by
  keeping the newer and appending the older's text under a "— from
  <device>" line rather than losing it.
- **Images**: each in its own record, `noteimage.<uuid>`, its bytes in
  `encryptedValues["data"]` (no new fields, no CKAsset), so they stay
  end-to-end encrypted. Being ≤ 1600 px and re-encoded keeps each well under
  CloudKit's 1 MB record limit; one that wouldn't fit is scaled again.
  A note syncs its text even if its images arrive later; the sticky shows
  a grey placeholder until they do.
- Personal profile only, as for everything else.
- Only when Use Sticky Notes **and** Sync notes are on; turning sync off
  leaves the record in place (doesn't delete others' copies).
- **SYNC.md must be updated, and Search for iPhone (`~/Documents/Search-iOS`)
  must learn the record in the same release** — SYNC.md says both apps
  follow it "exactly; change it in both or not at all". The iPhone can
  start by keeping the record as-is (like `pinfolders.*`) if its UI comes
  later.

### Folder sync (Sync Macs through a folder, Sync.swift)

- Add notes to this Mac's `Search Sync/<scope>/<device>.json` payload, merged
  with the same rule. Works through iCloud Drive, Dropbox, a shared disk.
  Images go as files in `Search Sync/<scope>/note-images/<uuid>.jpg`,
  written once and never rewritten, so the folder only moves new pictures.
- Update the comment block at the top of Sync.swift listing what travels.

*(Built, step 6. Folder: one item per note, `note:page:<key>` /
`note:site:<key>` (SyncMerge.swift `SyncedNote`, a whole kind), pictures
copied both ways through `<scope>/note-images/`. iCloud: `notes` and
`notes.N` in flat parts, always merged on arrival and on a conflict, never
latest-wins; `noteimage.<uuid>` holds the picture's bytes, fitted under
900 KB. Both only while Use Sticky Notes is on; there is no separate "Sync
notes" switch, the sync's own switch covers it. SYNC.md updated in both
repos; the iPhone keeps `notes` as-is and stores only a marker for each
picture. Not yet: the "— from <device>" join when two Macs write the same
place at once (the newer simply wins), and removing pictures from iCloud
or the folder once no note uses them.)*

### Export / import

- File › Export Notes… (JSON and Markdown), and include notes in the
  Spaces/profile export if that bundles bookmarks (SpacesExport.swift).

*(Built, step 7, StickyNotesExport.swift: File › Export Notes… and an
Export… pill at the Notes page's foot, both only while notes show. Markdown
by default, JSON when the name ends in .json; pictures copied into
"<name> pictures" beside the file and linked where they stand. One kind per
save, no format menu in the panel. Spaces export has no bookmarks in it, so
no notes either. search-mcp exposes no bookmarks, so no notes tools there;
Bench's `notes` has `export`. What's New: a 1.0.27 switch for Use Sticky
Notes; CHANGELOG: one Added line.)*

*(Added after step 7: Bookmarks › Hide Sticky Notes / Show Sticky Notes,
⇧⌘K (`notes.hideAll`), `notes.hidden` in Preferences. Hides every sticky
and mark in every window, keeps which were open, lasts across a relaunch;
⌥⌘K, Add Note or a row in the Notes list shows them again.)*

## 9. Other touch points

- **WhatsNew.swift**: an entry for the release.
- **ROADMAP.md / `./ideas`**: the idea gets its line the day it starts
  (`./ideas start …`).
- **CHANGELOG.md**.
- **Bench.swift / search-mcp**: `notes` read/write/list for scripted tests
  (as bookmarks have at Bench.swift:2912, 3162), and the MCP tools if the
  MCP exposes bookmarks.
- **Tests/**: key normalisation (www/no-www/subdomain/co.uk), merge and
  tombstones, chunking, the setting gating every menu.
- **Accessibility**: the mark's label "Note on this page" / "Note on
  site.com"; the sticky is fully keyboard reachable (⌘-key to open/close, Tab into and out of it).
- **Address field suggestions** (later, optional): a page with a note shows
  the note mark in its suggestion row, as bookmarks show theirs
  (Omnibox.swift:305).
- **Agent/script tabs**: notes readable by Claude in the browser only if the
  person allows; default no.

## 10. Order of work

1. Model, store, file, setting + warning, Settings index. Tests for keys.
2. `NoteSign` in all four address-field places (split panes included) and
   the sticky over the page: text first, growing height, close/reopen.
3. Dragging and pasting in: text and links, then images (store, scaling,
   tidy).
4. Menu items in every touch point (§6) + shortcut + command.
5. Notes tray button, `search://notes` page, menu item.
6. Folder sync, then iCloud records (notes + note images) + SYNC.md + the
   iPhone app.
7. Export, Bench/MCP, What's New, CHANGELOG.

## Decisions (all questions answered)

1. ~~"Domain" = registrable domain?~~ **Decided (4 Dec 2026): whole
   registrable domain.** Every subdomain shares the site note
   (`mail.google.com`, `docs.google.com`, `google.com`), so the editor's
   site sticky's label names the registrable domain ("This site ·
   google.com").
2. ~~Private windows~~ **Decided (4 Dec 2026): hidden entirely.** No mark,
   no sticky, no Add/Edit Note items, no Notes tray button or page, and
   `search://notes` doesn't open there.
3. ~~Sort~~ **Decided (4 Dec 2026): newest last edited first.** Editing a
   note moves it to the top of the Notes list; visiting its page doesn't.
4. ~~Mark when no note~~ **Decided (4 Dec 2026): always there, faint.**
   The mark shows on every eligible page; faint with no note, full yellow
   with one.
5. ~~Arriving on a page that has a note~~ **Decided (4 Dec 2026): only the
   mark shows.** The sticky never opens by itself; it opens when the mark
   (or an Add/Edit Note item) is clicked, and stays open for that tab until
   closed.
6. ~~Page note and site note both present~~ **Decided (4 Dec 2026): two
   stickies stacked**, the site's above the page's, each with its own
   strip and ×.
