# Sync

How Search on iPhone and Search on the Mac share open tabs, pins, bookmarks
and a few settings. Both apps follow this page exactly; change it in both
or not at all.

On by default on the iPhone and for new Mac installs; existing Mac users
are offered it (the Mac's What's New). Either way it's switched in
Settings ("Sync with iCloud"). A device that has it off simply doesn't
take part.

## Where

- CloudKit container `iCloud.com.officecommun.search`, the **private**
  database: the person's own iCloud. Nothing goes through a server of ours
  and nobody but the person can read it.
- One custom zone: `Search` (owner: current user).
- `CKSyncEngine` on both sides (iOS 17+, macOS 14+).
- CloudKit environment: **Production** on both, debug builds included, so
  every build sees the same data. (The schema is created in Development
  once, then deployed to Production in the CloudKit Console.)
- On the Mac, only the **Personal** profile syncs. Other profiles stay on
  that Mac. A space moved out of Personal leaves `spaces` as a deleted
  one does, and one moved into it arrives as a new one: a moved space is
  given a new id.

## Records

One record type, `Item`. Its record name says what it holds:

| Record name | Holds (JSON) | Written by |
|---|---|---|
| `device.<device-uuid>` | `DeviceTabs`: this device's open tabs | that device only |
| `pins.<space-uuid>` | `[PinDef]`: one space's pins, in order | any device |
| `bookmarks` | `[Bookmark]`: the whole tree, or its first part (see "Big bookmark lists") | any device |
| `bookmarks.2`, `bookmarks.3`… | `[Bookmark]`: the next parts of a tree too big for one record | any device |
| `spaces` | `[Space]`: the Mac's spaces | the Mac |
| `pinfolders.<space-uuid>` | `[{id, name, parent?, feed?, color?}]`: one space's pin folders; `color` is the tab group palette index, omitted for None | the Mac; the iPhone keeps it as-is and doesn't apply it |
| `settings` | `SharedSettings` | any device |

Fields of every `Item`:

- `encryptedValues["data"]`: `Data`, the JSON. End-to-end encrypted.
- `at`: `Date`, when the device that wrote it changed it. Not encrypted;
  it says nothing about the content.

No other fields, ever: a field in production can't be taken back. New
things get new record names, not new fields.

## Shapes

The Mac's own `Codable` types, so its files and the records are the same
JSON. Unknown keys are ignored on read; missing optional keys are nil.

```
PinDef        { id: UUID, letter: String, home: String, title: String, name: String? }
Bookmark      { id: UUID, title: String, url: String?, children: [Bookmark]? }   // url nil = folder
Space         { id: UUID, name: String, colour: Int, icon: String?, ... }        // the Mac's Space
DeviceTabs    { name: String, platform: "ios" | "macos", at: Date, tabs: [{ url: String, title: String, group: UUID? }],
                groups: [{ id: UUID, name: String, colour: Int?, collapsed: Bool? }]? }
SharedSettings{ engine: String?, custom: String?, suggest: String?, look: String? } // Engine / Look raw values
```

- Dates are JSONEncoder's default (seconds since 2001, a number).
- The first space is the first one in the `spaces` record; the iPhone shows
  that space's pins unless another is chosen. It is often
  `00000000-0000-0000-0000-000000000001`, but not always: since 1.0.17 any
  space can be deleted on the Mac, the first included, and Personal's home
  then moves to another space. The Mac writes a `pins.<space>` record for
  every space in `spaces`, whatever its id.
- `DeviceTabs.tabs`: ordinary web pages only, no pinned tabs (pins travel as
  pins), **never private tabs**. The Mac sends every window's tabs of every
  space as one list.
- `DeviceTabs.groups` and `tabs[].group` (optional, from the Mac since
  1.0.20): the tab groups the open tabs are in, by name, colour number and
  folded state; a group's tabs are the pages naming it, in `tabs`' order.
  Both are absent when no tab is in a group, or groups are off there, so
  such a device writes the JSON it always has. A device that doesn't know
  them reads the tabs as before, in one list; only a device's own app ever
  writes its `device.` record, so nothing else can drop them. A `group` the
  list doesn't have means none.
- `DeviceTabs.name`: the device's own name as the person knows it (the Mac's
  computer name). The other side shows it ("On Drice's MacBook Pro"). `at`
  is when the list was written; a device writes again only when `tabs` or
  `name` changed, never for `at` alone.
- **Fields a device doesn't know ride along.** A `PinDef` may carry more
  than the five fields above (the Mac's `listed`, `folder`, …). A device
  that rewrites a pin starts from the last version it read and changes only
  the fields it owns; anything else is kept as it was. A missing field
  means "unchanged", not "cleared".
- `PinDef.pair` (optional, from the Mac): a split view pinned as a split.
  The iPhone keeps it untouched on write-back and opens the pin's `home`,
  the split's first page.
- A pin's `title` is the one it was pinned with; a device doesn't rewrite it
  from the page's current title.
- Engine values: `google duckduckgo bing ecosia startpage kagi brave qwant
  custom`. Look values: `light dark system`. An unknown value is ignored.
- `SharedSettings.suggest`: a custom engine's suggestions address, optional:
  https, with `%s` where the words go. Empty or absent, and a custom engine
  has none, as before. It may be on a different host than `custom`.

## Big bookmark lists

A record can't be over about 1 MB (CloudKit), and a big import (a few
thousand pages from Zen or Arc) is past that: the save fails and nothing
goes up. So a tree whose JSON is over **700,000 bytes** goes up in parts,
additively:

- `bookmarks` is always the first part, in the shape it always had: a list
  of `Bookmark`. The next parts are `bookmarks.2`, `bookmarks.3`…, the same
  shape. A tree that fits is the one `bookmarks` record, exactly as before.
- The tree is cut in reading order (depth first), each part filled up to the
  700,000 bytes (compact JSON, sorted keys, slashes unescaped) before the
  next starts. A folder that continues in the next part is there again, with
  the **same `id` and `title`** and the rest of its children; a reader
  merges folders with the same `id` across parts, in part order.
- A device reads **every** `bookmarks` / `bookmarks.N` record it has as one
  tree (parts in numeric order, same-id folders merged) and applies that.
  A device that only knows `bookmarks` reads the first part: a shorter list,
  nothing broken.
- A device writes by cutting its tree the same way, sends only the parts
  whose JSON differs from the last it wrote or read, and **deletes** the
  parts above the last one when the tree got shorter. It sends nothing when
  the tree it has equals the tree the records it holds say, however they
  were cut (so two devices that cut a little differently never answer each
  other forever).
- The bookmark merge below applies to the combined tree. Unknown fields on a
  bookmark ride along as before, wherever in the parts it sits.

## Bookmark changes (#2755)

Bookmarks still use the same records, fields and JSON. Both apps keep a
local copy of the last bookmark parts fetched or acknowledged by the server.
An edit waiting to upload never advances that copy. Older installations use
their cached parts as the starting point on upgrade.

- **Joining.** Both collections are combined, matching by ID and then by
  address; nothing is deleted. A record that can't be read is left out.
- **A fetch or a save conflict.** Both trees are compared by ID with the
  confirmed copy. Additions from either side stay. Edits to a title, an
  address and a place in a folder are merged separately; if both sides
  changed the same one, the newer record wins. Order follows the side that
  changed it, the other's additions after.
- **Deletions.** A site in the confirmed copy that the incoming tree lacks
  was deleted there and goes here, unless it was edited or moved here since.
- **Except from a list that was wiped.** The incoming tree has nothing at
  all from the confirmed copy (an empty one included) when that held more
  than one thing at its top level, or lacks **at least
  three sites and at least half** of them, counted in sites, so a folder
  counts for all it held. That is taken for a device that lost its list or
  sends an old one: its additions and edits are taken, nothing is deleted,
  and the merged tree goes up stamped after it. So deleting half of one's
  bookmarks or more at once, elsewhere, doesn't carry here; doing it in
  smaller lots, or here, does.
- **At launch**, a device whose own list is wiped, by the same test, next
  to its cached parts puts the missing ones back before it sends anything.
  Anything less was deleted just before quitting, and goes up.
- **Parts.** All the parts of a fetch batch are applied together. A part
  missing between two, or one that can't be read, holds bookmarks (nothing
  applied or sent, and Settings says so) until the next whole fetch is over;
  then what can be read is merged, with nothing deleted for it, and goes up
  if it says more than those records do.
  Parts with a gap between them are cut and written again. A confirmed copy
  kept on the device that can't be read counts as nothing confirmed.
  A device with some parts of its last upload in iCloud and others not yet
  deletes nothing for the next batch that comes: iCloud may hold one device's
  first part beside another's second, and a bookmark each had cut into the
  other part. For the same reason a bookmark in two parts at once is one, and
  isn't by itself something to write.
- **One id, two bookmarks.** The same bookmark twice is one. Two different
  ones (another address, or a folder and a site) under one id on this device
  both stay: the second takes the first 16 bytes of the SHA-256 of
  `<ID> <url> 0` (the id in capitals; `folder` for a folder; then 1, 2… while
  that is taken) as its id, so every device gives it the same one.
- **Stamps.** Bookmarks are written with an `at` later than the `at` of every
  part they were last read from, whatever the device's clock says, so a
  device still on the older rule never takes them for the older list.
- **Never backwards.** A fetched part older than the version this device
  last read or saved, by the server's own modification date, is passed over.
- **Upgrading with an edit still to go up.** The cached parts may hold what
  iCloud never had: nothing is deleted for the first list that comes after.
- **A copy first.** The Mac keeps a copy of its list before sync takes
  bookmarks away: one a day, and one each time three or more go at once, the
  last five. If it can't be written, bookmarks wait. Restore Bookmarks…
  (Settings, beside Sync with iCloud, once there is a copy) adds back what
  is missing and never replaces what is there. Copies never leave the
  device.
- A device that only knows the older rule (latest wins for the whole list)
  still works beside these: the merged tree comes back to it stamped after
  its own.

## Rules

- **Latest wins, per record** (bookmarks merge instead, see above). A
  change sets `at` to now. A record that arrives with an older `at` than
  the local one is ignored and the local one is sent again. A
  `serverRecordChanged` conflict keeps whichever has the newer `at`.
- **Joining merges.** The first time a device turns sync on, it fetches
  everything first, and joins only once that fetch has succeeded: after a
  failed fetch it writes nothing and tries again later. Pins (per space) and bookmarks already on the device
  are added to what's in iCloud (matched by `id`, then by address) and the
  union goes up. Settings: iCloud's win. Nothing is written over before
  that first fetch.
- **An empty list is never written by accident (#1764).** A device writes
  `pins.<space>`, `bookmarks` or `spaces` as `[]` only for a deliberate
  removal of the last ones, never because its own list hasn't loaded, didn't
  read, or a fetch brought nothing new. The Mac doesn't take an empty list
  over a non-empty one of its own (but for an only bookmark deleted, see
  "Bookmark changes"): it keeps its own and writes it again with
  `at` later than the empty one's, so every device gets it back. (So
  removing a list's last items on another device doesn't carry to a Mac
  that still has them; `spaces` is never empty.) The iPhone sends `[]` for
  `pins.<space>` only after the last pin is unpinned by hand there, and
  takes the Mac's list when it comes back; with no pins of its own and
  pins in its iCloud copy, it puts those back instead of sending `[]`. It
  never writes `spaces`.
- **Spaces go one at a time (idea 1458).** A `spaces` list that lacks two or
  more of the spaces a Mac has (the first never counts) is taken for a
  device that hadn't read its own, not for deletions: the Mac keeps its
  list and writes it again, as for an empty one. A device writes `spaces`
  after each deletion, so deleting several, one after another, still
  carries; only a list that drops several at once (a Mac that was away
  while two were deleted) doesn't.
- **Two Macs' spaces lists are merged, not one dropped (Mac only).** A
  `spaces` list written by a Mac that hadn't fetched the other's latest
  (a conflict, or a newer list over one this Mac changed since) is merged
  against the last list this Mac and iCloud agreed on: a space only one
  side has stays if it was added there, and goes if it was agreed (deleted
  on the other side). The merge goes up stamped after both. Records and
  the iPhone are unchanged.
- **Pin folders, the same way (Mac only, idea 1608).** A Mac doesn't take a
  `pinfolders.<space>` list that is empty, or lacks two or more of the
  folders it has there: it keeps its own and writes them again, as for
  `spaces`. One folder deleted elsewhere still carries; the last one
  doesn't. A Mac joining keeps the folder and row of each of its pins whose
  iCloud copy has none. Pins that come as rows switch a Mac's pinned rows
  on, unless they were ever switched there, so the folders are drawn
  (idea 1457). The iPhone is unchanged.
- **No echo.** Each app keeps the last JSON it wrote or read per record, in
  its own canonical encoding (sorted keys), and sends only when the new
  JSON differs.
- **Turning sync off** deletes this device's `device.<uuid>` record, so its
  tabs leave the other devices. Everything else stays.
- **"Delete Search's data from iCloud"** deletes the zone, for every device.
  A device that sees the zone gone **turns its sync off** (and says why);
  it doesn't recreate the zone or put its data back. What's on each device
  stays.
- **Spaces.** A space deleted on the Mac leaves `spaces`, the first one
  included. Its `pins.<space>` record may stay in iCloud; it's ignored.
  An iPhone showing a space that's gone falls back to the first in `spaces`.
  A Mac with spaces off shows only its home, which each Mac keeps on its
  own; one whose home is still the first space, with no pins or pin
  folders there, takes as its home the first space in `spaces`' order that
  has some (and shares the first's sign-ins), passing over spaces with none
  (its own empty first space at the top, when it turned sync on first after
  Search's data was deleted), and its empty first space leaves `spaces`
  (idea 1457). A Mac whose spaces switch was never touched (a new
  install's, off) switches spaces on once it has more than one space,
  after that home is settled, so the other Mac's spaces show there too
  (idea 1457, 2 Dec). Records and the iPhone are unchanged.
- **Mac only, not in this contract:** pins shown in every space (shared
  pins), the folder sync (it may be on beside this one: that Mac then
  carries pins, spaces, bookmarks and settings between the two), a space's
  downloads folder.
- **History, passwords, site data, private tabs: never synced.**

## Where this lives

- iPhone: `Sources/Sync.swift` (engine, shapes, bookmarks, the two lists).
- Mac: `Sources/Search/ICloudSync.swift` (engine, shapes, merge), and
  `Sources/Search/SyncDefault.swift` (on for a new install once its welcome
  is left, with the switch in sight on the welcome's first page; an install
  from before keeps what it had and is offered it first on the What's New
  card). The same page lives in both repositories.

## Examples

`device.6F1C…` (an iPhone):

```json
{"at":785164000,"name":"iPhone","platform":"ios","tabs":[{"title":"Example Domain","url":"https://example.com/"}]}
```

`pins.00000000-0000-0000-0000-000000000001`:

```json
[{"home":"https://mail.google.com/","id":"0E4B…","letter":"M","title":"Inbox"},
 {"folder":"…","home":"https://github.com/","id":"7A2D…","letter":"G","listed":true,"title":"GitHub"}]
```

(The second pin carries Mac-only fields; the iPhone keeps them as they are.)

`bookmarks`:

```json
[{"id":"…","title":"Reading","children":[{"id":"…","title":"Example","url":"https://example.com/"}]},
 {"id":"…","title":"Office Commun","url":"https://officecommun.com/"}]
```

`spaces`:

```json
[{"id":"00000000-0000-0000-0000-000000000001","name":"Personal","colour":0,"icon":"house"},
 {"id":"…","name":"Work","colour":3,"icon":"briefcase"}]
```

`settings`:

```json
{"custom":"","engine":"duckduckgo","look":"system","suggest":""}
```
