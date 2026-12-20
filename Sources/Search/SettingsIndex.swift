import SwiftUI

// Every line of Settings, written down once.
//
// Settings › each section draws its groups from this list, and the ⌘F
// "Find a setting" field filters the same list, so a setting can't be on a
// page and missing from the search, or the other way round. Each line says
// which keys it reads and writes (the bench's `settings` verb answers with
// them, see Tests/settings_layout.py). The controls themselves are drawn in
// Settings.swift; what a merged control does to the old keys is here, on
// Preferences, so the switch and the bench write the same thing.

/// A titled group inside a section: a small heading with its icon, then
/// its rows in one card.
struct SettingsGroup: Identifiable {
    let id: String
    let page: SettingsPanel.Page
    let title: String
    let icon: String
}

/// One row of Settings.
struct SettingsItem: Identifiable {
    enum Kind {
        /// A control on the right of the row.
        case control
        /// A button such as New Profile has no preference key of its own.
        case action
        /// A control wide enough to go under the words (pictures, long
        /// segmented choices).
        case wide
        /// No control: a feature that is always there, said so plainly.
        /// Only shown by the find field.
        case note
    }

    let id: String
    let group: String
    let icon: String
    let title: String
    /// One short line, under ~90 characters.
    let detail: String
    /// The rest of the story, behind the (i).
    var more: String? = nil
    /// The defaults keys the row reads and writes.
    var keys: [String] = []
    /// Other words someone might type for it.
    var words: [String] = []
    var kind: Kind = .control
    /// The row that makes this one count. It stands at the same level as
    /// every other row, and is only there while that one makes it count
    /// (see SettingsIndex.applies).
    var parent: String? = nil
    /// Only the find field shows it (moved to a menu, or always on).
    var findOnly = false
    /// Under its page's Advanced, folded away until opened (idea 1259):
    /// a rare power-user switch, kept but out of the way.
    var advanced = false
    /// One of the lines of a row that holds several (Settings draws it
    /// there, with its own control, not as a row of its own). The find
    /// field still shows it alone.
    var within: String? = nil

    /// A row with a button or a preference draws its lines below its control.
    var hasOwnControl: Bool {
        kind == .action || !keys.isEmpty
    }

    var page: SettingsPanel.Page {
        SettingsIndex.group(group)?.page ?? .general
    }
}

enum SettingsIndex {
    // MARK: - groups

    static let groups: [SettingsGroup] = [
        .init(id: "browser", page: .general, title: "Your browser", icon: "globe.desk"),
        .init(id: "devices", page: .general, title: "Sync and other devices", icon: "icloud"),
        .init(id: "downloads", page: .general, title: "Downloads", icon: "arrow.down.circle"),

        .init(id: "theme", page: .appearance, title: "Light and dark", icon: "circle.lefthalf.filled"),
        .init(id: "window", page: .appearance, title: "Window", icon: "macwindow"),
        .init(id: "tablook", page: .appearance, title: "Tabs", icon: "textformat.size"),
        .init(id: "motion", page: .appearance, title: "Motion", icon: "wind"),

        .init(id: "themes", page: .themes, title: "Home background", icon: "photo.artframe"),

        .init(id: "newtabs", page: .tabs, title: "New tabs", icon: "plus.square"),
        .init(id: "closing", page: .tabs, title: "Closing and switching", icon: "xmark.square"),
        .init(id: "memory", page: .tabs, title: "Memory", icon: "moon.zzz"),
        .init(id: "tabbar", page: .tabs, title: "In the tab bar", icon: "number"),
        .init(id: "tabwindows", page: .tabs, title: "Windows", icon: "macwindow.on.rectangle"),

        .init(id: "search", page: .browsing, title: "Searching", icon: "magnifyingglass"),
        .init(id: "links", page: .browsing, title: "Links", icon: "link"),
        .init(id: "reading", page: .browsing, title: "Reading mode", icon: "doc.plaintext"),
        .init(id: "video", page: .browsing, title: "Video", icon: "play.rectangle"),
        .init(id: "pages", page: .browsing, title: "Pages", icon: "doc.richtext"),

        .init(id: "arc", page: .spaces, title: "Coming from Arc?", icon: "arrow.down.forward.square"),
        .init(id: "spaces", page: .spaces, title: "Spaces and profiles", icon: "rectangle.3.group"),
        .init(id: "pins", page: .spaces, title: "Pins", icon: "pin"),
        .init(id: "opening", page: .spaces, title: "Opening and starting", icon: "command"),

        .init(id: "passwords", page: .passwords, title: "Your passwords", icon: "key"),
        .init(id: "apple", page: .passwords, title: "Apple Passwords", icon: "lock.rectangle.stack"),
        .init(id: "forms", page: .passwords, title: "Filling in forms", icon: "character.cursor.ibeam"),

        .init(id: "blocking", page: .privacy, title: "Blocking", icon: "shield"),
        .init(id: "permissions", page: .privacy, title: "Site permissions", icon: "checkmark.shield"),
        .init(id: "clear", page: .privacy, title: "Clear", icon: "trash"),

        .init(id: "shortcuts", page: .keyboard, title: "Shortcuts", icon: "command"),
        .init(id: "mouse", page: .keyboard, title: "Mouse and trackpad", icon: "computermouse"),
        .init(id: "anywhere", page: .keyboard, title: "From any app", icon: "macwindow.on.rectangle"),

        .init(id: "updates", page: .about, title: "Updates", icon: "arrow.triangle.2.circlepath"),
        .init(id: "news", page: .about, title: "News by email", icon: "envelope.open"),
        .init(id: "developer", page: .about, title: "Developer", icon: "hammer"),

        // Drawn by ExtensionsPage itself; here so the find field reaches it.
        .init(id: "extensions", page: .extensions, title: "Installed", icon: "puzzlepiece.extension"),
    ]

    static func group(_ id: String) -> SettingsGroup? {
        groups.first { $0.id == id }
    }
    static func groups(of page: SettingsPanel.Page) -> [SettingsGroup] {
        groups.filter { $0.page == page }
    }
    static func items(in group: String) -> [SettingsItem] {
        items.filter { $0.group == group && !$0.findOnly && !$0.advanced && $0.within == nil }
    }
    /// The rows under a page's Advanced, in the order of its groups.
    static func advanced(of page: SettingsPanel.Page) -> [SettingsItem] {
        groups(of: page).flatMap { group in
            items.filter { $0.group == group.id && $0.advanced && !$0.findOnly && $0.within == nil }
        }
    }
    /// The lines of a row that holds several.
    static func lines(of row: String) -> [SettingsItem] {
        items.filter { $0.within == row }
    }
    /// The find field's results with no line drawn twice. A line whose row
    /// was found too is left out, since the row shows it underneath. The
    /// exception is a line that doesn't apply right now: its row hides it,
    /// so it stays in the results on its own, dimmed.
    @MainActor static func drawnOnce(_ found: [SettingsItem], _ prefs: Preferences) -> [SettingsItem] {
        let ids = Set(found.map(\.id))
        return found.filter { line in
            guard let row = line.within, ids.contains(row) else {
                return true
            }
            return !applies(line, prefs)
        }
    }
    /// Every row a page draws, Advanced included: what the cut in half
    /// of 27 Nov 2026 counted.
    static var drawn: [SettingsItem] {
        items.filter { !$0.findOnly && $0.within == nil }
    }

    // MARK: - rows

    static let items: [SettingsItem] = ([
        // General
        .init(
            id: "general.default",
            group: "browser",
            icon: "link.badge.plus",
            title: "Open links from other apps",
            detail: "Make Search the browser Mail, Slack and the rest send links to",
            words: ["default browser"]
        ),
        .init(
            id: "mail.webmail",
            group: "browser",
            icon: "envelope",
            title: "Email links open in",
            detail: "Write in Gmail or another webmail, in a tab, instead of your mail app",
            more: "Email (mailto:) links clicked in a page open the webmail's new message in a tab beside it, with the address, subject and text filled in. From a private tab too, in an ordinary tab, where you're signed in. Links from other apps, and Send Feedback, go there once Search opens email links.",
            keys: ["mail.webmail"],
            words: [
                "email",
                "mailto",
                "gmail",
                "mail",
                "outlook",
                "fastmail",
                "proton",
                "webmail",
                "compose",
            ]
        ),
        .init(
            id: "mail.default",
            group: "browser",
            icon: "envelope.badge",
            title: "Make Search open email links",
            detail: "So links from other apps open your webmail too",
            more: "macOS asks you to confirm. Pick another app in Mail › Settings › General › Default email reader to undo it.",
            words: ["email", "mailto", "gmail", "mail", "default email", "handler"],
            parent: "mail.webmail"
        ),
        .init(
            id: "general.import",
            group: "browser",
            icon: "square.and.arrow.down.on.square",
            title: "Bring things over",
            detail: "Bookmarks, history, passwords and extensions from another browser",
            more: "From another browser on this Mac, or from a file it exported. You can also export Search settings and bring them in with File… on another Mac.",
            words: ["import", "export settings", "backup", "chrome", "safari", "arc", "migrate"]
        ),
        .init(
            id: "general.exportSpaces",
            group: "browser",
            icon: "square.and.arrow.up.on.square",
            title: "Export spaces",
            detail: "Every space, its pins, folders and open tabs, to a file",
            more: "A bookmarks file any browser imports, a folder per space with its pins and folders and its open tabs in a folder of their own; or Search's own spaces file, which keeps colours and icons and comes back in through Bring Things Over › File…. Also in File › Export Spaces….",
            words: ["export", "backup", "spaces", "pins", "bookmarks", "html", "save", "leave", "moving"],
            findOnly: true
        ),
        .init(
            id: "general.exportBookmarks",
            group: "browser",
            icon: "square.and.arrow.up",
            title: "Export bookmarks",
            detail: "A profile's bookmarks, to a file any browser imports",
            more: "The bookmarks file (.html) every browser brings in, of the window's profile, one profile to a file. Tidied with another tool, it comes back through Bring Things Over › File… with Replace Bookmarks… beside File…, in place of the ones it came from. Also in File › Export Bookmarks….",
            words: ["export", "backup", "bookmarks", "html", "netscape", "save", "leave", "moving"],
            findOnly: true
        ),
        .init(
            id: "icloud",
            group: "devices",
            icon: "icloud",
            title: "Sync with iCloud",
            detail: "Keeps tabs, pins, spaces and bookmarks the same on your iPhone and other Macs",
            more: "Through your own iCloud, end to end encrypted: Search on your iPhone and your other Macs see this Mac's open tabs (under History and in the address field, as Tabs on Your Other Devices) and share its pins, spaces, bookmarks, search engine and look. Private tabs never go, nor your history, passwords, cookies or sign-ins. On for a new Search once you leave the welcome, where its switch is, so it can be turned off first; off for a Search you had before until you turn it on. Nothing leaves this Mac while it's off. The way to sync with your iPhone. With Sync Macs through a folder on as well, this Mac passes pins, spaces, bookmarks and settings between the two: your iPhone and a Mac on another iCloud account can share them through it.",
            keys: ["icloud.sync"],
            words: [
                "sync",
                "icloud",
                "iphone",
                "ios",
                "cloudkit",
                "other devices",
                "devices",
                "icloud tabs",
                "tabs on other devices",
                "handoff",
                "cloudkit sync",
                "iphone sync",
            ]
        ),
        .init(
            id: "icloud.erase",
            group: "devices",
            icon: "trash",
            title: "Delete Search's data from iCloud",
            detail: "For every device. What is on each one stays, and sync turns off here",
            words: ["icloud", "delete", "erase", "remove", "sync"],
            parent: "icloud"
        ),
        .init(
            id: "handoff",
            group: "devices",
            icon: "iphone.and.arrow.forward",
            title: "Handoff to your iPhone and iPad",
            detail: "The page in front comes up in their app switcher, as Safari's does",
            more: "And at the end of the Dock on your other Macs. macOS carries the address to devices signed in to your Apple Account with Handoff on, in System Settings › General › AirDrop & Handoff on a Mac. Never a private tab or a space signed out of the others. Pages handed off from your iPhone open here when Search is your default browser.",
            keys: ["handoff"],
            words: [
                "handoff",
                "continuity",
                "iphone",
                "ipad",
                "devices",
                "app switcher",
                "multitasking",
            ]
        ),
        .init(
            id: "sync",
            group: "devices",
            icon: "folder.badge.gearshape",
            title: "Sync Macs through a folder",
            detail: "Keeps other Macs the same through a folder you choose. Macs only",
            more: "The older way, from before Sync with iCloud: no iPhone and no open tabs, but no iCloud needed either, and every profile, not only Personal. Choose a folder your Macs share, in Dropbox or iCloud Drive for example, and turn this on with the same folder in Search on each Mac. Never your history, passwords, cookies, sign-ins or open tabs. No account and no server: only small files in that folder. With Sync with iCloud on as well, this Mac passes pins, spaces, bookmarks and settings between the two, so a Mac on another iCloud account reaches your iPhone through it (open tabs stay with iCloud).",
            keys: ["sync.folder"],
            words: [
                "sync",
                "folder",
                "dropbox",
                "icloud drive",
                "other mac",
                "devices",
                "mac",
                "profiles",
                "legacy",
                "older",
            ],
            advanced: true
        ),
        .init(
            id: "quit.confirm",
            group: "browser",
            icon: "power",
            title: "Confirm before quitting",
            detail: "Ask before ⌘Q or Quit Search closes the browser",
            keys: ["quit.confirm"],
            words: ["quit", "cmd q"],
            advanced: true
        ),
        .init(
            id: "downloads.folder",
            group: "downloads",
            icon: "folder",
            title: "Save to",
            detail: "",
            keys: ["downloads"],
            words: ["download folder", "profile"]
        ),
        .init(
            id: "downloads.ask",
            group: "downloads",
            icon: "questionmark.folder",
            title: "Ask where to save each file",
            detail: "A save sheet for every download",
            keys: ["downloads.ask"],
            within: "downloads.folder"
        ),
        .init(
            id: "downloads.rememberFolder",
            group: "downloads",
            icon: "folder",
            title: "Remember the last download folder",
            detail: "Start each save sheet in the folder you last chose in this space",
            more: "Search forgets the folder when it quits. Private downloads always start in the configured folder.",
            keys: ["downloads.rememberFolder"],
            words: ["save", "location", "directory"],
            within: "downloads.folder"
        ),
        .init(
            id: "downloads.extras",
            group: "downloads",
            icon: "arrow.down.to.line",
            title: "Downloads and local files",
            detail: "Downloads button, screenshots and Markdown previews",
            kind: .wide,
            advanced: true
        ),
        .init(
            id: "markdown.local",
            group: "downloads",
            icon: "doc.plaintext",
            title: "Preview Markdown files",
            detail: "Read Markdown links and edit local .md and .markdown files",
            more: "Web previews are read-only. Local edits stay in the tab until you save. Changes to this setting apply when you open or reload a file.",
            keys: ["markdown.local"],
            words: ["markdown", "editor", "local files", "preview"],
            advanced: true,
            within: "downloads.extras"
        ),
        .init(
            id: "downloads.button",
            group: "downloads",
            icon: "arrow.down.to.line",
            title: "Always show the downloads button",
            detail: "Off, it shows only while a file comes in",
            keys: ["downloads.button"],
            advanced: true,
            within: "downloads.extras"
        ),
        .init(
            id: "downloads.screenshots",
            group: "downloads",
            icon: "camera.viewfinder",
            title: "Show screenshots in Downloads",
            detail: "Screenshots you take with ⇧⌘3, ⇧⌘4 or ⇧⌘5 appear in the list, ready to drag onto a page",
            more: "Search watches the folder your Mac saves screenshots to (the Desktop, unless you chose another in ⇧⌘5 › Options) and lists each new one as it lands. Nothing already there is listed, the files stay where they are, and nothing leaves your Mac. macOS may ask once whether Search can see that folder.",
            keys: [Screenshots.key],
            words: ["screenshot", "screen shot", "capture", "library", "arc", "desktop", "drag", "upload", "image"],
            advanced: true,
            within: "downloads.extras"
        ),
        .init(
            id: "downloads.icons",
            group: "downloads",
            icon: "folder",
            title: "Icons for a download's buttons",
            detail: "Show in Finder, Resume and Remove as a folder, ▶ and a red ✕",
            keys: ["downloads.icons"],
            words: [
                "show in finder",
                "resume",
                "play",
                "remove",
                "icon",
                "icons",
                "x",
                "cross",
                "delete",
                "buttons",
                "symbols",
            ],
            advanced: true,
            within: "downloads.extras"
        ),
        .init(
            id: "downloads.speed",
            group: "downloads",
            icon: "speedometer",
            title: "Show download speed",
            detail: "Show KB/s or MB/s beside each download's progress",
            keys: ["downloads.speed"],
            words: ["transfer rate", "bandwidth"],
            advanced: true,
            within: "downloads.extras"
        ),
        .init(
            id: "downloads.twice",
            group: "downloads",
            icon: "doc.on.doc",
            title: "Warn before downloading a file again",
            detail: "Ask first when a file is already in Downloads",
            more: "A file still downloading is shown in Downloads instead of starting again. Not with Ask where to save on, whose sheet already asks, nor in private windows.",
            keys: ["downloads.twice"],
            words: ["duplicate", "twice", "again", "already downloaded", "copy"],
            advanced: true,
            within: "downloads.extras"
        ),
        .init(
            id: "downloads.open",
            group: "downloads",
            icon: "tray.and.arrow.down",
            title: "Open Downloads",
            detail: "From its button, ⇧⌘J and History › Downloads",
            more: "In a tab, as the side panel's card floating by the downloads button, or in the side panel beside the page.",
            keys: ["downloads.open"],
            words: ["downloads window", "popover", "side panel"],
            advanced: true
        ),

        // Themes
        .init(
            id: "home.theme",
            group: "themes",
            icon: "photo.artframe",
            title: "Home background",
            detail: "Paint the blank tab: a colour, a gradient or your own picture",
            more: "Off by default. Drawn once and kept, so it costs nothing while you browse, and only the blank tab shows it. A picture you choose is copied inside Search; nothing leaves your Mac.",
            keys: ["home.theme", "home.theme.image", "home.tuning", "home.theme.behindSidebar"],
            words: [
                "themes",
                "wallpaper",
                "background",
                "gradient",
                "colour",
                "color",
                "solid",
                "new tab",
                "image",
                "picture",
                "photo",
                "sidebar",
                "behind",
                "tab bar",
                "translucent",
                "field",
                "upper",
                "transparency",
                "see-through",
            ],
            kind: .wide
        ),

        // Appearance
        .init(
            id: "look",
            group: "theme",
            icon: "circle.lefthalf.filled",
            title: "Appearance",
            detail: "Light, dark, or whatever the Mac is doing. Pages follow it too",
            keys: ["look"],
            words: ["dark mode", "light mode", "theme", "system"],
            kind: .wide
        ),
        .init(
            id: "pages.dusk",
            group: "theme",
            icon: "moon",
            title: "Darken pages that stay light",
            detail: "Pages with no dark look of their own are darkened too",
            more: "Sites with a dark look of their own already follow it. ⇧⌘D for the site you're on, ⌥⇧⌘D to pause everywhere.",
            keys: ["pages.dusk"],
            words: ["dark", "dusk", "night"],
            parent: "look"
        ),
        .init(
            id: "inspector.colors",
            group: "theme",
            icon: "hammer",
            title: "Web Inspector",
            detail: "Colours like Chrome's, and dark even when Search is light",
            kind: .wide,
            advanced: true
        ),
        .init(
            id: "inspector.chrome",
            group: "theme",
            icon: "paintpalette",
            title: "Chrome's colors in the Web Inspector",
            detail: "A flat tab strip, and DevTools' colors for the row and the code",
            more: "Off, the inspector is left as it comes. The panels and the tools stay Web Inspector's.",
            keys: ["inspector.chrome"],
            words: ["devtools", "inspect", "console", "chrome"],
            advanced: true,
            within: "inspector.colors"
        ),
        .init(
            id: "inspector.dark",
            group: "theme",
            icon: "moon.stars",
            title: "Keep the Web Inspector dark",
            detail: "The tools stay dark while Search is light",
            more: "Off, it follows Appearance. Chrome's colors, when they're on, follow this too.",
            keys: ["inspector.dark"],
            words: ["devtools", "inspect", "console", "dark"],
            advanced: true,
            within: "inspector.colors"
        ),
        .init(
            id: "tabs.layout",
            group: "window",
            icon: "sidebar.left",
            title: "Tabs",
            detail: "Across the top of the window, down a side as a column, or as icons only",
            more: "Icons only is a narrow column of each tab's icon, the title in a tooltip. Nothing grows under the pointer.",
            keys: ["sidebar", "sidebar.position", "sidebar.icons"],
            words: [
                "sidebar",
                "vertical tabs",
                "column",
                "left",
                "right",
                "top",
                "tab bar",
                "position",
                "icons only",
                "compact",
                "collapsed",
                "narrow",
                "favicons",
            ],
            kind: .wide
        ),
        .init(
            id: "sidebar.icons.crossMiddle",
            group: "window",
            icon: "xmark.circle",
            title: "Close button in the middle of the icon",
            detail: "Icons only: the tab you're on shows a big × as soon as the pointer is over it",
            more: "A click on it closes the tab, an easier target than the small × in the corner. Off, the × waits a moment in the tile's corner, and a click in the middle opens the address.",
            keys: ["sidebar.icons.crossMiddle"],
            words: [
                "close button",
                "close tab",
                "x",
                "cross",
                "centre",
                "center",
                "middle",
                "icons only",
                "accessibility",
                "bigger",
                "hover",
            ],
            within: "tabs.layout"
        ),
        .init(
            id: "sidebar.hides",
            group: "window",
            icon: "sidebar.squares.left",
            title: "Hide the column until the pointer reaches the edge",
            detail: "The page takes the whole window; ⌘S keeps the tabs out",
            keys: ["sidebar.hides"],
            words: ["auto hide", "sidebar"],
            parent: "tabs.layout"
        ),
        .init(
            id: "window.column",
            group: "window",
            icon: "sidebar.left",
            title: "The column",
            detail: "How it folds and slides, its buttons, and the card in full screen",
            kind: .wide,
            advanced: true
        ),
        .init(
            id: "sidebar.slides",
            group: "window",
            icon: "rectangle.lefthalf.inset.filled.arrow.left",
            title: "Slide the column in and out",
            detail: "A gentler slide when ⌘S or the window's edge brings the column out or puts it away",
            more: "With Reduce Motion on in System Settings › Accessibility › Display, the column fades in and out instead. With Reduce animations on, it comes and goes at once.",
            keys: [Motion.slidesKey],
            words: ["animation", "animate", "smooth", "slide", "sidebar", "arc"],
            advanced: true,
            within: "window.column"
        ),
        .init(
            id: "sidebar.foldIcons",
            group: "window",
            icon: "arrow.down.right.and.arrow.up.left",
            title: "⌘S makes the column icons only",
            detail: "The tabs stay in sight as a narrow column of icons; ⌘S again brings the titles back",
            more: "Off, ⌘S hides the column and the page takes the whole window. On, the pointer pushed against the window's edge opens the icons with their titles over the page, unless Only ⌘S brings the folded column back is on.",
            keys: ["sidebar.foldIcons"],
            words: [
                "collapse",
                "collapsed",
                "compact",
                "narrow",
                "hide sidebar",
                "icons only",
                "favicons",
            ],
            advanced: true,
            within: "window.column"
        ),
        .init(
            id: "sidebar.icons.pills",
            group: "window",
            icon: "capsule",
            title: "Opened icons as one pill per tab",
            detail: "Tile and title together as one pill, with the tab's close and speaker at its end",
            more: "Off, the title sits beside the tile as it did, and the tile keeps its own corner cross and speaker.",
            keys: ["sidebar.icons.pills"],
            words: [
                "pill",
                "opened",
                "icons only",
                "hover",
                "titles",
                "close button",
                "speaker",
            ],
            advanced: true,
            within: "window.column"
        ),
        .init(
            id: "sidebar.foldStays",
            group: "window",
            icon: "hand.raised",
            title: "Only ⌘S brings the folded column back",
            detail: "The pointer at the window's edge leaves a column folded with ⌘S folded",
            more: "Off, the pointer pushed against the window's edge, or flung past it, brings the folded column out over the page, as in Arc. A column hidden until the pointer reaches the edge still comes from the edge.",
            keys: ["sidebar.foldStays"],
            words: [
                "hover",
                "edge",
                "peek",
                "hide sidebar",
                "auto show",
                "sidebar",
                "arc",
                "shortcut",
            ],
            advanced: true,
            within: "window.column"
        ),
        .init(
            id: "fold.saysOpenedBehind",
            group: "window",
            icon: "text.bubble",
            title: "Say when a link opens behind the folded column",
            detail: "\u{201C}Opened in a new tab\u{201D} at the window's foot; click it to go to the tab",
            keys: ["fold.saysOpenedBehind"],
            words: [
                "opened in a new tab",
                "notice",
                "toast",
                "background tab",
                "cmd click",
                "folded",
                "hidden sidebar",
                "arc",
            ],
            advanced: true,
            within: "window.column"
        ),
        .init(
            id: "fold.loadingLine",
            group: "window",
            icon: "slider.horizontal.below.rectangle",
            title: "Loading line along the page's top",
            detail: "A thin line shows how far a page has loaded",
            more: "With the tabs down the side, across the top or folded away, a line along the page's top runs as far as the page has come and goes once it is there. Off, only the ring on the tab says a page is loading.",
            keys: ["fold.loadingLine"],
            words: [
                "loading",
                "progress",
                "line",
                "bar",
                "spinner",
                "indicator",
                "load",
                "hidden sidebar",
                "folded",
                "arc",
            ]
        ),
        .init(
            id: "layout.cards",
            group: "window",
            icon: "rectangle.inset.filled",
            title: "The page as a card",
            detail: "A little room around the page, with rounded corners",
            more: "Off, the page reaches the window's edges and the column is white with its hairline.",
            keys: ["layout.cards"],
            words: ["edge to edge", "rounded", "margin"],
            kind: .wide,
            parent: "tabs.layout"
        ),
        .init(
            id: "layout.cardsFullScreen",
            group: "window",
            icon: "arrow.up.left.and.arrow.down.right",
            title: "Keep the card in full screen",
            detail: "Off, the page goes edge to edge when the window fills the screen",
            keys: ["layout.cardsFullScreen"],
            words: [
                "full screen",
                "fullscreen",
                "card",
                "margin",
                "rounded",
                "zen",
                "arc",
            ],
            advanced: true,
            within: "window.column"
        ),
        .init(
            id: "sidebar.floating",
            group: "window",
            icon: "sidebar.left",
            title: "Float the hidden column as a card",
            detail: "Rounded floating sidebar when folded or hidden in edge to edge mode",
            keys: ["sidebar.floating"],
            words: [
                "floating",
                "island",
                "card",
                "edge to edge",
                "rounded",
                "sidebar",
                "folded",
                "hidden",
            ],
            advanced: true,
            within: "window.column"
        ),
        .init(
            id: "window.squareFolded",
            group: "window",
            icon: "square",
            title: "Square window corners with the column folded away",
            detail: "⌘S takes the window's rounded corners with the column, and gives them back with it",
            keys: ["window.squareFolded"],
            words: [
                "corners",
                "corner radius",
                "rounded",
                "square",
                "edge to edge",
                "edgeless",
                "hide sidebar",
                "fold",
            ],
            advanced: true,
            within: "window.column"
        ),
        .init(
            id: "window.lightsFullScreen",
            group: "window",
            icon: "circle.grid.3x3.circle",
            title: "Window buttons beside the tabs in full screen",
            detail: "Close and leave full screen without the pointer going to the top",
            more: "When the window fills the screen, its three buttons stay where they are in a window, in the column's corner or before the tabs across the top. The menu bar still comes down at the top of the screen.",
            keys: ["window.lightsFullScreen"],
            words: [
                "traffic lights",
                "window buttons",
                "close",
                "full screen",
                "fullscreen",
                "exit full screen",
                "red yellow green",
            ],
            advanced: true,
            within: "window.column"
        ),
        .init(
            id: "window.menuBarOver",
            group: "window",
            icon: "menubar.rectangle",
            title: "Menu bar over the page in full screen",
            detail: "The page stays still as the menu bar comes down, rather than moving down with it",
            more: "Off, the tabs, the bars and the page move down by what the menu bar brings down at the top of the screen, as in Safari and Chrome. On, it lies over them, as before 1.0.17.",
            keys: ["window.menuBarOver"],
            words: [
                "menu bar",
                "full screen",
                "fullscreen",
                "overlay",
                "over",
                "shift",
                "move",
                "push",
                "jump",
                "top bar",
                "hover",
                "reveal",
            ],
            advanced: true,
            within: "window.column"
        ),
        .init(
            id: "window.top",
            group: "window",
            icon: "rectangle.topthird.inset.filled",
            title: "Tabs across the top",
            detail: "Back, forward and reload on the left, and a shorter tab bar",
            kind: .wide,
            advanced: true
        ),
        .init(
            id: "toolbar.left",
            group: "window",
            icon: "arrow.left.arrow.right",
            title: "Back, forward and reload on the left",
            detail: "Beside the window's buttons, before the tabs",
            keys: ["toolbar.left"],
            words: ["toolbar", "buttons", "navigation"],
            advanced: true,
            within: "window.top"
        ),
        .init(
            id: "tabs.compact",
            group: "window",
            icon: "rectangle.compress.vertical",
            title: "Shorter tab bar",
            detail: "Only a few points above and below the tabs, for more of the page",
            keys: ["tabs.compact"],
            words: ["compact", "slim", "thin", "height", "padding", "tab bar", "toolbar"],
            advanced: true,
            within: "window.top"
        ),
        .init(
            id: "address.shown",
            group: "window",
            icon: "link",
            title: "Always show the address bar",
            detail: "The page's full URL, always in sight to type in",
            keys: ["address.shown"],
            words: [
                "address bar",
                "url",
                "location",
                "url bar",
                "omnibox",
                "full address",
                "full url",
                "https",
                "protocol",
                "url field",
                "address field",
                "sidebar",
            ]
        ),
        .init(
            id: "address.floatingOnCommand",
            group: "window",
            icon: "macwindow",
            title: "⌘L opens the floating address field",
            detail: "Click the address bar to type in it",
            keys: ["address.floatingOnCommand"],
            words: [
                "command l",
                "address bar",
                "floating address",
                "center",
                "centre",
                "address field",
            ],
            parent: "address.shown",
            within: "address.shown"
        ),
        .init(
            id: "address.floatingOnClick",
            group: "window",
            icon: "macwindow",
            title: "A click on the address bar opens the floating field",
            detail: "The whole address over the page to type in, as Arc's",
            keys: ["address.floatingOnClick"],
            words: [
                "click",
                "address bar",
                "floating address",
                "center",
                "centre",
                "address field",
                "arc",
                "command bar",
            ],
            parent: "address.shown",
            within: "address.shown"
        ),
        .init(
            id: "address.siteOnly",
            group: "window",
            icon: "link",
            title: "Show only the site in the address bar",
            detail: "searchbrowser.app, with a link before it that copies the whole address",
            more: "As Arc does with Show Full URLs off. A click on the address bar still gives you the whole address to type in.",
            keys: ["address.siteOnly"],
            words: [
                "address bar",
                "url",
                "domain",
                "host",
                "site",
                "full url",
                "short",
                "minimal",
                "copy link",
                "arc",
            ],
            parent: "address.shown",
            within: "address.shown"
        ),
        .init(
            id: "address.paneToolbars",
            group: "window",
            icon: "rectangle.split.2x1",
            title: "A toolbar on each page in Split View",
            detail: "With the address bar above the page: back, forward, reload and the address over each page",
            more: "As in Arc: each page of a split has its own row, its own address and a button to close it, rather than one row for the page you clicked last.",
            keys: ["address.paneToolbars"],
            words: [
                "split",
                "split view",
                "toolbar",
                "address bar",
                "pane",
                "arc",
                "each page",
            ],
            parent: "address.shown",
            within: "address.shown"
        ),
        .init(
            id: "address.panelBeside",
            group: "window",
            icon: "sidebar.right",
            title: "A toolbar for the page beside the Side Panel",
            detail: "With the address bar above the page: the Side Panel reaches the window's top",
            more: "As with a toolbar on each page in Split View: the row above the page is the page's alone, rather than running on over the Side Panel too.",
            keys: ["address.panelBeside"],
            words: [
                "side panel",
                "panel",
                "toolbar",
                "address bar",
                "beside",
                "split",
                "arc",
                "own toolbar",
            ],
            parent: "address.shown",
            within: "address.shown"
        ),
        .init(
            id: "address.panelToolbar",
            group: "window",
            icon: "sidebar.right",
            title: "Show Side Panel's toolbar",
            detail: "Back, forward, reload and the address over the Side Panel's own page",
            more: "At the same height as the page's toolbar beside it. Only for a website or an extension's page in the panel: Downloads keeps its own heading.",
            keys: ["address.panelToolbar"],
            words: [
                "side panel",
                "panel",
                "toolbar",
                "address bar",
                "back",
                "forward",
                "reload",
                "own toolbar",
            ],
            parent: "address.shown",
            within: "address.shown"
        ),
        .init(
            id: "address.width",
            group: "window",
            icon: "arrow.left.and.right",
            title: "Address width",
            detail: "Before the tabs across the top",
            keys: ["address.width"],
            words: ["address bar", "url", "width", "wide"],
            parent: "address.shown",
            advanced: true
        ),
        .init(
            id: "address.place",
            group: "window",
            icon: "rectangle.topthird.inset.filled",
            title: "Address bar position",
            detail: "With the tabs down a side",
            more: "Above the page, the address has a row of its own across the top of the page, as in Chrome: back, forward and reload before it, and the extensions after it. The sidebar gives those up while the row has them.",
            keys: ["address.place"],
            words: [
                "address bar",
                "url",
                "toolbar",
                "top",
                "above",
                "chrome",
                "position",
                "extensions",
                "back",
                "reload",
            ],
            parent: "address.shown",
            advanced: true
        ),
        .init(
            id: "scrollbars.fade",
            group: "window",
            icon: "scroll",
            title: "Fade scroll bars when scrolling stops",
            detail: "Thin bars over the page that come up only as it scrolls, even with a mouse",
            more: "As macOS draws them with a trackpad, whatever System Settings › Appearance › Show scroll bars says. Off, Search follows that setting.",
            keys: ["scrollbars.fade"],
            words: [
                "scroll bar",
                "scrollbar",
                "scrollbars",
                "overlay",
                "fade",
                "hide",
                "auto hide",
                "when scrolling",
            ],
            advanced: true
        ),
        .init(
            id: "window.glass",
            group: "window",
            icon: "square.on.square.intersection.dashed",
            title: "Glass",
            detail: "You see what is behind the window, blurred, through the tabs and the frame",
            more: "As in Arc and Zen. The glass takes the space's colour; how see-through it is, and its grain, are in the space's menu › Colour…. Not in full screen.",
            keys: ["window.glass"],
            words: [
                "glass",
                "translucent",
                "transparent",
                "blur",
                "frosted",
                "vibrancy",
                "see through",
                "arc",
                "zen",
            ]
        ),
        .init(
            id: "window.glass.pages",
            group: "window",
            icon: "doc.on.doc",
            title: "Pages on the glass",
            detail: "Pages leave out the ground they draw under themselves",
            more: "Where a site, or an extension's styles, leaves its own background out, the glass shows through the page. Most sites paint their own background and look the same.",
            keys: ["window.glass.pages"],
            words: [
                "glass",
                "transparent",
                "see through",
                "page",
                "background",
                "zen internet",
                "extension",
            ],
            within: "window.glass"
        ),
        .init(
            id: "window.glass.style",
            group: "window",
            icon: "drop",
            title: "Glass style",
            detail: "Frosted, or the Mac's Liquid Glass",
            keys: ["window.glass.style"],
            words: ["liquid glass", "liquid", "frosted", "glass", "tahoe"],
            parent: "window.glass"
        ),
        .init(
            id: "window.glass.clear",
            group: "window",
            icon: "circle.lefthalf.filled",
            title: "Transparency",
            detail: "From the space's colour on the glass to clear glass",
            keys: ["window.glass.clear"],
            words: ["transparency", "tint", "opacity", "glass"],
            parent: "window.glass"
        ),
        .init(
            id: "window.glass.grain",
            group: "window",
            icon: "circle.dotted",
            title: "Grain",
            detail: "A fine speckle over the glass",
            keys: ["window.glass.grain"],
            words: ["grain", "noise", "texture", "glass"],
            parent: "window.glass",
            advanced: true
        ),
        .init(
            id: "tabs.liquid",
            group: "tablook",
            icon: "drop.halffull",
            title: "Liquid Glass tab",
            detail: "The tab you're on sits under a pane of glass that slides to the next tab",
            more: "It bends the tabs it passes over. Split pages keep their grey, and pinned squares in colour their own look; pinned squares follow Glass on pinned squares. Under Reduce Motion it goes straight to the tab you pick.",
            keys: ["tabs.liquid"],
            words: [
                "liquid glass",
                "liquid",
                "glass",
                "active tab",
                "selected tab",
                "animation",
                "wobble",
            ],
            advanced: true
        ),
        .init(
            id: "tabs.liquid.pins",
            group: "tablook",
            icon: "pin",
            title: "Glass on pinned squares",
            detail: "The pinned square you're on sits under the glass too",
            keys: ["tabs.liquid.pins"],
            words: ["liquid glass", "glass", "pinned", "pin", "square"],
            advanced: true,
            within: "tabs.liquid"
        ),
        .init(
            id: "sidebar.roomy",
            group: "tablook",
            icon: "textformat.size.larger",
            title: "Roomier tabs",
            detail: "Taller rows, larger titles and bigger pinned squares in the column",
            keys: ["sidebar.roomy"],
            words: ["bigger", "larger", "text size", "accessibility"],
            parent: "tabs.layout"
        ),
        .init(
            id: "sidebar.roomy.squares",
            group: "tablook",
            icon: "square.grid.2x2",
            title: "Bigger pinned squares",
            detail: "The pinned squares grow with the rows; off, they keep their usual size",
            keys: ["sidebar.roomy.squares"],
            words: [
                "pins",
                "pinned",
                "squares",
                "small",
                "smaller",
                "favorites",
                "arc",
                "laptop",
            ],
            within: "sidebar.roomy"
        ),
        .init(
            id: "pins.corner",
            group: "tablook",
            icon: "square.on.square",
            title: "Pinned square corners",
            detail: "From sharp, boxy corners to round ones",
            keys: [Preferences.pinCornerKey],
            words: [
                "radius",
                "rounded",
                "round",
                "boxy",
                "square",
                "corners",
                "pins",
                "pinned",
                "tiles",
                "zen",
            ],
            within: "sidebar.roomy"
        ),
        .init(
            id: "pins.size",
            group: "tablook",
            icon: "square.grid.2x2",
            title: "Pinned square size",
            detail: "As many to a row as fit, or fewer and wider",
            keys: [Preferences.pinSizeKey],
            words: [
                "bigger",
                "larger",
                "wide",
                "wider",
                "pins",
                "pinned",
                "tiles",
                "grid",
                "zen",
                "per row",
                "essentials",
            ],
            within: "sidebar.roomy"
        ),
        .init(
            id: "sidebar.doorsUp",
            group: "tablook",
            icon: "rectangle.topthird.inset.filled",
            title: "Buttons at the top",
            detail: "Bookmarks, extensions and downloads beside back, forward and reload, when they fit",
            keys: ["sidebar.doorsUp"],
            words: ["minimal", "toolbar", "footer", "bottom", "icons", "clean"],
            advanced: true,
            within: "window.column"
        ),
        .init(
            id: "sidebar.evenHelm",
            group: "tablook",
            icon: "distribute.horizontal.center",
            title: "Space out back, forward and reload",
            detail: "In their own row under the window's buttons in a narrow sidebar, each in an equal share",
            more: "When the sidebar is pulled too narrow for them beside the window's buttons, back, forward and reload go down to a row of their own. Off, they sit together at its start; on, each sits in the middle of an equal share of it, 4 points apart as the pinned squares are, so where three pins fit in a row they line up over them. In full screen, with the window's buttons gone, they keep the top row and space out across it the same way, unless the sidebar button or Buttons at the top shares that row.",
            keys: ["sidebar.evenHelm"],
            words: [
                "evenly",
                "even",
                "spacing",
                "spaced",
                "equal",
                "centre",
                "center",
                "navigation",
                "buttons",
                "narrow",
            ],
            advanced: true,
            within: "window.column"
        ),
        .init(
            id: "sidebar.still",
            group: "window",
            icon: "hand.raised",
            title: "Move the window by its top only",
            detail: "The empty sidebar under the tabs no longer drags the window",
            more: "Off, a press-drag anywhere empty in the sidebar moves the window, as a title bar does. On, only the band at the top with the window's buttons moves it; double-click and right-click under the tabs work as before.",
            keys: ["sidebar.still"],
            words: [
                "drag",
                "move",
                "window",
                "misclick",
                "empty",
                "sidebar",
                "background",
                "title bar",
            ],
            advanced: true,
            within: "window.column"
        ),
        .init(
            id: "sidebar.arc",
            group: "window",
            icon: "sidebar.left",
            title: "Arc-style sidebar",
            detail: "Airier pinned squares, the tab you're on as a raised card, guides in pin folders",
            keys: [Preferences.arcSidebarKey],
            words: [
                "arc",
                "sidebar",
                "favorites",
                "pins",
                "folders",
                "look",
                "cards",
            ],
            advanced: true,
            within: "window.column"
        ),
        .init(
            id: "extensions.atAddress",
            group: "tablook",
            icon: "puzzlepiece.extension",
            title: "Extensions at the address",
            detail: "Pinned extensions beside the address when they fit, in rows under it when they don't",
            keys: ["extensions.atAddress"],
            words: [
                "extensions",
                "pinned",
                "arc",
                "address",
                "grid",
                "rows",
                "toolbar",
            ],
            advanced: true,
            within: "window.column"
        ),
        .init(
            id: "buttons.shown",
            group: "tablook",
            icon: "square.grid.3x1.below.line.grid.1x2",
            title: "Buttons",
            detail: "Untick any you reach with the keys: the tabs get the room",
            kind: .wide,
            advanced: true
        ),
        .init(
            id: "helm.shown",
            group: "tablook",
            icon: "arrow.left.arrow.right",
            title: "Back, forward and reload",
            detail: "Untick any you reach with the keys: the tabs get the room",
            more: "⌘[, ⌘] and ⌘R work whichever are shown. In the column they sit beside the window's buttons; across the top, at the row's end.",
            keys: ["helm.back.hidden", "helm.forward.hidden", "helm.reload.hidden"],
            words: ["toolbar", "buttons", "navigation", "hide", "back", "forward", "reload", "minimal", "clean"],
            kind: .wide,
            advanced: true,
            within: "buttons.shown"
        ),
        .init(
            id: "foot.shown",
            group: "tablook",
            icon: "square.grid.3x1.below.line.grid.1x2",
            title: "Buttons under the column",
            detail: "Untick New tab, extensions, bookmarks or your profile to hide its button",
            more: "New tab is the row under the tabs; ⌘T, a double-click below the tabs and the column's menu still open one. Across the top, the other buttons sit at the row's end. A pinned extension keeps its own button, and Bookmarks and Settings › Extensions are still in the menus.",
            keys: ["column.newTab.hidden", "foot.extensions.hidden", "foot.bookmarks.hidden", "foot.profile.hidden"],
            words: [
                "toolbar",
                "buttons",
                "footer",
                "bottom",
                "hide",
                "new tab",
                "plus",
                "extensions",
                "puzzle",
                "bookmarks",
                "profile",
                "customise",
                "customize",
                "minimal",
                "clean",
            ],
            kind: .wide,
            advanced: true,
            within: "buttons.shown"
        ),
        .init(
            id: "sidebar.foldButton",
            group: "tablook",
            icon: "sidebar.left",
            title: "Sidebar button",
            detail: "Beside the window's buttons, to hide the sidebar as ⌘S does",
            more: "With the sidebar hidden, ⌘S or the pointer at the window's edge brings it back; the button then keeps it out. With the address bar above the page, the button stays at the bar's start while the sidebar is hidden, as Arc's does, and brings it back.",
            keys: ["sidebar.foldButton"],
            words: [
                "hide sidebar",
                "collapse",
                "toggle",
                "fold",
                "traffic lights",
                "safari",
                "arc",
            ],
            advanced: true,
            within: "window.column"
        ),
        .init(
            id: "sidebar.narrowIcons",
            group: "tablook",
            icon: "rectangle.leftthird.inset.filled",
            title: "Narrow to icons",
            detail: "Pull the sidebar past its narrowest and it turns into a strip of site icons",
            more: "The strip keeps the space's colour and shows letters or icons as the tabs do. Back, forward and reload stay on their keys, or under the window's buttons with the switch below. Pull its edge back out, or press ⌘S, for titles again.",
            keys: ["sidebar.narrowIcons"],
            words: [
                "collapse",
                "collapsed",
                "compact",
                "narrow",
                "thin",
                "strip",
                "icons only",
                "auto",
            ],
            advanced: true,
            within: "window.column"
        ),
        .init(
            id: "sidebar.narrowIcons.helm",
            group: "tablook",
            icon: "arrow.clockwise",
            title: "Back, forward and reload in the strip",
            detail: "One above the other under the window's buttons, as with icons only",
            more: "Off, the strip of icons leaves them out and they stay on their keys: ⌘[, ⌘] and ⌘R. With the address bar above the page, they're there instead.",
            keys: ["sidebar.narrowIcons.helm"],
            words: [
                "back",
                "forward",
                "reload",
                "refresh",
                "navigation",
                "buttons",
                "strip",
                "narrow",
                "icons only",
                "collapsed",
            ],
            advanced: true,
            within: "window.column"
        ),
        .init(
            id: "sidebar.player",
            group: "tablook",
            icon: "play.circle",
            title: "What's playing in other tabs",
            detail: "At the foot of the sidebar, to pause it, play it again or go to it",
            more: "A tab playing sound while you're on another one shows above the sidebar's foot.",
            keys: ["sidebar.player"],
            words: ["media", "music", "now playing", "pause", "player", "sound", "audio"],
            kind: .note,
            findOnly: true
        ),
        .init(
            id: SpotifyPlayer.settingKey,
            group: "window",
            icon: "music.note",
            title: "Spotify in the sidebar",
            detail: "The song playing in your Spotify app shows at the foot of the sidebar",
            more: "Pause, play, skip or go back, or bring Spotify to the front from its row. macOS asks once whether Search may control Spotify; no Spotify account is connected. The Album art row loads the song's cover from Spotify's image server.",
            keys: [SpotifyPlayer.settingKey],
            words: ["spotify", "music", "now playing", "song", "track", "player", "pause", "play", "audio"],
            advanced: true,
            within: "window.column"
        ),
        .init(
            id: SpotifyRowStyle.key,
            group: "window",
            icon: "rectangle.portrait",
            title: "Spotify row",
            detail: "Thin, or taller with the song’s album cover and two lines",
            more: "Album art shows the track’s cover beside the song and artist on two lines, with the same previous, pause or play and next buttons. Thin keeps the single line and small Spotify icon.",
            keys: [SpotifyRowStyle.key],
            words: [
                "spotify",
                "row",
                "thin",
                "compact",
                "small",
                "thick",
                "tall",
                "large",
                "album",
                "album art",
                "artwork",
                "cover",
                "image",
                "picture",
                "gif",
                "two lines",
                "artist",
                "song",
            ],
            kind: .wide,
            advanced: true,
            within: "window.column"
        ),
        .init(
            id: "glyph",
            group: "tablook",
            icon: "app",
            title: "Tabs show",
            detail: "A letter or the site's icon",
            more: "Beside the title, and on a pinned square.",
            keys: ["glyph"],
            words: ["favicon", "icons", "letters"],
            advanced: true
        ),
        .init(
            id: "tabs.highContrast",
            group: "tablook",
            icon: "bold",
            title: "High contrast text",
            detail: "Tab titles in black or white, instead of soft grey",
            keys: ["tabs.highContrast"],
            words: ["contrast", "accessibility", "bold", "readable", "black", "white"]
        ),
        .init(
            id: "tabs.pinCounts",
            group: "tablook",
            icon: "app.badge",
            title: "Show counts on pins",
            detail: "A pinned page's unread count, as a badge on its icon",
            keys: ["tabs.pinCounts"],
            words: [
                "badge",
                "unread",
                "count",
                "messages",
                "notifications",
                "pinned",
                "whatsapp",
            ],
            kind: .note,
            findOnly: true
        ),
        .init(
            id: "bookmarks.bar",
            group: "tablook",
            icon: "bookmark",
            title: "Show the bookmarks bar",
            detail: "Your bookmarks in a row above the page",
            keys: ["bookmarks.bar"],
            words: ["favorites bar"]
        ),
        .init(
            id: "bookmarks.side",
            group: "tablook",
            icon: "list.bullet.rectangle",
            title: "Show the bookmarks bar in the sidebar",
            detail: "At the top of the sidebar in every space, its folders opening inline",
            more: "A row for each bookmark and folder on the bar, before your pinned rows, instead of above the page. A click on a folder opens it inline, its bookmarks and folders indented under it, and another click folds it away; folders stay open as you left them. With the sidebar icons only, a folder opens as a menu, as on the bar.",
            keys: ["bookmarks.side"],
            words: [
                "favorites bar",
                "bookmarks toolbar",
                "sidebar",
                "column",
                "folders",
                "inline",
                "tree",
                "expand",
                "nested",
                "fold",
                "outline",
            ],
            parent: "bookmarks.bar"
        ),
        .init(
            id: "bookmarks.extras",
            group: "tablook",
            icon: "bookmark",
            title: "Bookmarks bar",
            detail: "Icons only, or only on new tabs",
            kind: .wide,
            advanced: true
        ),
        .init(
            id: "bookmarks.iconsOnly",
            group: "tablook",
            icon: "square.grid.2x2",
            title: "Show icons only on the bookmarks bar",
            detail: "Each bookmark as its site's icon, its name on hover",
            more: "Folders keep their names. With the bookmarks in the sidebar, they sit side by side there as tiles. A bookmark you renamed to nothing already shows its icon alone.",
            keys: ["bookmarks.iconsOnly"],
            words: [
                "favorites bar",
                "bookmarks toolbar",
                "favicons",
                "compact",
                "icon only",
                "names",
                "titles",
            ],
            advanced: true,
            within: "bookmarks.extras"
        ),
        .init(
            id: "bookmarks.newTabOnly",
            group: "tablook",
            icon: "plus.square",
            title: "Show the bookmarks bar only on new tabs",
            detail: "Hidden while a page is open, as Chrome and Edge can",
            more: "The bar comes back as soon as the tab on screen is a new one, also with the column folded away.",
            keys: ["bookmarks.newTabOnly"],
            words: [
                "favorites bar",
                "bookmarks toolbar",
                "new tab",
                "only",
                "hide",
                "chrome",
                "edge",
            ],
            advanced: true,
            within: "bookmarks.extras"
        ),
        .init(
            id: "motion.light",
            group: "motion",
            icon: "leaf",
            title: "Save power in Low Power Mode",
            detail: "Less animation when the Mac saves power or runs hot; idle tabs sleep sooner",
            more: "In Low Power Mode, or while the Mac runs hot. Pages are left as they are.",
            keys: [Motion.lightKey],
            words: ["battery", "animations", "motion"],
            kind: .note,
            findOnly: true
        ),
        .init(
            id: "motion.extras",
            group: "motion",
            icon: "wind",
            title: "Motion",
            detail: "Fewer animations, download arcs, or snappier space switches",
            kind: .wide,
            advanced: true
        ),
        .init(
            id: "motion.downloads",
            group: "motion",
            icon: "arrow.down.circle",
            title: "Animate downloads",
            detail: "A new download arcs into the downloads button, and a check shows when it's in",
            more: "From where you clicked. Skipped with Reduce Motion; the Saved line still says when a file is in.",
            keys: ["motion.downloads"],
            words: ["downloads", "animation", "arc", "fly", "checkmark", "motion"],
            advanced: true,
            within: "motion.extras"
        ),
        .init(
            id: "motion.snappySpaces",
            group: "motion",
            icon: "hare",
            title: "Snappier space switches",
            detail: "Quicker spring when changing spaces by click or key; swipes stay as they are",
            more: "Uses a tighter spring and a brief press on the space button when switching by click or shortcut, closer to Arc. Trackpad swipes are unchanged, and Reduce animations still skips the slide.",
            keys: [SwipeGlide.snappyKey],
            words: [
                "spaces",
                "spring",
                "snappy",
                "faster",
                "animation",
                "motion",
                "arc",
                "switch",
                "click",
                "shortcut",
            ],
            advanced: true,
            within: "motion.extras"
        ),
        .init(
            id: "motion.instant",
            group: "motion",
            icon: "bolt",
            title: "Reduce animations",
            detail: "Switching tabs, spaces and panels happens at once, without sliding or fading",
            more: "For Search alone, whatever Reduce Motion in System Settings says. The tab ⌘1–⌘9 picks is lit at once, and the page shows at once.",
            keys: [Motion.instantKey],
            words: [
                "animations",
                "motion",
                "instant",
                "faster",
                "reduce motion",
                "transitions",
            ],
            advanced: true,
            within: "motion.extras"
        ),

        // Tabs
        .init(
            id: "tabs.newPlace",
            group: "newtabs",
            icon: "arrow.right.to.line",
            title: "New tab position",
            detail: "Where a link or ⌘T's new tab goes in the row",
            more: "After current puts a link you ⌘-click right after its page; ⌘T's new tab goes at the end unless ⌘T opens after current too is on. Pins stay first; a link from a group stays in it. With the tabs down the side, Top also puts the New tab row above the tabs, under any groups.",
            keys: ["tabs.newPlace"],
            words: ["new tab", "order"]
        ),
        .init(
            id: "tabs.privateWindow",
            group: "newtabs",
            icon: "macwindow",
            title: "Open private tabs in a separate window",
            detail: "⇧⌘N and Open in Private Tab use one private window for each profile",
            keys: ["tabs.privateWindow"],
            words: ["private browsing", "incognito"],
            within: "tabs.newPlace"
        ),
        .init(
            id: "tabs.newPrivate",
            group: "newtabs",
            icon: "eye.slash.circle",
            title: "New tabs are private",
            detail: "⌘T, the + button and ⌘N open a private tab",
            more: "With private tabs in a separate window, they open there. Pinned tabs, the tabs brought back at launch, links from a regular tab and New Tab in Group stay as they are.",
            keys: ["tabs.newPrivate"],
            words: ["private browsing", "incognito", "always private", "private mode"],
            within: "tabs.newPlace"
        ),
        .init(
            id: "tabs.newEveryTime",
            group: "newtabs",
            icon: "plus.square.on.square",
            title: "⌘T always opens another tab",
            detail: "Even with an empty new tab open, as in Safari",
            more: "Off, ⌘T goes to the empty new tab you already have, so no row of empty tabs builds up. Either way, a new tab you typed something in keeps it, and ⌘T opens another beside it.",
            keys: ["tabs.newEveryTime"],
            words: [
                "cmd t",
                "new tab",
                "empty tab",
                "blank tab",
                "another tab",
                "safari",
                "reuse",
            ],
            within: "tabs.newPlace"
        ),
        .init(
            id: "tabs.newAfterCurrent",
            group: "newtabs",
            icon: "arrow.right.to.line.compact",
            title: "⌘T opens after current too",
            detail: "⌘T's new tab goes right after the tab you're on, as a ⌘-clicked link does",
            more: "From a pin, it goes first after the pins; from a split, after the split. From a tab in a group it goes at the end, as before, since ⌘T's tab is in no group.",
            keys: ["tabs.newAfterCurrent"],
            words: [
                "cmd t",
                "new tab",
                "next to",
                "beside",
                "after current",
                "position",
                "order",
            ],
            within: "tabs.newPlace"
        ),
        .init(
            id: "tabs.groupCommandLinks",
            group: "newtabs",
            icon: "folder.badge.plus",
            title: "Group ⌘-clicked links",
            detail: "Keep links you ⌘-click in a tab group with the page they came from",
            more: "The first ⌘-click makes a group named for the site. Links from a group stay in it. Pins and private tabs stay outside groups.",
            keys: ["tabs.groupCommandLinks"],
            words: ["command click", "cmd click", "tab groups", "links", "dia"],
            within: "tabs.newPlace"
        ),
        .init(
            id: "tabs.frontBeside",
            group: "newtabs",
            icon: "arrow.turn.down.right",
            title: "Links opened in front go beside their page",
            detail: "A link that opens a new tab lands right after the tab it came from",
            more: "In the order you click them, as ⌘-clicks do, while you go back and forth between the page and the tabs it opened. Going to any other tab starts again right after the page.",
            keys: ["tabs.frontBeside"],
            words: ["target blank", "new tab", "order", "next to", "opener", "link"],
            kind: .note,
            findOnly: true
        ),
        .init(
            id: "tabs.newAfterLast",
            group: "closing",
            icon: "plus.rectangle.on.rectangle",
            title: "Leave a new tab when the last tab closes",
            detail: "Otherwise you land on a pinned tab",
            keys: ["tabs.newAfterLast"],
            words: ["last tab"],
            kind: .note,
            findOnly: true
        ),
        .init(
            id: "tabs.closeShortcut",
            group: "closing",
            icon: "xmark.rectangle",
            title: "What ⌘W closes",
            detail: "By default, grouped tabs are put away: their pages unload and their rows stay",
            kind: .wide,
            advanced: true
        ),
        .init(
            id: "tabs.closeGroupedTabs",
            group: "closing",
            icon: "xmark.rectangle",
            title: "⌘W closes grouped tabs in one press",
            detail: "Off: ⌘W puts the page away and keeps the tab in its group",
            more: "Right-click a grouped tab and choose Put Away to keep its row. Reopen a closed tab with ⇧⌘T.",
            keys: ["tabs.closeGroupedTabs"],
            words: ["cmd w", "tab groups", "close tab", "put away", "gray", "grey"],
            advanced: true,
            within: "tabs.closeShortcut"
        ),
        .init(
            id: "tabs.keepWindow",
            group: "closing",
            icon: "macwindow",
            title: "Keep the window when its last tab closes",
            detail: "⌘W on the last, empty tab leaves it; ⇧⌘W closes the window",
            more: "As in Arc: closing the last page leaves an empty tab, and closing that one does nothing more, so a window isn't closed by a ⌘W too many.",
            keys: ["tabs.keepWindow"],
            words: ["last tab", "close window", "keep window", "cmd w"],
            advanced: true,
            within: "tabs.closeShortcut"
        ),
        .init(
            id: "tabs.closeWindowWithPage",
            group: "closing",
            icon: "xmark.rectangle",
            title: "Close the window with its last page",
            detail: "⌘W on the only page closes the window instead of leaving an empty tab",
            more: "As in Safari and Chrome. Only when the page is the window's only tab: with pins or groups beside it nothing changes. ⇧⌘T brings the window back with its page. The other end of Keep the window when its last tab closes: turning one on turns the other off.",
            keys: ["tabs.closeWindowWithPage"],
            words: ["last tab", "close window", "cmd w", "safari", "chrome"],
            advanced: true,
            within: "tabs.closeShortcut"
        ),
        .init(
            id: "tabs.closeUnderField",
            group: "closing",
            icon: "xmark.square",
            title: "⌘W closes the tab under the address field",
            detail: "Otherwise it puts the field away first",
            more: "For the field ⌘L or ⌘K raised over a page, as in Safari and Chrome. ⌘T's floating new tab is still only put away, and Escape always puts the field away.",
            keys: ["tabs.closeUnderField"],
            words: [
                "cmd w",
                "cmd l",
                "address field",
                "close tab",
                "safari",
                "chrome",
            ],
            advanced: true,
            within: "tabs.closeShortcut"
        ),
        .init(
            id: "tabs.closeGoesBack",
            group: "closing",
            icon: "arrow.uturn.backward",
            title: "Closing a tab goes back to the one before",
            detail: "Otherwise you land on the tab beside it",
            more: "The tab you viewed last in this space, as ⌃Tab would take you. The other half of a Split View stays first.",
            keys: ["tabs.closeGoesBack"],
            words: ["close", "previous tab", "recent"]
        ),
        .init(
            id: "tabs.swipeBackCloses",
            group: "closing",
            icon: "xmark.circle",
            title: "Swipe back closes a tab a link opened",
            detail: "Back to the tab you were on, as Safari and Arc do",
            more: "On the page a link opened in a new tab, with nothing before it, a swipe back shows a cross and closes the tab, then goes to the tab you viewed last. Pages you clicked through in the tab go back as usual first. Only the swipe: a mouse's back button does nothing there, as before.",
            keys: ["tabs.swipeBackCloses"],
            words: [
                "swipe",
                "back",
                "close",
                "target blank",
                "new tab",
                "opener",
                "gesture",
                "link",
            ],
            kind: .note,
            findOnly: true
        ),
        .init(
            id: "home.grid",
            group: "newtabs",
            icon: "square.grid.4x3.fill",
            title: "Show the Home bookmarks on a new tab",
            detail: "The sites of your bookmark folder called Home, under the address field",
            more: "Make a folder called Home in Bookmarks and put sites in it: a blank tab shows up to 16 of them as tiles with their names, in the order you keep them.",
            keys: ["home.grid"],
            words: ["home", "home page", "start page", "new tab", "speed dial", "favorites"],
            kind: .note,
            findOnly: true
        ),
        .init(
            id: "home.tiles",
            group: "newtabs",
            icon: "square.grid.3x2",
            title: "Your sites on a new tab",
            detail: "Small chips of your sites under the address field; add, edit and move them there",
            more: "Click + to add a site, or right-click a tab and choose Add to New Tabs. Right-click a chip to edit or remove it, or click the × that shows on hover; drag chips to reorder them, or select one with Tab and press ⌘ with an arrow. Up to 12. They\u{2019}re kept in your bookmark folder called Home, so each profile has its own and they sync with your bookmarks. Private tabs show them but don\u{2019}t change them, and a new tab never fetches anything for them.",
            keys: ["home.tiles"],
            words: [
                "shortcuts",
                "tiles",
                "speed dial",
                "top sites",
                "most visited",
                "favorites",
                "new tab",
                "start page",
                "home",
            ]
        ),
        .init(
            id: "tabs.undoReopens",
            group: "closing",
            icon: "arrow.uturn.backward.circle",
            title: "⌘Z reopens a closed tab",
            detail: "Right after closing it, as ⇧⌘T would; tabs just moved into a folder or group go back too",
            more: "Only while closing or moving them is the last thing you did: type or click anything else and ⌘Z undoes as before. A page that uses ⌘Z itself, such as a document or a drawing, keeps it. Several tabs moved together go back together.",
            keys: ["tabs.undoReopens"],
            words: [
                "undo",
                "reopen",
                "closed tab",
                "cmd z",
                "restore",
                "move",
                "folder",
                "group",
            ],
            kind: .note,
            findOnly: true
        ),
        .init(
            id: "tabs.switcher",
            group: "closing",
            icon: "arrow.left.arrow.right.square",
            title: "The ⌃Tab switcher",
            detail: "What a quick ⌃Tab goes to, and whether pins are in it",
            kind: .wide,
            advanced: true
        ),
        .init(
            id: "tabs.switcherBehindFirst",
            group: "closing",
            icon: "rectangle.stack",
            title: "⌃Tab goes to a link opened behind",
            detail: "Otherwise a quick ⌃Tab goes back to the tab you were on before",
            more: "A link you ⌘-click, middle-click or open with Open Link in New Tab comes right after the page in the ⌃Tab switcher, the newest first. Off, it comes after the tab you were on before.",
            keys: ["tabs.switcherBehindFirst"],
            words: ["ctrl tab", "switcher", "background", "recent", "new tab"],
            advanced: true,
            within: "tabs.switcher"
        ),
        .init(
            id: "tabs.switcherLeavesOutPins",
            group: "closing",
            icon: "pin.slash",
            title: "The ⌃Tab switcher leaves out pinned tabs",
            detail: "Otherwise pinned tabs appear alongside regular tabs",
            more: "When on, pinned tabs stay in their places and do not appear in the ⌃Tab switcher grid. Off, the switcher includes pinned tabs that are awake or in front.",
            keys: ["tabs.switcherLeavesOutPins"],
            words: ["ctrl tab", "switcher", "pins", "pinned", "exclude"],
            advanced: true,
            within: "tabs.switcher"
        ),
        .init(
            id: "tabs.keysLeaveOutPins",
            group: "closing",
            icon: "pin.slash",
            title: "Pins counted by Next Tab, Previous Tab and ⌘1–9",
            detail: "Count all pinned tabs, pinned squares only, or no pinned tabs",
            more: "The keys always count regular tabs. Pinned squares only counts the squares first and passes over pinned rows, inside and outside folders.",
            keys: [TabKeyPins.key, TabKeyPins.legacyKey],
            words: [
                "next tab",
                "previous tab",
                "cmd 1",
                "numbers",
                "pins",
                "pinned",
                "rows",
                "squares",
                "exclude",
                "skip",
            ],
            advanced: true,
            within: "tabs.switcher"
        ),
        .init(
            id: "tabs.numberStays",
            group: "closing",
            icon: "number",
            title: "⌘1–9 always stay on the tab",
            detail: "A pin's number pressed again stays on the pin, rather than going back",
            keys: ["tabs.numberStays"],
            words: ["cmd 1", "numbers", "toggle", "go back", "press again", "pins"],
            advanced: true,
            within: "tabs.switcher"
        ),
        .init(
            id: "tabs.lazy",
            group: "newtabs",
            icon: "hourglass",
            title: "Load background tabs when you go to them",
            detail: "A link opened behind the page waits until you go to its tab",
            more: "With ⌘-click, the middle button, or a batch of links from another app. ⇧⌘-click still takes you there at once.",
            keys: ["tabs.lazy"],
            words: ["lazy", "background"],
            advanced: true
        ),
        .init(
            id: "tabs.popupWindows",
            group: "newtabs",
            icon: "macwindow.on.rectangle",
            title: "Open sized pop-ups in small windows",
            detail: "A site that asks for a small window gets one, not a tab",
            more: "A call, a sign-in or a chat asking for a window its size gets one, as in Safari. Pop-up blocking still applies.",
            keys: ["tabs.popupWindows"],
            words: ["popup", "pop-up", "window"],
            kind: .note,
            findOnly: true
        ),
        .init(
            id: "tabs.sleep",
            group: "memory",
            icon: "moon.zzz",
            title: "Sleep tabs you aren't using",
            detail: "A resting tab lets its page go and comes back where you left it",
            more: "Pinned tabs in the space you're in, sound, calls and anything typed stay awake. Right-click a site's card to keep it awake.",
            keys: ["tabs.sleep", SleepPace.key],
            words: ["memory", "discard", "suspend", "ram"],
            kind: .wide
        ),
        .init(
            id: "tabs.sleep.selfSaving",
            group: "memory",
            icon: "doc.text",
            title: "Sleep pages that save by themselves, like Google Docs",
            detail: "Docs, Sheets and Slides sleep even with something typed in them",
            more: "Off, anything typed keeps a tab awake. Put Tab to Sleep asks first either way.",
            keys: ["tabs.sleep.selfSaving"],
            words: [
                "google docs",
                "sheets",
                "slides",
                "autosave",
                "typed",
                "sleep",
                "awake",
            ],
            within: "tabs.sleep"
        ),
        .init(
            id: "tabs.marks",
            group: "tabbar",
            icon: "number",
            title: "Tab titles and indicators",
            detail: "Sleeping tabs, shortcut numbers, memory on hover, tidy titles and GitHub pull requests",
            kind: .wide,
            advanced: true
        ),
        .init(
            id: "tabs.sleep.dim",
            group: "memory",
            icon: "moon",
            title: "Dim sleeping tabs",
            detail: "A resting tab's title and icon fade until you go to it",
            keys: ["tabs.sleep.dim"],
            words: ["sleep", "dim", "fade", "inactive", "suspend"],
            advanced: true,
            within: "tabs.marks"
        ),
        .init(
            id: "tabs.sleep.dimWaitingPins",
            group: "memory",
            icon: "pin.slash",
            title: "Dim pins not opened since launch",
            detail: "A pin holding no page yet fades until you open it",
            more: "Pinned squares fade by themselves; pins listed as rows fade with Dim sleeping tabs on. Pins stay awake once opened. Off, a pin waiting since launch looks like the others.",
            keys: ["tabs.sleep.dimWaitingPins"],
            words: [
                "pins",
                "pinned",
                "dim",
                "fade",
                "launch",
                "loaded",
                "unloaded",
                "sleep",
            ],
            advanced: true,
            within: "tabs.marks"
        ),
        .init(
            id: "tabs.keepAwakeRing",
            group: "tabbar",
            icon: "sun.max",
            title: "Ring kept-awake tabs in their icon's colours",
            detail: "A ring in the favicon's colours on a tab kept awake, while it holds its page",
            more: "The ring follows Keep This Site Awake on a site's card. A kept-awake tab you're on keeps its open look without one; one put down or asleep has none. A letter pin or one of Search's own pages gets a grey ring. Shown on rows and pinned squares.",
            keys: ["tabs.keepAwakeRing"],
            words: [
                "ring",
                "kept awake",
                "keep awake",
                "keep this site awake",
                "awake",
                "icon",
                "icon colours",
                "icon colors",
                "colour",
                "color",
                "pins",
                "pinned",
                "squares",
                "rows",
                "favicon",
                "border",
                "outline",
                "sleep",
                "standby",
            ],
            advanced: true,
            within: "tabs.marks"
        ),
        .init(
            id: "pins.colours",
            group: "memory",
            icon: "paintpalette",
            title: "Pinned squares in colour",
            detail: "Sleeping squares don't dim; the one you're on has a border in its icon's colours",
            more: "As in Arc: the square you're on is solid (white in a light window, dark grey in a dark one), and its border carries the icon's colours where they sit in it. A black logo gives a black border and one on a white tile a light grey; a letter, or one of Search's own pages, gets grey. The squares at the top of the column only.",
            keys: ["pins.colours"],
            words: [
                "arc",
                "pins",
                "pinned",
                "squares",
                "favorites",
                "favourites",
                "ring",
                "border",
                "outline",
                "colour",
                "color",
                "dim",
                "fade",
                "faded",
                "grey",
                "gray",
                "sleeping",
                "favicon",
            ],
            advanced: true,
            within: "tabs.marks"
        ),
        .init(
            id: "tabs.memory",
            group: "memory",
            icon: "memorychip",
            title: "Show tab memory on hover",
            detail: "The memory the page's WebKit process uses, in place of the tab's title",
            more: "Rest the pointer on a tab for a second to see it, in the column, the top bar and Split View. Pages can share a process, so two tabs can show the same number. A sleeping or empty tab keeps its title.",
            keys: ["tabs.memory"],
            words: ["ram", "process", "memory usage", "hover"],
            advanced: true,
            within: "tabs.marks"
        ),
        .init(
            id: "tabs.close.after",
            group: "memory",
            icon: "timer",
            title: "Close tabs you leave alone",
            detail: "Pinned, named and grouped tabs stay. ⇧⌘T brings one back",
            more: "Counted from when you last left the tab, while Search is quit too. Private tabs, sound, calls and anything typed stay.",
            keys: ["tabs.close.after"],
            words: ["auto close", "archive", "clean up"]
        ),
        .init(
            id: "tabs.shortcuts",
            group: "tabbar",
            icon: "command",
            title: "Show tab numbers while ⌘ is held",
            detail: "Which tab each ⌘1–9 selects; with a button per space, ⌃ numbers the spaces",
            keys: ["tabs.shortcuts"],
            words: ["numbers", "shortcut", "space numbers", "control"],
            advanced: true,
            within: "tabs.marks"
        ),
        .init(
            id: "tabs.groupColourBelow",
            group: "tabbar",
            icon: "rectangle.bottomthird.inset.filled",
            title: "Show group colour below the last tab",
            detail: "In the sidebar, leave as much colour below the last tab as beside it",
            keys: ["tabs.groupColourBelow"],
            words: ["tab groups", "color", "padding", "inset", "bottom", "spacing"],
            advanced: true,
            within: "tabs.marks"
        ),
        .init(
            id: "tabs.pullRequestStatus",
            group: "tabbar",
            icon: "arrow.triangle.branch",
            title: "Show GitHub pull request status on tabs",
            detail: "An icon beside the title for open, draft, merged or closed pull requests",
            more: "Read from the PR header on github.com. If the page doesn't identify the pull request and its state, no icon appears.",
            keys: ["tabs.pullRequestStatus"],
            words: ["github", "PR", "merged", "draft", "closed"],
            advanced: true,
            within: "tabs.marks"
        ),
        .init(
            id: "tabs.address",
            group: "tabbar",
            icon: "lock",
            title: "Show the address on the tab you're on",
            detail: "Its site in place of its title; the title comes back under the pointer",
            more: "Look-alike names in other alphabets show as they really are, and plain http says Not secure. Off, the tab you're on still says so for those two.",
            keys: ["tabs.address"],
            words: ["url", "domain", "security", "address bar"]
        ),
        .init(
            id: "tabs.click",
            group: "tabbar",
            icon: "cursorarrow.click",
            title: "Clicks on and beside the tabs",
            detail: "Rename tabs, copy selected addresses, or zoom from beside the tabs",
            kind: .wide,
            advanced: true
        ),
        .init(
            id: "tabs.copySelectedAddresses",
            group: "tabbar",
            icon: "link",
            title: "Copy selected tab addresses",
            detail: "Copy Address puts each selected tab's URL on its own line",
            more: "Select tabs with ⌘- or ⇧-click, then use Tab › Copy Address (⇧⌘C by default). If fewer than two selected tabs have an address, Copy Address still copies the page in front.",
            keys: ["tabs.copySelectedAddresses"],
            words: ["clipboard", "copy links", "multiple tabs", "cmd shift c"],
            advanced: true,
            within: "tabs.click"
        ),
        .init(
            id: "tabs.clickKeepsName",
            group: "tabbar",
            icon: "character.textbox",
            title: "Clicking the tab you're on keeps its name",
            detail: "Its address is edited in the address bar above, or with ⌘L",
            more: "With Always show the address bar on, in Settings › Appearance › Window: a click on the tab you're on leaves its title as it is, so the tabs stay a list of names. Rename is still in the tab's right-click menu, and Site Information… still shows the site card.",
            keys: ["tabs.clickKeepsName"],
            words: [
                "click",
                "tab name",
                "title",
                "keep name",
                "address bar",
                "edit address",
                "url",
                "sidebar",
                "rename",
                "arc",
            ],
            advanced: true,
            within: "tabs.click"
        ),
        .init(
            id: "tabs.clickRenames",
            group: "tabbar",
            icon: "pencil",
            title: "Double click to rename",
            detail: "A double-click on a tab opens its name to type over",
            more: "A double-click on a tab opens its name to type over, as Rename in its right-click menu does. A click on the tab you're on still opens its address, a moment later, once it can't be the start of a double-click.",
            keys: ["tabs.clickRenames"],
            words: ["rename", "name", "title", "double click", "click", "tab name"],
            advanced: true,
            within: "tabs.click"
        ),
        .init(
            id: "tabs.doubleClickTitleBar",
            group: "tabbar",
            icon: "macwindow",
            title: "Double-click beside the tabs acts as the title bar",
            detail: "Zoom, minimise or nothing, as macOS says, instead of a new tab",
            more: "A double-click in the empty space beside the tabs, or below them in the column, does what System Settings › Desktop & Dock says for a window's title bar: zoom, minimise or nothing. Off, it opens a new tab, as in Safari. Above and below the tabs it always acts as the title bar.",
            keys: ["tabs.doubleClickTitleBar"],
            words: [
                "double click",
                "double-click",
                "title bar",
                "titlebar",
                "zoom",
                "maximise",
                "maximize",
                "minimise",
                "minimize",
                "empty space",
                "new tab",
                "tab bar",
            ],
            advanced: true,
            within: "tabs.click"
        ),
        .init(
            id: "tabs.clearKeepsFront",
            group: "tabbar",
            icon: "trash.slash",
            title: "Clear keeps the tab you're on",
            detail: "The first click keeps the tab on screen and any tabs you've picked",
            more: "Clear, on the line over your tabs, leaves the tab on screen, both halves of a split, and tabs picked with ⌘- or ⇧-click. Click Clear again to close the remaining loose tabs. ⇧⌘T brings back what a click closed.",
            keys: ["tabs.clearKeepsFront"],
            words: [
                "clear",
                "close tabs",
                "keep active tab",
                "arc",
                "zen",
                "loose tabs",
            ],
            advanced: true,
            within: "tabs.click"
        ),
        .init(
            id: "tabs.tidy",
            group: "tabbar",
            icon: "sparkles",
            title: "Tidy tab titles",
            detail: "Apple Intelligence shortens long page titles to what the page is about",
            more: "Made on this Mac by the model built into macOS: nothing about the page leaves it. A tab you named keeps its name, and a page's own title comes back when it changes, until that one is tidied too.",
            keys: ["tabs.tidy"],
            words: ["apple intelligence", "ai", "title", "short", "clean", "tidy", "arc"],
            advanced: true,
            within: "tabs.marks"
        ),
        .init(
            id: "tabs.mirror",
            group: "tabwindows",
            icon: "rectangle.on.rectangle",
            title: "Same tabs in every window",
            detail: "Every window shows the same open tabs in a space",
            more: "A tab opened, closed, moved, grouped or renamed in one window is so in the others. Each window shows the page on its own, so the same tab can be open in two windows at once. Private tabs stay in their window, and closing a window leaves its tabs in the others.",
            keys: ["tabs.mirror"],
            words: [
                "mirror",
                "arc",
                "sync tabs",
                "shared tabs",
                "every window",
                "all windows",
                "same tabs",
                "windows",
            ],
            advanced: true
        ),
        .init(
            id: "tabs.livePages",
            group: "tabwindows",
            icon: "macwindow.and.cursorarrow",
            title: "Move the page to the window you're using",
            detail: "One live page for each tab, as in Arc, not one in each window",
            more: "Pick a tab in another window and its page comes over as it was, without loading again: what you typed, where you'd scrolled, a video, a call or a peek over it. The window it left shows Showing in another window, with Bring here. Closing the window that has the page leaves it in another window on the same space. Pins too, between windows on the same space; a private pin stays in its window.",
            keys: ["tabs.livePages"],
            words: [
                "arc",
                "live",
                "move page",
                "reload",
                "load again",
                "same page",
                "one page",
                "every window",
                "windows",
                "bring here",
                "call",
                "pin",
                "pinned",
            ],
            parent: "tabs.mirror",
            advanced: true,
            within: "tabs.mirror"
        ),
        .init(
            id: "tabs.outPinless",
            group: "tabwindows",
            icon: "pin.slash",
            title: "Tabs dragged out open in a window without pins",
            detail: "A clean window with only its own open tabs, as in Arc",
            more: "A tab dragged to another screen, or Move to New Window, opens a window that leaves the pinned squares, rows and folders out, and the column's spaces, bookmarks and downloads with them: back, forward and reload, the address, the space's name, its open tabs, New tab and the extensions are what it shows. Pins stay as they are in your other windows. Window › Hide Pins in This Window or Show Pins in This Window changes any window, the first one too, and each window keeps its choice.",
            keys: ["tabs.outPinless"],
            words: [
                "arc",
                "clean window",
                "no pins",
                "without pins",
                "hide pins",
                "drag out",
                "second screen",
                "new window",
                "move to new window",
                "windows",
            ],
            advanced: true,
            within: "tabs.mirror"
        ),

        // Browsing
        .init(
            id: "search.engine",
            group: "search",
            icon: "magnifyingglass",
            title: "Search with",
            detail: "Where words that aren't an address go",
            keys: ["search.engine", "search.custom", "search.customSuggest"],
            words: ["google", "duckduckgo", "engine", "kagi", "bing", "suggestions"]
        ),
        .init(
            id: "search.shift",
            group: "search",
            icon: "shift",
            title: "Shift-Return searches with",
            detail: "Off: Shift-Return does what Return does",
            more: "A second engine one key away: Return asks your default, Shift-Return asks this one, with exactly what you typed.",
            keys: ["search.shift", "search.shiftCustom"],
            words: [
                "shift enter",
                "second engine",
                "alternate",
                "google",
                "perplexity",
            ],
            advanced: true
        ),
        .init(
            id: "search.suggest",
            group: "search",
            icon: "text.magnifyingglass",
            title: "Suggestions from your search engine",
            detail: "What you type goes to your search engine, which suggests searches",
            more: "Its suggestions show under the address field. A custom engine can be given one under Search with. Never from a private tab, and never an address.",
            keys: ["search.suggest"],
            words: ["autocomplete", "suggest"]
        ),
        .init(
            id: "field.top",
            group: "search",
            icon: "return",
            title: "Return takes the top suggestion",
            detail: "Return goes to the place on top of the list, not a search for what you typed",
            more: "As in Arc's command bar: the first place under the field is picked as you type, so no arrow key is needed. ↑ lets go of it, and Return searches what you typed. An address typed out still goes where it says.",
            keys: ["field.top"],
            words: [
                "arc",
                "enter",
                "return",
                "first suggestion",
                "top hit",
                "autocomplete",
                "arrow keys",
                "command bar",
            ],
            advanced: true
        ),
        .init(
            id: "search.keywords",
            group: "search",
            icon: "character.cursor.ibeam",
            title: "Site shortcuts",
            detail: "A word before your search sends it to that site: \"yt cats\"",
            keys: ["search.keywords"],
            words: ["keyword", "bang"]
        ),
        .init(
            id: "links.little",
            group: "links",
            icon: "rectangle.on.rectangle",
            title: "Open links from other apps in",
            detail: "A quick look, or a tab in Search",
            more: "A small window closes with Escape or becomes a tab with Open in Search (⌘O). A tab opens in the space your browser window shows. Space routing, the space chooser and reuse of open tabs still apply.",
            keys: [Preferences.littleKey],
            words: [
                "little arc",
                "mini window",
                "external links",
                "browser tab",
                "last-used space",
            ]
        ),
        .init(
            id: "links.little.tabs",
            group: "links",
            icon: "arrow.right.square",
            title: "Go to a tab that has the page",
            detail: "A link from another app switches to that tab instead of opening the page again",
            keys: ["links.little.tabs"],
            words: ["switch to tab", "already open", "duplicate", "existing tab"],
            within: "links.little"
        ),
        .init(
            id: "reader.follows",
            group: "reading",
            icon: "circle.righthalf.filled",
            title: "Reading mode follows light and dark",
            detail: "In a dark window the article is light on dark",
            more: "A small switch in its corner makes an article light, dark or as the window is, kept for the next one.",
            keys: ["reader.follows"],
            words: ["reader", "dark"],
            kind: .note,
            findOnly: true
        ),
        .init(
            id: "float.style",
            group: "video",
            icon: "pip",
            title: "The floating video",
            detail: "Search's own window, or macOS's picture in picture",
            more: "Search's window floats a video without a click and keeps its page alive in it. Picture in picture is the one Safari uses, with the system's controls.",
            keys: ["float.style"],
            words: ["pip", "picture in picture", "mini player"]
        ),
        .init(
            id: YouTubePiPSkip.key,
            group: "video",
            icon: "forward.end",
            title: "Show YouTube’s Skip Ad in floating video",
            detail: "In Search’s window, when YouTube lets you skip the ad",
            keys: [YouTubePiPSkip.key],
            words: ["youtube", "ads", "skip", "picture in picture", "pip"],
            within: "float.style"
        ),
        .init(
            id: "float.own",
            group: "video",
            icon: "pip.exit",
            title: "Float the video on its own",
            detail: "A playing video comes out when you leave its tab, or Search",
            more: "It goes back into its tab when you return, and stays put while its window is still in view on another screen. ⇧⌘P still floats one by hand. A Google Meet call has its own switch: Google Meet's own mini window.",
            keys: ["float.leave", "float.away"],
            words: ["pip", "picture in picture", "switch apps"],
            kind: .wide
        ),
        .init(
            id: "float.minimize",
            group: "video",
            icon: "minus.circle",
            title: "Minimize the floating video",
            detail: "A button tucks the floating video small. The same button brings it back",
            keys: ["float.minimize"],
            words: ["minimize", "pip", "collapse", "small"],
            kind: .note,
            findOnly: true
        ),
        .init(
            id: "meet.pip",
            group: "video",
            icon: "person.2.crop.square.stack",
            title: "Google Meet's own mini window",
            detail: "Leave a Meet call's tab and the call comes along in a small window, with Meet's buttons",
            more: "As in Chrome: the call's tiles and Meet's own mute, camera and leave, in a corner over every app. It closes when you go back to the call, or with Meet's own back-to-tab button. Meet is told Search is Chrome, which it asks for.",
            keys: ["meet.pip"],
            words: [
                "google meet",
                "meet",
                "picture in picture",
                "pip",
                "mini window",
                "call",
                "video call",
                "document picture-in-picture",
            ],
            kind: .note,
            findOnly: true
        ),
        .init(
            id: "media.click",
            group: "video",
            icon: "play.slash",
            title: "Auto-play",
            detail: "Whether videos start by themselves, and with their sound",
            more: "As in Safari. Stop Media with Sound lets a muted video start and keeps sound waiting for a click; a site's card can let it play sound. Allow All lets every site play with sound, Never lets none start until clicked.",
            keys: [Preferences.waitsKey, Preferences.soundKey],
            words: [
                "autoplay",
                "auto-play",
                "videos wait for a click",
                "sound",
                "allow all",
                "never auto-play",
                "stop media with sound",
            ]
        ),
        .init(
            id: "video.keys",
            group: "video",
            icon: "space",
            title: "Space and arrow keys control videos",
            detail: "Space plays or pauses a clicked video, and ← → skip five seconds, as in Chrome",
            more: "For videos with the browser's own controls. Players a site draws itself, as on YouTube, keep their own keys.",
            keys: ["video.keys"],
            words: [
                "space bar",
                "spacebar",
                "arrow keys",
                "seek",
                "pause",
                "play",
                "keyboard",
                "video",
            ],
            kind: .note,
            findOnly: true
        ),
        .init(
            id: "fullscreen.extras",
            group: "video",
            icon: "arrow.up.left.and.arrow.down.right",
            title: "Full screen",
            detail: "A separate desktop for the video, full screen in this window, or Esc twice",
            kind: .wide,
            advanced: true
        ),
        .init(
            id: InWindowFullScreen.key,
            group: "video",
            icon: "macwindow",
            title: "Full screen in this window",
            detail: "The video stays here and this window goes full screen on the desktop you are on",
            more: "Off, the video moves to its own full-screen desktop, as in Safari. Esc or the player's exit button leaves; if this window was not already full screen, it returns to the size it had.",
            keys: [InWindowFullScreen.key],
            words: [
                "fullscreen",
                "video",
                "desktop",
                "space",
                "in-window",
                "same space",
                "this window",
            ],
            advanced: true,
            within: "fullscreen.extras"
        ),
        .init(
            id: "fullscreen.keepsWindow",
            group: "video",
            icon: "square.split.1x2",
            title: "Keep browsing on a separate desktop",
            detail: "The video's own full-screen desktop; this window stays here with your tabs",
            more: "Only when Full screen in this window is off. Esc over the video brings it back into its tab.",
            keys: ["fullscreen.keepsWindow"],
            words: [
                "full screen",
                "desktop",
                "space",
                "video",
                "keep window",
                "tabs",
            ],
            advanced: true,
            within: "fullscreen.extras"
        ),
        .init(
            id: "fullscreen.escapeTwice",
            group: "video",
            icon: "escape",
            title: "Press Esc twice to leave full screen",
            detail: "The first press shows a reminder, as in Arc",
            keys: ["fullscreen.escapeTwice"],
            words: ["escape", "full screen"],
            advanced: true,
            within: "fullscreen.extras"
        ),
        .init(
            id: "translate.target",
            group: "pages",
            icon: "translate",
            title: "Translation language",
            detail: "Pages are translated on this Mac",
            keys: ["translate.target"],
            words: ["translate", "language"]
        ),
        .init(
            id: "pageZoom",
            group: "pages",
            icon: "plus.magnifyingglass",
            title: "Page zoom",
            detail: "Where every site starts. ⌘+ and ⌘− are kept for each site",
            keys: ["pageZoom"],
            words: ["zoom", "size", "scale"]
        ),
        .init(
            id: "pages.capture",
            group: "pages",
            icon: "camera.viewfinder",
            title: "Capture pages",
            detail: "Capture… in the View menu copies an area, a part or the whole page",
            more: "Drag across an area, click an element, or choose Whole Page; Esc cancels. The picture is copied and saved as a PNG in your downloads folder (unless Copy captures only is on), and goes nowhere else.",
            keys: ["pages.capture"],
            words: ["screenshot", "capture", "snapshot", "picture", "png", "arc"],
            kind: .note,
            findOnly: true
        ),
        .init(
            id: "pages.extras",
            group: "pages",
            icon: "camera.viewfinder",
            title: "Capture, Hide Elements, page scripts and Find",
            detail: "Copy captures only, move or resize hidden things, run your own scripts, center matches",
            kind: .wide,
            advanced: true
        ),
        .init(
            id: "pages.capture.copyOnly",
            group: "pages",
            icon: "doc.on.clipboard",
            title: "Copy captures only",
            detail: "The picture is copied, and no file is saved in Downloads",
            keys: ["pages.capture.copyOnly"],
            words: [
                "screenshot",
                "capture",
                "clipboard",
                "copy",
                "png",
                "downloads",
                "save",
            ],
            advanced: true,
            within: "pages.extras"
        ),
        .init(
            id: "hiding.shapes",
            group: "pages",
            icon: "arrow.up.and.down.and.arrow.left.and.right",
            title: "Move and resize with Hide Elements",
            detail: "Drag what is outlined to move it, its right or bottom edge to resize it",
            more: "Kept for the site like a hidden thing, listed in Hidden on This Site and put back the same way; ⌘Z takes the last change back. A click still hides.",
            keys: ["hiding.shapes"],
            words: [
                "hide elements",
                "move",
                "resize",
                "drag",
                "size",
                "position",
                "zap",
                "arc",
                "boost",
            ],
            advanced: true,
            within: "pages.extras"
        ),
        .init(
            id: "sites.scripts",
            group: "pages",
            icon: "chevron.left.forwardslash.chevron.right",
            title: "Run your own page scripts",
            detail: "JavaScript files in your Scripts folder that declare where to run",
            more: "Off by default. Put .js files with a @match header in Application Support/Search/Scripts. Scripts never run in private tabs or on Search's own pages.",
            keys: ["sites.scripts"],
            words: [
                "userscript",
                "user script",
                "user scripts",
                "greasemonkey",
                "tampermonkey",
                "violentmonkey",
                "javascript",
                "js",
                "script",
                "scripts",
                "match",
                "inject",
                "custom script",
            ],
            kind: .wide,
            advanced: true,
            within: "pages.extras"
        ),
        .init(
            id: "find.center",
            group: "pages",
            icon: "magnifyingglass",
            title: "Center matches when finding",
            detail: "⌘F scrolls off-screen matches to the middle and marks the current one in a yellow bubble",
            keys: ["find.center"],
            words: ["find", "cmd f", "center", "middle", "scroll", "animation"],
            advanced: true,
            within: "pages.extras"
        ),
        .init(
            id: "sites.styles",
            group: "pages",
            icon: "paintbrush",
            title: "Your own style for a site",
            detail: "Change how a site looks with rules of your own: View › Edit Site Style…",
            more: "Applied as you type, to every page of that site, as Arc's Boosts. CSS only: Search never runs script you write in a page. Off, every style is kept but none is worn.",
            keys: ["sites.styles"],
            words: [
                "boost",
                "boosts",
                "css",
                "style",
                "stylesheet",
                "customize",
                "custom css",
                "arc",
                "theme",
            ],
            findOnly: true
        ),
        .init(
            id: "pages.120",
            group: "pages",
            icon: "speedometer",
            title: "Pages at 120 Hz",
            detail: "Smoother scrolling on screens that can. On power spares the battery",
            more: "Animations and scrolling in pages at up to 120 frames a second, instead of 60 as in Safari.",
            keys: ["pages.120.mode", "pages.120"],
            words: ["promotion", "frame rate", "fps", "smooth", "120"],
            advanced: true
        ),

        // Spaces & Pins
        .init(
            id: "arc.setup",
            group: "arc",
            icon: "wand.and.stars",
            title: "Set Up Like Arc",
            detail: "Tabs on the left, spaces, pinned rows, and Arc's habits, like closing tabs after 12 hours",
            more: "Also turns on New tab in a floating field, Float the video on its own, Swipe back closes a tab a link opened, and Peek at a link with a Shift-click. Only what is off changes. Undo puts back what you had.",
            words: [
                "arc",
                "the browser company",
                "auto archive",
                "archive",
                "peek",
                "picture in picture",
                "swipe back",
            ]
        ),
        .init(
            id: "arc.import",
            group: "arc",
            icon: "square.and.arrow.down",
            title: "Bring Arc's spaces and pins over",
            detail: "Your spaces, pinned tabs and folders, read from Arc on this Mac",
            words: ["arc", "import"]
        ),
        .init(
            id: "spaces",
            group: "spaces",
            icon: "square.stack.3d.up",
            title: "Spaces",
            detail: "Separate sets of tabs, switched with ⌃1–⌃9 or a swipe",
            more: "Each space can be signed in where the others are or start afresh, changed later from its menu. Mission Control's own Control-1 to Control-9, if you turned them on, take those keys first.",
            keys: ["spaces"],
            words: ["workspaces", "profiles", "reorder", "order", "arrange"]
        ),
        .init(
            id: "spaces.extras",
            group: "spaces",
            icon: "rectangle.3.group",
            title: "More for spaces",
            detail: "⌘1–⌘9, a button per space, asking where links go, and the same tab across spaces",
            kind: .wide,
            advanced: true
        ),
        .init(
            id: "spaces.commandNumbers",
            group: "spaces",
            icon: "command",
            title: "⌘1–⌘9 switch spaces",
            detail: "Tabs move to ⌃1–⌃9, as in Arc",
            more: "The two sets of keys swap places. A space's key you changed in Keyboard & Mouse › Shortcuts stays as you set it. Mission Control's own Control-1 to Control-9, if you turned them on, take those keys first.",
            keys: [Preferences.spacesOnCommandKey],
            words: [
                "arc",
                "cmd",
                "command",
                "control",
                "ctrl",
                "spaces",
                "numbers",
                "digits",
                "shortcut",
                "keys",
                "⌘1",
                "⌃1",
                "switch spaces",
                "swap",
            ],
            advanced: true,
            within: "spaces.extras"
        ),
        .init(
            id: "spaces.buttons",
            group: "spaces",
            icon: "square.grid.3x1.below.line.grid.1x2",
            title: "One button per space",
            detail: "Every space beside the bookmarks, one click away",
            more: "In place of the space's single icon and its menu. A click on the space you are in opens that menu, and the + after the last makes a new space (switchable below). At the foot of the column the buttons are centred.",
            keys: [Preferences.spaceButtonsKey],
            words: ["arc", "spaces", "buttons", "icons", "switcher", "dot", "footer", "bottom"],
            advanced: true,
            within: "spaces.extras"
        ),
        .init(
            id: "spaces.dots",
            group: "spaces",
            icon: "circle.grid.2x1",
            title: "Other spaces as dots",
            detail: "The space you're in keeps its icon",
            more: "The others are small dots in their colour (grey for a space without one), in the same order. Point at one for its name; a click goes to that space.",
            keys: [Preferences.spaceDotsKey],
            words: ["zen", "dots", "spaces", "buttons", "small", "compact", "footer"],
            parent: "spaces.buttons",
            advanced: true,
            within: "spaces.extras"
        ),
        .init(
            id: "spaces.plus",
            group: "spaces",
            icon: "plus",
            title: "A + after the last space",
            detail: "Makes a new space, as New Space… in the space's menu does",
            more: "Off, the row holds only the spaces' buttons; New Space… stays in the space's menu.",
            keys: [Preferences.spacePlusKey],
            words: ["plus", "+", "new space", "add", "button", "hide", "spaces", "footer"],
            parent: "spaces.buttons",
            advanced: true,
            within: "spaces.extras"
        ),
        .init(
            id: "spaces.heading",
            group: "spaces",
            icon: "text.alignleft",
            title: "Space name above the tabs",
            detail: "The space's icon and name, as Arc shows it",
            more: "A quiet line under the pinned squares, in the space's colour for its icon, so you see which space you are in without looking at the foot of the column. Not shown in the column of icons.",
            keys: [Preferences.spaceHeadingKey],
            words: ["arc", "spaces", "name", "title", "heading", "header", "label"],
            advanced: true,
            within: "spaces.extras"
        ),
        .init(
            id: "spaces.wrap",
            group: "spaces",
            icon: "arrow.triangle.2.circlepath",
            title: "Wrap spaces at the ends",
            detail: "Past the last space comes the first, and before the first the last",
            more: "A swipe, the mouse wheel over the tabs, Next Space and Previous Space, and the mouse's back and forward buttons go round rather than stopping for the New Space card. New Space… in the menu still makes one. With only one space, past it still opens that card. Off unless turned on.",
            keys: [Preferences.wrapSpacesKey],
            words: ["spaces", "wrap", "loop", "cycle", "round", "ends", "circular", "ring"],
            advanced: true,
            within: "spaces.extras"
        ),
        .init(
            id: "spaces.spread",
            group: "spaces",
            icon: "rectangle.split.3x1",
            title: "Every space side by side",
            detail: "A button at the foot that lays every space's tabs out at once",
            more: "Click it again, or a tab in any space, to put them away. A click on a space's name goes to that space.",
            keys: [Preferences.spreadDoorKey],
            words: [
                "spaces",
                "all",
                "overview",
                "expand",
                "side by side",
                "columns",
                "panels",
                "spread",
                "footer",
                "bottom",
            ],
            advanced: true,
            within: "spaces.extras"
        ),
        .init(
            id: "spaces.spreadPages",
            group: "spaces",
            icon: "sidebar.left",
            title: "Search's own pages beside the spaces",
            detail: "Bookmarks, Downloads, Settings, History and Archive in the panels' place",
            more: "⌘, ⇧⌘J, History, Archived Tabs and the bookmarks list come up there too while the spaces are out, rather than in a tab behind them. Spaces brings the panels back.",
            keys: [Preferences.spreadPagesKey],
            words: [
                "spaces",
                "side by side",
                "tray",
                "bookmarks",
                "downloads",
                "settings",
                "history",
                "archive",
                "panel",
                "spread",
            ],
            advanced: true,
            within: "spaces.extras"
        ),
        .init(
            id: "profiles",
            group: "spaces",
            icon: "person.2",
            title: "Profiles",
            detail: "Spaces with their own sign-ins, history and bookmarks",
            more: "In windows of their own, unless Profiles in one window is on. Passwords and settings are shared. Separating extensions takes effect after you restart Search. Existing extensions stay in the first profile. The arrows beside each profile change their order, which the numbered shortcuts follow.",
            words: [
                "profile",
                "accounts",
                "work",
                "personal",
                "reorder",
                "order",
                "shortcuts",
                "rename",
                "delete",
                "remove",
                "manage",
            ],
            kind: .action
        ),
        .init(
            id: "profiles.extensions",
            group: "spaces",
            icon: "puzzlepiece.extension",
            title: "Separate extensions by profile",
            detail: "Each profile has its own extensions and their data after you restart Search",
            more: "Your current extensions stay in your first profile. Add the ones you want in each other profile in Settings › Extensions. Turn this off and restart to share the first profile’s extensions again. The other profiles keep their data.",
            keys: ["profiles.extensions"],
            words: ["profiles", "extensions", "password manager", "work", "personal"],
            parent: "profiles",
            within: "profiles"
        ),
        .init(
            id: "profiles.oneWindow",
            group: "spaces",
            icon: "macwindow",
            title: "Profiles in one window",
            detail: "Every profile's spaces in one window, switched in place",
            more: "Choosing a space of another profile brings that profile's window into this one's place, so each keeps its own sign-ins. Closing it closes them all.",
            keys: ["profiles.oneWindow"],
            words: ["arc", "profiles", "single window", "merge"],
            parent: "profiles",
            advanced: true
        ),
        .init(
            id: "spaces.links",
            group: "spaces",
            icon: "arrow.triangle.branch",
            title: "Send links to a space",
            detail: "Links to sites you choose open in their space, with its sign-ins",
            more: "Links from other apps, and links a page in another space opens in a new tab. A site includes its subdomains. Typed addresses, links followed in their own tab and private tabs stay where they are. Right-click a tab to send its site to the space it is in. Everything else sends links from other apps that no site matches to one space.",
            keys: [SpaceRoutes.key, SpaceRoutes.rulesKey, SpaceRoutes.otherKey],
            words: [
                "arc",
                "air traffic control",
                "route",
                "routing",
                "rules",
                "domain",
                "site",
                "open in space",
                "default space",
                "default profile",
                "everything else",
                "links from other apps",
            ],
            parent: "spaces"
        ),
        .init(
            id: "links.ask",
            group: "spaces",
            icon: "questionmark.square.dashed",
            title: "Ask which space for links from other apps",
            detail: "Choose the space a link from another app opens in, before it loads",
            more: "A small panel lists every space: a number key opens the link in that space, and Return in the marked one. With Send links to a space on, Always saves a rule for its site.",
            keys: ["links.ask", "links.ask.last"],
            words: ["choose space", "which space", "links from other apps", "panel", "ask"],
            advanced: true,
            within: "spaces.extras"
        ),
        .init(
            id: "pins.sameTab",
            group: "spaces",
            icon: "pin",
            title: "Use the same tab across spaces",
            detail: "A pin kept in every space keeps its page in spaces that share sign-ins",
            more: "Open a shared pin in another space in the same window and pick up where you left off without reloading the page.",
            keys: ["pins.sameTab"],
            words: ["shared pins", "video", "playback", "scroll"],
            advanced: true,
            within: "spaces.extras"
        ),
        .init(
            id: "pins.keep",
            group: "pins",
            icon: "pin.circle",
            title: "Pins keep their site",
            detail: "Links elsewhere open over the pin, and ⌘W takes it back home",
            more: "As in Arc and Safari: a link from a pin to another site opens in a peek over it, and a pin closed with ⌘W, or left open when Search quits, comes back at the page it was pinned at. With Links from pinned tabs open in a new tab on, those links open as tabs instead of peeks.",
            keys: ["pins.home", "pins.peek"],
            words: ["pinned tabs", "go home", "reset pin"],
            kind: .note,
            findOnly: true
        ),
        .init(
            id: "pins.list",
            group: "pins",
            icon: "list.bullet.rectangle",
            title: "Pinned rows",
            detail: "Pins as rows under the squares, and Clear over the rest",
            more: "As in Arc: squares for the sites you live in, rows for pages you keep, and a line over the rest with Clear. Right-click a tab to pin it as a row. A row taken away from its page goes back with a click on its icon.",
            keys: ["pins.list"],
            words: ["arc", "pinned", "back to pinned page", "reset pin", "favicon", "go home"],
            parent: "tabs.layout"
        ),
        .init(
            id: "pins.listedTiles",
            group: "pins",
            icon: "square.grid.2x2",
            title: "Listed pins as tiles",
            detail: "The space's own pins as a bare tile grid, as Zen's Essentials",
            more: "Under the squares every space keeps. Off unless turned on: with Pinned rows they stay tall rows. Pin folders and pins inside them stay as rows. Tiles are clear at rest and grey under the pointer or when live.",
            keys: [Preferences.listedPinsTilesKey],
            words: ["zen", "essentials", "tiles", "grid", "bare", "transparent", "listed", "pinned rows", "squares"],
            parent: "pins.list",
            within: "pins.list"
        ),
        .init(
            id: "pins.preview",
            group: "pins",
            icon: "rectangle.on.rectangle",
            title: "Preview pins on hover",
            detail: "Rest the pointer on a pin for a picture of its page and its unread count",
            more: "After a moment, a small card beside the pin shows its page as it is, or as it was left if it's asleep, with its title and, for Gmail and other webmail, how many messages are unread. Nothing is loaded or woken to show it, and a private tab's page is never pictured.",
            keys: ["pins.preview"],
            words: [
                "preview",
                "hover",
                "hover card",
                "glance",
                "peek",
                "thumbnail",
                "pinned",
                "gmail",
                "unread",
                "calendar",
                "arc",
            ],
            kind: .note,
            findOnly: true
        ),
        .init(
            id: "pins.folders",
            group: "pins",
            icon: "folder",
            title: "Folders in pinned rows",
            detail: "Pinned rows in folders, folders in folders, as in Arc",
            more: "Right-click a pinned row and choose New Folder, or drag a row onto a folder. Right-click the folder › Colour… to give it a colour, or None to clear it. A folder folds with a click and holds up to five levels. Bringing Arc over keeps its folders as folders here. New Live Folder… fills one from a site's RSS or Atom feed, kept fresh every half hour.",
            keys: ["pins.folders"],
            words: [
                "arc",
                "folder",
                "folders",
                "nested",
                "subfolder",
                "pinned folder",
                "pinned tabs",
                "organise",
                "organize",
                "live folder",
                "feed",
                "rss",
                "atom",
                "color",
                "colour",
            ],
            kind: .note,
            findOnly: true
        ),
        .init(
            id: "pins.clicks",
            group: "pins",
            icon: "pin",
            title: "Clicks on pins",
            detail: "⌘-click opens a tab, and links from a pin open beside it",
            kind: .wide,
            advanced: true
        ),
        .init(
            id: "pins.folderPeek",
            group: "pins",
            icon: "folder.badge.questionmark",
            title: "Peek into folded folders and groups",
            detail: "Rest the pointer on a folded folder or tab group for a list of its pages",
            more: "After half a second, a small list beside the column shows the pages in the folder itself, not in the folders inside it, the one opened last at the top and any not opened yet after them, in the folder's order. A click opens one and the folder stays folded. Live folders are left out. A folded tab group's heading does the same, listing the group's tabs, below the heading when the tabs are along the top.",
            keys: ["pins.folderPeek"],
            words: [
                "arc",
                "folder",
                "folded",
                "collapsed",
                "peek",
                "preview",
                "hover",
                "list",
                "pinned folder",
                "recent",
                "tab group",
                "group",
            ],
            parent: "pins.list",
            advanced: true
        ),
        .init(
            id: "tabs.preview",
            group: "pins",
            icon: "rectangle.on.rectangle",
            title: "Preview every tab on hover",
            detail: "The card pins show, for any tab in the column too",
            more: "Rest the pointer on a tab's row, its tile in the column of icons or a page in a peek list, and after a moment a small card shows its page as it is, or as it was left if it's asleep, with its title and unread count. Never for the tab in front. Pins show it without this switch.",
            keys: ["tabs.preview"],
            words: ["preview", "hover", "hover card", "glance", "thumbnail", "tab preview", "tab hover", "chrome"],
            advanced: true,
            within: "pins.folderPeek"
        ),
        .init(
            id: "pins.folderKeepsOpen",
            group: "pins",
            icon: "eye",
            title: "Open pins stay under a folded folder",
            detail: "Its pages you have open stay listed under its heading, as in Arc, until ⌘W",
            more: "A folded pin folder keeps listing, under its heading, its own pins that are open, and those Search put to sleep after a while or that you put to sleep. One closed with ⌘W, or not opened since Search started, goes back in, still in the folder. Pins in a folder inside it stay folded away, and live folders are left as they are. Off, only the page you are on shows under a folded folder.",
            keys: ["pins.folderKeepsOpen"],
            words: [
                "arc",
                "folder",
                "folded",
                "collapsed",
                "open",
                "opened",
                "loaded",
                "awake",
                "visible",
                "keep",
                "pinned folder",
                "tabs",
            ],
            advanced: true,
            within: "pins.folderPeek"
        ),
        .init(
            id: "pins.slash",
            group: "pins",
            icon: "slash.circle",
            title: "A slash on a pinned row away from its page",
            detail: "Between its icon and its title, while the pin is somewhere else",
            more: "As in Arc: follow a link in a pinned row, or type another address into it, and the row reads icon, /, then the page you are on, so a pin that has moved is told from one at home. Gone once the pin is back at its page, or once where it is becomes its page. Pinned rows only; the squares are unchanged.",
            keys: ["pins.slash"],
            words: [
                "arc",
                "slash",
                "pinned row",
                "pinned url",
                "away",
                "wandered",
                "navigated",
                "indicator",
                "separator",
            ],
            advanced: true,
            within: "pins.clicks"
        ),
        .init(
            id: "pins.commandNewTab",
            group: "pins",
            icon: "command",
            title: "⌘-click on a pin opens a new tab",
            detail: "Opens a tab at the pin's site, or moves a wandered page to loose tabs",
            more: "As in Arc: ⌘-clicking a pin opens a new tab at its address; on a pin that has wandered from its page, the wandered page is kept in loose tabs and the pin gets a fresh tab at home. Off, ⌘-click adds the pin to your tab selection.",
            keys: ["pins.commandNewTab"],
            words: ["command click", "cmd click", "pinned", "arc", "selection", "multi select"],
            advanced: true,
            within: "pins.clicks"
        ),
        .init(
            id: "pins.linksNewTab",
            group: "pins",
            icon: "arrow.up.forward.square",
            title: "Links from pinned tabs open in a new tab",
            detail: "A link clicked in a pin opens beside the loose tabs, and the pin stays on its page",
            more: "For pins in folders and loose pins alike, and links to the pin's own site as well as to others. A redirect, a form, a jump within the page and the site's own sign-in pages still go in the pin. Off, a link within the site goes in the pin, as in Arc. While on, it takes the place of Pins keep their site's peek.",
            keys: ["pins.linksNewTab"],
            words: ["pinned", "pinned folder", "links", "new tab", "arc", "pin stays", "open links"],
            advanced: true,
            within: "pins.clicks"
        ),
        .init(
            id: "pins.crossDeletes",
            group: "pins",
            icon: "xmark.circle",
            title: "A pinned row's cross deletes the pin",
            detail: "Under the pointer, a cross in place of the minus that puts the pin down",
            more: "As a loose tab's cross closes it: the pin and its page go in one click, as Delete in its menu does, and ⇧⌘T brings the page back as a tab. A pin already put down wears the cross too. Off, the minus puts the pin down and keeps it, as in Arc. Pinned rows only; the squares are unchanged.",
            keys: ["pins.crossDeletes"],
            words: ["remove pin", "delete pin", "unpin", "minus", "cross", "close pin", "pinned row", "arc"],
            advanced: true,
            within: "pins.clicks"
        ),
        .init(
            id: "newtab.floating",
            group: "opening",
            icon: "rectangle.and.text.magnifyingglass",
            title: "New tab in a floating field",
            detail: "⌘T raises the address field over the page, as in Arc",
            more: "Return opens what you typed in a new tab; Escape, ⌘W or a click outside puts it away.",
            keys: ["newtab.floating"],
            words: ["command bar", "cmd t", "spotlight"]
        ),
        .init(
            id: "field.extras",
            group: "opening",
            icon: "character.cursor.ibeam",
            title: "The ⌘T field",
            detail: "In the middle of the window, and finding your open tabs",
            kind: .wide,
            advanced: true
        ),
        .init(
            id: "field.window",
            group: "opening",
            icon: "rectangle.center.inset.filled",
            title: "The field in the middle of the window",
            detail: "Centre the floating field and an empty tab's field on the window",
            more: "Over a page, ⌘T's and ⌘L's field sits higher up, as in Arc and Zen, and the column is dimmed with the page. An empty tab's field keeps its height, and each empty pane in Split View keeps its own field. Off, the field is centred on the page beside the column.",
            keys: ["field.window"],
            words: [
                "command bar",
                "cmd t",
                "cmd l",
                "spotlight",
                "centre",
                "center",
                "position",
                "arc",
                "zen",
            ],
            advanced: true,
            within: "field.extras"
        ),
        .init(
            id: "newtab.high",
            group: "opening",
            icon: "arrow.up.to.line",
            title: "A new tab's field higher up",
            detail: "On an empty tab, the field near the top of the window, not a little above the middle",
            more: "Where the field in the middle of the window puts ⌘L's, so a picture behind new tabs keeps its middle in sight. Off, the field stands a little above the middle, as before.",
            keys: ["newtab.high"],
            words: [
                "new tab",
                "empty tab",
                "field",
                "position",
                "higher",
                "top",
                "y axis",
                "theme",
                "background",
                "picture",
            ],
            advanced: true,
            within: "field.extras"
        ),
        .init(
            id: "newtab.recent",
            group: "opening",
            icon: "clock.arrow.circlepath",
            title: "Recent places in the new tab",
            detail: "Before you type, ⌘T's field lists the last three places you went",
            more: "Open Blank Tab is selected first. Press ↓ for a recent place from History on this Mac. Pages already open are left out, and private tabs offer no recent places.",
            keys: ["newtab.recent"],
            words: ["recent", "history", "suggestions", "cmd t", "last visited"],
            kind: .note,
            findOnly: true
        ),
        .init(
            id: "field.bookmarksAfter",
            group: "opening",
            icon: "list.number",
            title: "Bookmarks after places you've been",
            detail: "In the address field's list, History comes first and your bookmarks follow",
            more: "Typing in ⌘T's or ⌘L's field lists your bookmarks first, then where you have been. With this on, the place you most likely mean from History comes first, and a bookmark that matches comes right after it. A page that is both still shows once, as the bookmark.",
            keys: ["field.bookmarksAfter"],
            words: [
                "bookmarks",
                "history",
                "order",
                "suggestions",
                "cmd t",
                "cmd l",
                "first",
                "top",
                "list",
                "address",
            ],
            advanced: true,
            within: "field.extras"
        ),
        .init(
            id: "newtab.arc",
            group: "opening",
            icon: "rectangle.stack",
            title: "⌘T finds your open tabs",
            detail: "As you type, an open tab or a pin that matches is picked, and Return goes to it",
            more: "As you type, an open tab that matches is picked, else a pin, else the place from history the field completes to, so Return switches to a page you have instead of opening it again. ↑ lets go of the tab, and Return opens what you typed.",
            keys: ["newtab.arc"],
            words: ["arc", "open tabs", "switch tab", "pins", "cmd t", "tab search"],
            advanced: true,
            within: "field.extras"
        ),
        .init(
            id: "commandbar",
            group: "opening",
            icon: "chevron.right.square",
            title: "Address bar commands",
            detail: "\"settings\" or \"new tab\" alone in the address field goes there",
            more: "Part of a name, like \"down\" or \"dwn\", shows the command lower in the list, with every menu command and Settings page whose name has the words typed, as Arc's Command Bar.",
            keys: ["commandbar"],
            words: ["commands", "command palette"],
            kind: .note,
            findOnly: true
        ),
        .init(
            id: "news.note",
            group: "opening",
            icon: "sparkles",
            title: "Show a note after updates",
            detail: "A short card the first time a new version opens",
            keys: [Preferences.updateNoteKey],
            words: [
                "update",
                "updates",
                "what's new",
                "whats new",
                "popup",
                "pop-up",
                "card",
                "release notes",
                "after update",
            ]
        ),
        .init(
            id: "start.fresh",
            group: "opening",
            icon: "sunrise",
            title: "When Search opens",
            detail: "On a New Tab page, pins, groups and named tabs still come back; last time's others don't",
            keys: [Preferences.freshKey],
            words: [
                "restore",
                "session",
                "startup",
                "fresh window",
                "continue where you left off",
                "new tab page",
            ]
        ),

        // Spaces › Shared sign-ins: a line in the Spaces row, opening the
        // Sign-Ins page (SharedSignInsSettings), which has no rail row.
        .init(
            id: "signins.manage",
            group: "spaces",
            icon: "person.badge.key",
            title: "Shared sign-ins",
            detail: "Choose which sites' sign-ins follow every space",
            more: "A list of the sites with cookies, and a switch for each: on, its sign-in is kept in step with every space; off, it stays in the space it was signed in. Signing out in one space signs out of that site in all of them. Only cookies follow: storage such as localStorage stays in each space, so a site that keeps its sign-in there won't be shared. Private tabs never share.",
            words: [
                "sign in",
                "sign-in",
                "signins",
                "cookies",
                "share",
                "sharing",
                "spaces",
                "github",
                "google",
                "session",
                "login",
            ],
            within: "spaces"
        ),

        // Passwords
        .init(
            id: "passwords.open",
            group: "passwords",
            icon: "key.viewfinder",
            title: "Your passwords",
            detail: "Kept safe on your Mac, shown with Touch ID",
            words: ["keychain"]
        ),
        .init(
            id: "passwords.save",
            group: "passwords",
            icon: "square.and.arrow.down",
            title: "Offer to save passwords",
            detail: "Asked once per site, never again for a site you refuse",
            keys: ["passwords.save"],
            words: ["save password"]
        ),
        .init(
            id: "passwords.fill",
            group: "passwords",
            icon: "rectangle.and.pencil.and.ellipsis",
            title: "Fill in sign-ins",
            detail: "Click a sign-in box and your accounts for the site hang from it",
            keys: ["passwords.fill"],
            words: ["autofill", "login"]
        ),
        .init(
            id: "passwords.fill.prove",
            group: "passwords",
            icon: "touchid",
            title: "Ask for Touch ID before filling",
            detail: "Or your Mac's password, before a saved password goes into a page",
            more: "Once you've said yes, Search doesn't ask again for a minute, until your Mac sleeps or locks. Apple Passwords and extensions ask in their own way.",
            keys: ["passwords.fill.prove"],
            words: [
                "touch id",
                "authenticate",
                "autofill",
                "lock",
                "biometric",
                "fingerprint",
                "password",
                "secure",
            ],
            parent: "passwords.fill"
        ),
        .init(
            id: "passwords.messages",
            group: "passwords",
            icon: "message",
            title: "Offer codes from Messages",
            detail: "Choose a code suggested by macOS to fill a verification field",
            more: "In regular tabs on HTTPS sites. Search doesn’t read your conversations. For SMS, the text must arrive in Messages on this Mac.",
            keys: ["passwords.messages"],
            words: ["iMessage", "SMS", "OTP", "2FA", "autofill", "verification code"],
            within: "passwords.fill"
        ),
        .init(
            id: "passkeys",
            group: "passwords",
            icon: "person.badge.key",
            title: "Offer passkeys",
            detail: "Sign in with Touch ID, on sites that offer passkeys",
            keys: ["passkeys"],
            words: ["webauthn", "touch id"]
        ),
        .init(
            id: "passwords.apple",
            group: "apple",
            icon: "applelogo",
            title: "Passwords from Apple's Passwords app",
            detail: "Accounts and verification codes appear when Fill in sign-ins is on",
            more: "Unofficial. Search talks to the helper Apple made for its Chrome extension, as that extension. Never in private tabs.",
            keys: ["passwords.apple"],
            words: ["icloud keychain", "apple"]
        ),
        .init(
            id: "passwords.generate",
            group: "apple",
            icon: "key.fill",
            title: "Suggest strong passwords",
            detail: "Offer a password from macOS when signing up or changing a password on HTTPS sites",
            more: "Connect Apple Passwords and enable filling, save offers and saving to Apple Passwords first.",
            keys: ["passwords.generate"],
            words: ["generate password", "sign up", "icloud keychain"],
            within: "passwords.apple"
        ),
        .init(
            id: "passwords.apple.keep",
            group: "apple",
            icon: "timer",
            title: "Stay connected after Search quits",
            detail: "No new code when Search opens again or updates, until you disconnect",
            more: "A small process of Search's own keeps Apple's helper running while Search is closed, and only Search can reach it. Disconnect or turning Apple Passwords off ends it. A restart of the Mac asks for the code again.",
            keys: ["passwords.apple.keep"],
            words: [
                "apple passwords",
                "code",
                "pairing",
                "relaunch",
                "restart",
                "keep",
            ],
            within: "passwords.apple"
        ),
        .init(
            id: "passwords.apple.save",
            group: "apple",
            icon: "square.and.arrow.down",
            title: "Save passwords to Apple Passwords",
            detail: "Offer to save or update accounts on HTTPS sites when connected",
            more: "With Offer to save passwords on, Search asks before saving a new account or updating a matching password.",
            keys: ["passwords.apple.save"],
            words: ["save password", "icloud keychain", "destination"],
            within: "passwords.apple"
        ),
        .init(
            id: "contacts.fill",
            group: "forms",
            icon: "person.crop.rectangle",
            title: "Fill in your contact details",
            detail: "Your details from Contacts, offered under name, email, phone and address boxes",
            more: "A click fills the rest of the form's empty boxes too. Only your own card is read, and macOS asks first.",
            keys: ["contacts.fill"],
            words: ["autofill", "address", "email", "phone", "name", "contacts", "me card"]
        ),
        .init(
            id: "cards.fill",
            group: "forms",
            icon: "creditcard",
            title: "Cards and addresses saved in Search",
            detail: "Under a checkout's card and address boxes, after Touch ID",
            more: "Cards stay in this Mac's keychain, never synced, and their security code is never kept. Each fill asks for Touch ID or your Mac's password (a yes lasts a minute for that site). Only the card's own boxes get it, on the page or a known payment service's frame such as Stripe's. Never in private tabs. After a payment, Search offers to save the card you typed.",
            keys: ["cards.fill"],
            words: [
                "credit card",
                "debit card",
                "payment",
                "checkout",
                "autofill",
                "wallet",
                "visa",
                "mastercard",
                "address",
                "shipping",
                "billing",
            ],
            within: "contacts.fill"
        ),

        // Privacy
        .init(
            id: "shield",
            group: "blocking",
            icon: "shield.lefthalf.filled",
            title: "Block ads and trackers",
            detail: "Stops companies that only track you, and YouTube's ads",
            more: "On YouTube, the ads announced in the player's own data are taken out before the video starts. Turn it off for a site and its subdomains in Sites it's off for, or use the site card. You can also add your own filters here.",
            keys: ["shield", "shield.custom"],
            words: [
                "adblock",
                "ad blocker",
                "ads",
                "youtube",
                "allowlist",
                "whitelist",
                "filters",
                "easylist",
                "ublock",
            ]
        ),
        .init(
            id: "sites.keep",
            group: "blocking",
            icon: "eye.slash",
            title: "Stop trackers following you between sites",
            detail: "Off unless turned on, as in Chrome. Private tabs keep it on",
            more: "On, as in Safari, a site you mostly reach from a tracker's link (YouTube from Google, GitHub from a sign-in button) can lose its saved preferences, and in time its sign-in, after a week of browsing without a click or typing on it. Off, sites you rarely open keep their sign-ins, and trackers inside other sites can follow you across them again, as in Chrome.",
            keys: ["sites.keep"],
            words: [
                "itp",
                "cookies",
                "tracking",
                "cross-site",
                "intelligent tracking prevention",
            ]
        ),
        .init(
            id: "privacy.clickIDs",
            group: "blocking",
            icon: "scissors",
            title: "Remove click trackers from links",
            detail: "Takes tracking codes (gclid, fbclid) out of links. Private tabs always",
            more: "The IDs an ad network adds to a link so the site can tell whose click it was. Campaign tags (utm_) stay, as in Safari.",
            keys: ["privacy.clickIDs"],
            words: [
                "gclid",
                "fbclid",
                "click id",
                "link tracking",
                "tracking parameters",
            ]
        ),
        .init(
            id: "privacy.gpc",
            group: "blocking",
            icon: "hand.raised",
            title: "Tell sites not to sell or share your data",
            detail: "Sends a signal asking sites not to sell your data. Private tabs always",
            more: "Sends Sec-GPC: 1, which some laws make a site honour.",
            keys: ["privacy.gpc"],
            words: ["gpc", "do not sell", "do not track", "dnt", "global privacy control"]
        ),
        .init(
            id: "privacy.httpsFirst",
            group: "blocking",
            icon: "lock",
            title: "Try HTTPS first, and notice Wi-Fi sign-ins",
            detail: "Loads the secure version of a page when the site has one",
            more: "HTTPS first: where a site hasn't HTTPS, the page loads as asked. Local addresses (localhost, .test, .local, IP addresses) are left as they are. Wi-Fi sign-in: with it on, Search checks (one request to captive.apple.com over http, one to 8.8.8.8 over https) only when the network changes or a page fails to load, then shows a bar offering the login page. Off, nothing runs.",
            keys: ["privacy.httpsFirst", "network.captivePortal"],
            words: [
                "https",
                "https only",
                "https first",
                "secure",
                "upgrade",
                "http",
                "wifi",
                "wi-fi",
                "captive",
                "portal",
                "login",
                "sign in",
                "hotspot",
                "gateway",
            ]
        ),
        .init(
            id: "notifications.ask",
            group: "permissions",
            icon: "bell.badge",
            title: "Let sites ask to send notifications",
            detail: "Only a site you allow reaches your Mac's notifications",
            keys: ["notifications.ask"],
            words: ["notifications", "alerts", "push"]
        ),
        .init(
            id: "privacy.forget",
            group: "permissions",
            icon: "arrow.uturn.backward.circle",
            title: "Camera, microphone, location and notifications",
            detail: "What each site was allowed or refused",
            words: ["permissions", "camera", "microphone", "location", "reset"]
        ),
        .init(
            id: "clear.history",
            group: "clear",
            icon: "clock.arrow.circlepath",
            title: "History",
            detail: "Every address you have been to",
            more: "Export… saves every page, its title and when you last saw it, as a history file (.json) — the shape Safari's export holds, which Bring Things Over › File… reads back. One file per profile. Clear… chooses how far back to forget. Also in File › Export History….",
            words: ["clear history", "export", "save", "backup", "json", "download", "archive"]
        ),
        .init(
            id: "clear.cookies",
            group: "clear",
            icon: "person.crop.circle.badge.xmark",
            title: "Cookies and sign-ins",
            detail: "Signs you out of every site",
            words: ["cookies", "sign out"]
        ),
        .init(
            id: "clear.cache",
            group: "clear",
            icon: "internaldrive",
            title: "Cache",
            detail: "Only the saved copies of pages' pictures and files",
            words: [
                "clear cache",
                "empty caches",
                "cache storage",
            ]
        ),

        // Keyboard & Mouse
        // Drawn with the shortcut list; also reachable from Find a setting.
        .init(
            id: "keys.singleNavigation",
            group: "shortcuts",
            icon: "keyboard",
            title: "Single-key navigation",
            detail: "Use J, K, D, V, Space, or / when a page doesn't use the key",
            more: "Text fields, forms, and a page's own shortcuts keep their keys.",
            keys: ["keys.singleNavigation"],
            words: ["single key", "keyboard shortcuts"],
            findOnly: true
        ),
        .init(
            id: "links.peek",
            group: "mouse",
            icon: "eye",
            title: "Peek at a link",
            detail: "Its page opens in a panel over the one you're reading",
            more: "Escape puts it away; the other button keeps it as a tab.",
            keys: ["links.peek", "links.peekClick"],
            words: ["preview", "shift click", "middle click", "peek"]
        ),
        .init(
            id: "peek.split",
            group: "mouse",
            icon: "rectangle.split.2x1",
            title: "Peek and Split View",
            detail: "Peek stays with its tab, ⌥-click splits, split controls, a tab dropped on a tab",
            kind: .wide,
            advanced: true
        ),
        .init(
            id: "links.peek.stays",
            group: "mouse",
            icon: "eye.slash",
            title: "Peek stays with its tab",
            detail: "Another tab hides it, with its video and sound paused, and coming back shows it",
            keys: ["links.peek.stays"],
            words: ["peek", "keep peek", "switch tabs"],
            advanced: true,
            within: "peek.split"
        ),
        .init(
            id: "links.peek.mission",
            group: "mouse",
            icon: "rectangle.3.group",
            title: "Mission Control for peeks",
            detail: "A button beside a peek lays every peek in the window out as cards",
            keys: ["links.peek.mission"],
            words: [
                "mission control",
                "overview",
                "grid",
                "all peeks",
                "every peek",
                "pictures",
                "cards",
            ],
            advanced: true,
            within: "peek.split"
        ),
        .init(
            id: "links.optionSplit",
            group: "mouse",
            icon: "rectangle.split.2x1",
            title: "⌥-click a link opens it in Split View",
            detail: "Its page beside the one you're reading, as Open Link in Split View",
            more: "Off, ⌥-click follows the link as a click does. In Safari it downloads the link instead.",
            keys: ["links.optionSplit"],
            words: [
                "option click",
                "alt click",
                "split",
                "side by side",
                "link",
                "open beside",
            ],
            advanced: true,
            within: "peek.split"
        ),
        .init(
            id: "split.controls",
            group: "mouse",
            icon: "rectangle.split.2x1",
            title: "Controls over a page in Split View",
            detail: "Under the pointer: move it left or right, take it out of the split, or close it",
            more: "The same as the divider's right-click menu and the Tabs menu, closer to hand.",
            keys: ["split.controls"],
            words: [
                "split",
                "side by side",
                "move page",
                "swap",
                "close page",
                "separate",
                "buttons",
                "controls",
            ],
            advanced: true,
            within: "peek.split"
        ),
        .init(
            id: "tabs.dropOnto",
            group: "mouse",
            icon: "rectangle.split.2x1",
            title: "Drop a tab onto another to split them",
            detail: "Held over the middle of a tab in the column, letting go puts the two in Split View",
            more: "The half the pointer is on is the half the carried tab takes. Off, a tab carried down the column only moves to a new place.",
            keys: ["tabs.dropOnto"],
            words: [
                "drag",
                "drop",
                "split",
                "side by side",
                "merge",
                "combine",
                "column",
                "sidebar",
            ],
            advanced: true,
            within: "peek.split"
        ),
        .init(
            id: "tabs.splitRow",
            group: "mouse",
            icon: "rectangle.split.2x1.fill",
            title: "Splits side by side in the column",
            detail: "A split is one line, its pages each half of it, rather than a line for each",
            keys: ["tabs.splitRow"],
            words: [
                "split",
                "side by side",
                "half",
                "50/50",
                "one line",
                "column",
                "sidebar",
            ],
            parent: "tabs.dropOnto",
            advanced: true,
            within: "peek.split"
        ),
        .init(
            id: "mouse.habits",
            group: "mouse",
            icon: "computermouse",
            title: "Mouse and key habits",
            detail: "Backspace goes back, swipe taps, middle-button scrolling, a smooth wheel, menu extras",
            kind: .wide,
            advanced: true
        ),
        .init(
            id: "keys.backspaceBack",
            group: "mouse",
            icon: "delete.left",
            title: "Backspace goes back",
            detail: "⌫ goes back a page and ⇧⌫ forward, as older browsers did",
            more: "Only when you aren't typing in a field or editable text, and with no other key held. Off, as in Safari: ⌘[ goes back.",
            keys: ["keys.backspaceBack"],
            words: [
                "backspace",
                "delete key",
                "back",
                "previous page",
                "go back",
                "history",
                "keyboard",
            ],
            advanced: true,
            within: "mouse.habits"
        ),
        .init(
            id: "keys.tabLinks",
            group: "mouse",
            icon: "arrow.right.to.line",
            title: "Tab highlights each item on a page",
            detail: "Tab goes to every link too, not only to fields and buttons, as in Safari",
            more: "Off, as in Safari: ⌥Tab goes to each item meanwhile, and with this on it skips the links instead. Buttons and other controls also follow the Mac's System Settings › Keyboard › Keyboard navigation.",
            keys: ["keys.tabLinks"],
            words: [
                "tab",
                "tab key",
                "keyboard navigation",
                "focus",
                "links",
                "highlight",
                "accessibility",
                "full keyboard access",
                "safari",
                "keyboard",
            ],
            advanced: true,
            within: "mouse.habits"
        ),
        .init(
            id: "keys.escapeStops",
            group: "mouse",
            icon: "escape",
            title: "Escape stops a page that is loading",
            detail: "As the ✕ in place of reload does, or ⌘.",
            more: "Only once nothing else is up for Escape to put away: the address field, find, a peek or a panel go first. A page that has finished loading keeps Escape for itself.",
            keys: ["keys.escapeStops"],
            words: [
                "escape",
                "esc",
                "stop",
                "stop loading",
                "cancel",
                "loading",
                "safari",
                "keyboard",
            ],
            advanced: true,
            within: "mouse.habits"
        ),
        .init(
            id: "media.keepKeys",
            group: "mouse",
            icon: "playpause",
            title: "Keep media keys on a paused tab",
            detail: "The play key and AirPods stay on the tab you paused instead of handing back after 10 s",
            more: "Off, Search hands the media keys back ten seconds after a pause in the background so another music app can take them. Turn this on if you listen in Search and pressing play would otherwise open Apple Music.",
            keys: ["media.keepKeys"],
            words: [
                "media keys",
                "play",
                "pause",
                "airpods",
                "now playing",
                "apple music",
                "youtube music",
                "spotify",
                "audio",
            ],
            advanced: true,
            within: "mouse.habits"
        ),
        .init(
            id: "swipe.taps",
            group: "mouse",
            icon: "hand.tap",
            title: "Trackpad taps on back and forward swipes",
            detail: "A tap when a swipe is far enough to go, a lighter one when it steps back",
            more: "Off, swiping back and forward works the same, without a tap from the trackpad.",
            keys: ["swipe.taps"],
            words: [
                "haptic",
                "haptics",
                "force touch",
                "tap",
                "click",
                "vibration",
                "feedback",
                "trackpad",
                "swipe",
                "gesture",
                "back",
                "forward",
            ],
            advanced: true,
            within: "mouse.habits"
        ),
        .init(
            id: "autoscroll",
            group: "mouse",
            icon: "arrow.up.and.down.circle",
            title: "Scroll with the middle button",
            detail: "Click the wheel, then move the mouse to scroll, as on Windows",
            keys: ["autoscroll"],
            words: ["middle click", "autoscroll", "wheel"],
            advanced: true,
            within: "mouse.habits"
        ),
        .init(
            id: "wheel.smooth",
            group: "mouse",
            icon: "computermouse",
            title: "Smooth scrolling with a mouse wheel",
            detail: "Each notch of the wheel glides over a few frames, as in Chrome, instead of jumping",
            more: "A trackpad, and a mouse that scrolls smoothly on its own, are left as they are. With ⌘, ⌃ or ⌥ held a notch goes to the page as it comes, for zooming.",
            keys: ["wheel.smooth"],
            words: [
                "smooth scrolling",
                "mouse wheel",
                "notch",
                "logitech",
                "jumpy",
                "choppy",
                "chrome",
            ],
            advanced: true,
            within: "mouse.habits"
        ),
        .init(
            id: "wheel.zoom",
            group: "mouse",
            icon: "plus.magnifyingglass",
            title: "Zoom with ⌘ and the mouse wheel",
            detail: "Each notch with ⌘ held zooms the page in or out, as ⌘+ and ⌘− do",
            more: "A trackpad pinches to zoom and is left as it is. Off, ⌘ and the wheel go to the page, which maps and design tools use themselves.",
            keys: ["wheel.zoom"],
            words: [
                "zoom",
                "scroll",
                "mouse wheel",
                "command",
                "ctrl",
                "bigger",
                "smaller",
                "firefox",
            ],
            advanced: true,
            within: "mouse.habits"
        ),
        .init(
            id: "bookmarks.fromMenu",
            group: "mouse",
            icon: "contextualmenu.and.cursorarrow",
            title: "In the right-click menu",
            detail: "Bookmark, go to a selected address or open a link, tab or bookmark in another browser",
            more: "Bookmark adds the page you right-clicked (⇧⌘B) or lets you edit its bookmark. Go to opens an address in selected text in a new tab. Open in another browser sends just the web address to the browser you pick. Private tabs never offer it.",
            keys: ["bookmarks.fromMenu", "menu.goToSelection", "menu.otherBrowsers"],
            words: [
                "open in another browser",
                "safari",
                "chrome",
                "firefox",
                "add bookmark",
                "favorite",
                "context menu",
                "contextual menu",
                "right click",
                "save page",
                "tab menu",
                "go to",
                "open address",
                "selected text",
                "selection",
                "url",
                "domain",
            ],
            kind: .wide,
            advanced: true,
            within: "mouse.habits"
        ),
        .init(
            id: "swipe.history",
            group: "mouse",
            icon: "hand.draw",
            title: "Hold a swipe to pick from history",
            detail: "Keep your fingers down after a swipe back to pick a page",
            more: "Swipe back or forward and keep your fingers down: the pages that way appear, and moving up or down picks one.",
            keys: ["swipe.history"],
            words: ["gesture", "trackpad", "back"],
            kind: .note,
            findOnly: true
        ),
        .init(
            id: "launcher.on",
            group: "anywhere",
            icon: "rectangle.and.text.magnifyingglass",
            title: "Open the address field from any app",
            detail: "A key of your own raises it over the app you're in, as Spotlight does",
            more: "Return opens what you typed in a new tab of Search's window in front, or goes to the tab that already has it, and brings Search forward. Escape, a click outside or the key again puts it away and leaves you where you were. With a window of Search's in front, the key is left to the page: ⌘L is the field there.",
            keys: ["launcher.on", "launcher.key"],
            words: [
                "spotlight",
                "launcher",
                "global",
                "hotkey",
                "shortcut",
                "quick search",
                "raycast",
                "alfred",
                "anywhere",
            ]
        ),
        .init(
            id: "launcher.key",
            group: "anywhere",
            icon: "keyboard",
            title: "Key",
            detail: "Press it in any app to bring the address field up",
            keys: ["launcher.key"],
            words: ["hotkey", "global shortcut", "shift command space"],
            parent: "launcher.on"
        ),
        .init(
            id: "launcher.inSearch",
            group: "anywhere",
            icon: "macwindow.on.rectangle",
            title: "Also with Search in front",
            detail: "Your key brings the same field up over Search's window too",
            more: "One key for the address field everywhere. Off, with a window of Search's in front the key is the page's, and ⌘L is the field there.",
            keys: ["launcher.inSearch"],
            words: [
                "hotkey",
                "global shortcut",
                "search focused",
                "in front",
                "everywhere",
                "launcher",
                "spotlight",
            ],
            within: "launcher.on"
        ),
        .init(
            id: "launcher.little",
            group: "anywhere",
            icon: "macwindow",
            title: "Open in a small window",
            detail: "Return opens the page in a small window over the app you're in, not in Search's window",
            more: "As links from other apps can (Settings › Browsing › Links): a small window with the page and Open in Search, to read and close or to keep, off to the right of the screen. A page already open in a tab, picked from the list, still goes to its tab. With this on, the key brings the field up in Search too.",
            keys: ["launcher.little"],
            words: [
                "little arc",
                "little window",
                "small window",
                "quick look",
                "option command n",
            ],
            parent: "launcher.on",
            within: "launcher.on"
        ),

        // About
        .init(
            id: "updates.version",
            group: "updates",
            icon: "arrow.down.app",
            title: "Updates",
            detail: "Checked every hour on its own",
            words: ["version", "update"]
        ),
        .init(
            id: "updates.auto",
            group: "updates",
            icon: "arrow.triangle.2.circlepath",
            title: "Install updates on its own",
            detail: "Off, Search tells you and waits for Install",
            keys: [Updater.installKey],
            words: ["automatic updates"]
        ),
        .init(
            id: "updates.notice",
            group: "updates",
            icon: "arrow.down.circle",
            title: "Show when an update is ready",
            detail: "\"Update ready\" and Restart at the foot of the column, or a pill by the tabs",
            more: "Only while a new version is waiting. Its × or right-click › Hide puts it away until the next version; Restart is also in the Search menu.",
            keys: [UpdateNotice.key],
            words: ["update ready", "restart to update", "update notice", "new version"],
            kind: .note,
            findOnly: true
        ),
        .init(
            id: "about.feedback",
            group: "updates",
            icon: "envelope",
            title: "Found something wrong?",
            detail: "Opens a draft with the version already in it",
            words: [
                "bug",
                "feedback",
                "report",
            ]
        ),
        .init(
            id: "about.notes",
            group: "updates",
            icon: "sparkles",
            title: "What's new",
            detail: "Every version's notes, newest first",
            words: [
                "release notes",
                "changelog",
            ]
        ),
        // An email field each, never sent without a press (OptIn.swift).
        // Only booleans are kept, never the address.
        .init(
            id: "news.updates",
            group: "news",
            icon: "envelope",
            title: "News by email",
            detail: "Rare emails: useful new features and big updates, nothing else",
            more: "Your email goes to searchbrowser.app with the word app-settings and which Mac download this is, and through Resend, our email service. Every email has a link to stop them. This Mac remembers only that you joined, never the address.",
            keys: [OptIn.joinedKey],
            words: ["newsletter", "email", "mailing list", "subscribe", "news", "updates by email"],
            kind: .wide
        ),
        .init(
            id: "news.iphone",
            group: "news",
            icon: "iphone",
            title: "Search for iPhone beta",
            detail: "Ask for the iPhone beta, sent to your email",
            more: "Your email goes to searchbrowser.app with the word app-settings, for your beta access and now and then news about the beta. Every email has a link to stop them. This Mac remembers only that you asked, never the address.",
            keys: [OptIn.betaKey],
            words: ["iphone", "ios", "beta", "testflight", "mobile", "phone", "email"],
            kind: .wide
        ),
        .init(
            id: "devtools",
            group: "developer",
            icon: "hammer",
            title: "Developer Tools",
            detail: "Optional extra tools for web developers: Lite, or Full like Chrome's",
            more: "Web Inspector stays in View › Web Inspector; Developer Tools Full takes ⌥⌘I, ⌥⌘J and ⌥⌘C while it is the one View › Developer uses, or Settings can give those keys and Inspect Element to Web Inspector instead, switching at once with no restart. The same choice is in View › Inspect with, for switching on the go without opening Settings. Each package is downloaded only when you ask, checked against Office Commun's signature before every use, and loaded only when you first open one of its tools. Their scripts run in a world of their own, only on a tab you open them on. Remove deletes every file of it.",
            keys: ["devtools.primary", "devtools.webInspector"],
            words: [
                "devtools",
                "developer tools",
                "lighthouse",
                "audit",
                "accessibility",
                "seo",
                "performance",
                "recorder",
                "device toolbar",
                "responsive",
                "emulation",
                "sensors",
                "geolocation",
                "mobile",
                "chrome devtools",
                "web inspector",
                "switch",
                "elements",
                "styles",
                "console",
                "network",
                "sources",
                "debugger",
                "breakpoints",
                "application",
                "storage",
                "cookies",
                "memory",
                "heap snapshot",
                "coverage",
                "css overview",
                "issues",
            ],
            advanced: true
        ),
        .init(
            id: "developer.local",
            group: "developer",
            icon: "chevron.left.forwardslash.chevron.right",
            title: "Developer Mode for local sites",
            detail: "Pages on your own computer (localhost, .test) show their full address and a tools bar",
            more: "The bar floats over the page's corner: the whole address, Web Inspector, Reload Ignoring Cache, and the cache turned off for the site's reloads. Any site can be put in Developer Mode or taken out of it from its site card or with ⇧⌥⌘I, and is remembered. An https site in Developer Mode can also be let reach servers on this Mac, from its site card. Off, only the sites you turn on show it.",
            keys: [DevMode.localKey, DevMode.sitesKey, DevMode.reachKey],
            words: [
                "developer mode",
                "dev mode",
                "localhost",
                "local",
                "127.0.0.1",
                "dev server",
                "full url",
                "full address",
                "cache",
                "disable cache",
                "hard reload",
                "inspector",
                "devtools",
                "web developer",
            ],
            advanced: true
        ),
        .init(
            id: "bench",
            group: "developer",
            icon: "terminal",
            title: "Let a script drive Search",
            detail: "Lets a program on this Mac control tabs of its own, for testing",
            more: "Its tabs open beside yours with a flask on them. See ./bench.",
            keys: ["bench"],
            words: ["automation", "script", "developer", "socket"],
            advanced: true
        ),
        .init(
            id: "agents",
            group: "developer",
            icon: "cursorarrow.rays",
            title: "Let coding agents use Search",
            detail: "Claude Code or Codex can ask to browse in tabs of its own, while you watch",
            more: "Each time one connects, the window asks you first, unless you ticked “Always allow” for it — offered only for Claude Code's own `claude`, signed by Anthropic; kept 30 days at most and 7 after its last use, never with your tabs, and asked again after you press Stop; forget it here. Nothing is drawn over the page: the tab it works in wears a small dot, and Stop is on the column's foot (or the tab strip) and in File › Stop Agent (⌃⌥⌘.) until it goes. It works in tabs of its own; your tabs it can read only if you tick “Let it see my open tabs”, and never uses. It never sees passwords, card numbers, one-time codes, private tabs, cookies or Settings, and can't download or choose files. It connects through a file on this Mac only, never the network: claude mcp add search -- /path/to/Search/search-mcp.",
            keys: ["agents"],
            words: [
                "agent",
                "ai",
                "claude",
                "claude code",
                "codex",
                "mcp",
                "automation",
                "computer use",
                "developer",
            ]
        ),

        // Moved to a menu, or always on: only the find field says so.
        .init(
            id: "autocorrect",
            group: "pages",
            icon: "textformat.abc.dottedunderline",
            title: "Correct spelling as you type",
            detail: "Now in Edit › Spelling and Grammar, as in Safari",
            keys: ["autocorrect"],
            words: ["autocorrect", "spelling", "spell"],
            findOnly: true
        ),
        .init(
            id: "inlinePredictions",
            group: "pages",
            icon: "text.cursor",
            title: "Show inline predictions",
            detail: "The rest of the word in grey as you type; in Edit › Spelling and Grammar",
            keys: ["inlinePredictions"],
            words: [
                "inline",
                "predictions",
                "predictive text",
                "suggestions",
                "completion",
                "autocomplete",
                "autocorrect",
                "spelling",
            ],
            findOnly: true
        ),
        .init(
            id: "note.split",
            group: "window",
            icon: "rectangle.split.2x1",
            title: "Split View",
            detail: "Always there: ⌥-click a tab, drag a tab onto a page, or press ⌥⌘N",
            keys: ["splitView"],
            words: ["split", "side by side"],
            kind: .note,
            findOnly: true
        ),
        .init(
            id: "note.groups",
            group: "newtabs",
            icon: "folder",
            title: "Tab groups",
            detail: "Always there: right-click a tab › Move to Group › New Group",
            keys: ["tabs.groups"],
            words: ["groups", "folders"],
            kind: .note,
            findOnly: true
        ),
        .init(
            id: "note.panel",
            group: "links",
            icon: "sidebar.right",
            title: "Websites in the side panel",
            detail: "Always there: View › Side Panel, or right-click a tab",
            keys: ["panel.sites"],
            words: ["side panel", "claude", "chatgpt"],
            kind: .note,
            findOnly: true
        ),
        .init(
            id: "note.translate",
            group: "pages",
            icon: "translate",
            title: "Translate pages on this Mac",
            detail: "Always there: right-click a page › Translate Page",
            keys: ["translate.pages"],
            words: ["translate", "language"],
            kind: .note,
            findOnly: true
        ),
        .init(
            id: "extensions.sites",
            group: "extensions",
            icon: "globe",
            title: "Where an extension runs",
            detail: "Each extension's Runs on: all sites, sites you name, or on click",
            more: "Fewer sites means less memory on the rest. Right-click an extension's button to run it on the site you're on.",
            keys: ["extensions.sites"],
            words: ["site access", "sites", "permissions", "host", "on click", "activetab", "memory", "extension"],
            kind: .note,
            findOnly: true
        ),
        .init(
            id: "extensions.safariApps",
            group: "extensions",
            icon: "safari",
            title: "From Safari apps",
            detail: "Off unless you turn it on, at the foot of Settings › Extensions",
            more: "Lists the Safari extensions that came inside apps in Applications, to add as unpacked extensions. Only their JavaScript runs: native messaging and content blockers don't work.",
            keys: [SafariApps.key],
            words: ["safari", "safari extension", "app extension", "appex", "mac app"],
            kind: .note,
            findOnly: true
        ),
        .init(
            id: "note.awake",
            group: "memory",
            icon: "sun.max",
            title: "Keep selected sites awake",
            detail: "Always there: Keep This Site Awake, on the site's card",
            more: "A site kept awake stays loaded: its tabs are not slept or closed by themselves, even when memory is low. While one holds its page, a ring in its icon's colours marks its row in the column, or its pinned square, when Ring kept-awake tabs in their icon's colours is on. Clearing the choice lets it sleep again; closing a tab by hand works either way.",
            keys: ["tabs.keepAwake"],
            words: [
                "awake",
                "sleep",
                "standby",
                "kept awake",
                "ring",
                "pins",
                "pinned",
                "loaded",
                "notifications",
                "google chat",
                "chat",
            ],
            kind: .note,
            findOnly: true
        ),
        .init(
            id: "note.sitesearch",
            group: "search",
            icon: "arrow.right.to.line.compact",
            title: "Search a site from the address field",
            detail: "Always there: type red, then Tab, and search Reddit",
            keys: ["search.sites"],
            words: ["tab to search", "site search"],
            kind: .note,
            findOnly: true
        ),
        .init(
            id: "note.spaceGradient",
            group: "spaces",
            icon: "paintpalette",
            title: "A space's colour or gradient",
            detail: "Always there with Spaces: the space's menu › Colour…, one colour or a gradient",
            keys: ["spaces.gradient"],
            words: ["gradient", "theme", "colour", "color", "tint", "grain", "arc"],
            kind: .note,
            findOnly: true
        ),
        .init(
            id: "note.sharedpins",
            group: "pins",
            icon: "pin",
            title: "Pins in every space",
            detail: "Always there with Spaces: right-click a pin › Keep in Every Space",
            keys: ["pins.shared"],
            words: ["favorites", "shared pins"],
            kind: .note,
            findOnly: true
        ),
        .init(
            id: "note.pinback",
            group: "pins",
            icon: "arrow.uturn.backward",
            title: "A pin's number again goes back",
            detail: "Press a pin's ⌘ number again to go back, unless ⌘1–9 always stay on the tab",
            keys: ["pins.numberBack"],
            words: ["cmd 1", "toggle"],
            kind: .note,
            findOnly: true
        ),
        .init(
            id: "note.switcher",
            group: "mouse",
            icon: "rectangle.stack",
            title: "Keys in the tab switcher",
            detail: "Always there: ⌃W, ⌃R, ⌃M and ⌃O while ⌃Tab is up",
            keys: ["switcher.keys"],
            words: ["ctrl tab", "switcher"],
            kind: .note,
            findOnly: true
        ),
        .init(
            id: "note.links",
            group: "links",
            icon: "link",
            title: "Show where links go",
            detail: "Always there: a link's address at the bottom of the page",
            keys: ["links.show"],
            words: ["status bar", "hover"],
            kind: .note,
            findOnly: true
        ),
        .init(
            id: "note.flick",
            group: "video",
            icon: "hand.raised.fingers.spread",
            title: "Flick the floating video to a corner",
            detail: "Always there: two fingers send it to the corner they point at",
            keys: ["float.flicks"],
            words: ["flick", "corner"],
            kind: .note,
            findOnly: true
        ),
    ] as [SettingsItem]).filter(offered)

    /// Rows for a feature this Mac's WebKit doesn't have aren't listed at
    /// all, on the page or in the find field (see Privacy.swift).
    private static func offered(_ item: SettingsItem) -> Bool {
        switch item.id {
        case "privacy.clickIDs":
            return ClickIDs.possible
        case "privacy.gpc":
            return PrivacySignal.possible
        case "tabs.tidy":
            return TidyTitles.available
        default:
            return true
        }
    }

    static func item(_ id: String) -> SettingsItem? {
        items.first { $0.id == id }
    }

    // MARK: - finding

    /// The rows whose words match what was typed, in the order of the
    /// sections. Every word typed has to be found somewhere in the row; a
    /// single letter, at the start of one of its words (a lone "d" was in
    /// 175 of the rows, every one of them drawn at the first key).
    static func find(_ typed: String) -> [SettingsItem] {
        let words = typed.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else {
            return []
        }
        let bytes = words.map { Array($0.utf8) }
        return sought
            .filter { row in
                zip(words, bytes).allSatisfy { word, bytes in
                    word.count == 1 ? row.starts.contains(word.first!) : Self.holds(row.hay, bytes)
                }
            }
            .map(\.item)
    }

    /// Whether the row's words hold the typed ones, byte for byte: both are
    /// lowercased the same way, and String's own search, Unicode-aware,
    /// cost a millisecond a key over the index.
    private static func holds(_ hay: [UInt8], _ word: [UInt8]) -> Bool {
        hay.withUnsafeBytes { hay in
            word.withUnsafeBytes { word in
                memmem(hay.baseAddress, hay.count, word.baseAddress, word.count) != nil
            }
        }
    }

    /// Each row's words, lowercased, and the letters its words start with,
    /// worked out once and in the order of the sections, rather than again
    /// for every row at every key typed (idea 1333).
    private static let sought: [(item: SettingsItem, hay: [UInt8], starts: Set<Character>)] = {
        let order = SettingsPanel.Page.allCases
        let groupIndex = Dictionary(groups.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
        let pageOf = Dictionary(groups.map { ($0.id, $0.page) }, uniquingKeysWith: { first, _ in first })
        return items
            .map { item -> (item: SettingsItem, hay: String, starts: Set<Character>, rank: (Int, Int)) in
                let page = pageOf[item.group] ?? .general
                // A row under Advanced is found by that word too.
                let hay = ([
                    item.title,
                    item.detail,
                    item.more ?? "",
                    group(item.group)?.title ?? "",
                    page.title,
                    item.advanced ? "advanced" : "",
                ]
                    + item.words + item.keys).joined(separator: " ").lowercased()
                let starts = Set(hay.split { !$0.isLetter && !$0.isNumber }.compactMap(\.first))
                return (item, hay, starts, (order.firstIndex(of: page) ?? 0, groupIndex[item.group] ?? 0))
            }
            // Stable: rows of one group keep the order they are written in.
            .enumerated()
            .sorted {
                ($0.element.rank.0, $0.element.rank.1, $0.offset) < (
                    $1.element.rank.0,
                    $1.element.rank.1,
                    $1.offset
                )
            }
            .map { ($0.element.item, Array($0.element.hay.utf8), $0.element.starts) }
    }()

    /// Whether a dependent row means anything as things are set now. Its
    /// section hides it otherwise; the find field shows it dimmed.
    @MainActor static func applies(_ item: SettingsItem, _ prefs: Preferences) -> Bool {
        // A row of several lines counts while one of them does; a row with
        // a switch of its own and a line under it counts by its own switch.
        if item.within == nil, !item.hasOwnControl, case let lines = lines(of: item.id), !lines.isEmpty {
            return lines.contains { applies($0, prefs) }
        }
        switch item.id {
        // Shown while on whatever the look, so it can always be turned off.
        case "pages.dusk":
            return prefs.look != .light || prefs.darkensPages
        case "inspector.dark":
            return prefs.look != .dark
        case YouTubePiPSkip.key:
            return prefs.floatStyle == .search
        case SpotifyRowStyle.key:
            return prefs.showsSpotifyPlayer && prefs.sidebar && !prefs.sideIcons
        case "sidebar.roomy", "sidebar.player", "sidebar.spotify", "sidebar.doorsUp", "sidebar.foldButton",
             "sidebar.narrowIcons",
             "sidebar.arc":
            return prefs.sidebar && !prefs.sideIcons
        case "sidebar.narrowIcons.helm":
            return prefs.sidebar && !prefs.sideIcons && prefs.narrowsToIcons && !prefs
                .toolbar && prefs.helmDoors > 0
        // Above the page with the address, the doors aren't in the column;
        // one alone never goes down to a row of its own (it would under 116).
        case "sidebar.evenHelm":
            return prefs.sidebar && !prefs.sideIcons && !prefs.toolbar && prefs.helmDoors >= 2
        case "sidebar.roomy.squares":
            return prefs.sidebar && !prefs.sideIcons && prefs.roomyTabs
        case "pins.corner", "pins.size":
            return prefs.sidebar && !prefs.sideIcons
        case "tabs.sleep.selfSaving":
            return prefs.sleepsTabs
        case "downloads.twice":
            return !prefs.asksWhereToSave
        case "downloads.rememberFolder":
            return prefs.asksWhereToSave
        case "sidebar.hides", "sidebar.slides", "layout.cards", "pins.list":
            return prefs.sidebar
        case "extensions.atAddress":
            return prefs.sidebar && !prefs.iconColumn && prefs.addressLine && !prefs.toolbar
        case "layout.cardsFullScreen":
            return prefs.sidebar && prefs.cards
        case "sidebar.floating":
            return prefs.sidebar && !prefs.cards
        case "window.squareFolded":
            return prefs.sidebar
        case "sidebar.icons.crossMiddle":
            return prefs.sidebar && (prefs.sideIcons || prefs.narrowsToIcons)
        case "address.width":
            return prefs.addressLine && !prefs.sidebar
        case "address.place":
            return prefs.addressLine && prefs.sidebar
        case "address.floatingOnCommand", "address.floatingOnClick":
            return prefs.addressLine
        case "tabs.livePages":
            return prefs.mirrorsTabs
        case "tabs.clickKeepsName":
            return prefs.addressLine && !prefs.iconColumn
        // A click that edits nothing, or edits the name, has no card to leave out.
        case "tabs.clickRenames":
            return !prefs.iconColumn
        case "tabs.liquid":
            return LiquidTab.available && !(prefs.sidebar && prefs.sideIcons)
        case "tabs.liquid.pins":
            return LiquidTab.available && prefs.liquidTabs && !(prefs.sidebar && prefs.sideIcons)
        case "window.glass.style":
            return prefs.glass && GlassStyle.liquidAvailable
        case "window.glass.pages":
            return prefs.glass
        // With spaces on they are in the space's Colour…, beside its colour.
        case "window.glass.clear", "window.glass.grain":
            return prefs.glass && !prefs.usesSpaces
        case "pins.folders", "pins.slash", "pins.listedTiles",
             "pins.folderKeepsOpen":
            return prefs.sidebar && prefs.listsPins
        case "pins.folderPeek":
            return prefs.sidebar || prefs.usesTabGroups
        case "tabs.preview":
            return prefs.sidebar
        case "sidebar.foldIcons", "sidebar.foldStays":
            return prefs.sidebar && !prefs.sideHides
        case "sidebar.icons.pills":
            return prefs.sidebar && !prefs.sideHides && prefs.foldsToIcons
        case "bookmarks.side":
            return prefs.sidebar && prefs.bookmarksBar
        // Icons only: on the bar above the page or in the column alike.
        case "bookmarks.iconsOnly":
            return prefs.bookmarksBar
        case "bookmarks.newTabOnly":
            return prefs.bookmarksBar && !prefs.sideBookmarks
        case "passwords.generate":
            if #available(macOS 15.4, *) {
                return prefs.applePasswords && prefs.savesToApplePasswords && prefs.fillsPasswords && prefs
                    .savesPasswords
            }
            return false
        case "passwords.fill.prove":
            return prefs.fillsPasswords
        case "passwords.apple.keep":
            return prefs.applePasswords
        case "passwords.apple.save":
            if #available(macOS 15.4, *) {
                return prefs.applePasswords
            }
            return false
        case "toolbar.left", "tabs.compact":
            return !prefs.sidebar
        case "address.paneToolbars":
            return prefs.toolbar && prefs.splitView
        case "address.panelBeside":
            return prefs.toolbar
        case "address.panelToolbar":
            return prefs.toolbar && prefs.panelToolbarBeside
        case "profiles.extensions":
            if #available(macOS 15.4, *) {
                return Profiles.shared.several
            }
            return false
        case "profiles.oneWindow":
            return Profiles.shared.several
        case "spaces.links", "links.ask", "spaces.buttons", "spaces.spread", "spaces.wrap", "spaces.heading",
             "pins.sameTab",
             "signins.manage":
            return prefs.usesSpaces
        case "spaces.dots", "spaces.plus":
            return prefs.showsSpaceButtons
        case "spaces.spreadPages":
            return prefs.usesSpaces && prefs.spreadDoor
        case "tabs.frontBeside", "tabs.newAfterCurrent":
            return prefs.newTabPlace == .next
        case "newtab.recent", "newtab.arc":
            return prefs.floatingNewTab
        case "mail.default":
            return prefs.webmail != .none
        case "links.peek.stays", "links.peek.mission":
            return prefs.peeksLinks || prefs.pinsPeek
        case "tabs.dropOnto":
            return prefs.sidebar
        case "tabs.splitRow":
            return prefs.sidebar && prefs.splitsOnDrop
        case "launcher.key", "launcher.inSearch":
            return prefs.launcher
        case "pages.capture.copyOnly":
            return prefs.capturesPages
        case "icloud.erase":
            return ICloudSync.shared.on
        case InWindowFullScreen.key:
            return InWindowFullScreen.available
        case "fullscreen.keepsWindow":
            return !prefs.fullScreenInWindow || !InWindowFullScreen.available
        default:
            return true
        }
    }

    /// What a dimmed dependent row says instead of its own line, as things
    /// are set now: Transparency and Grain are dimmed for two reasons, and
    /// with Glass off the space's Colour… has no Glass section to send you to.
    @MainActor static func needs(_ item: SettingsItem, _ prefs: Preferences) -> String {
        // Not a `case … where`: its condition would hold for the last name only.
        if ["window.glass.clear", "window.glass.grain"].contains(item.id), !prefs.glass {
            return "Only with Glass on, in Appearance › Window"
        }
        if item.id == SpotifyRowStyle.key, prefs.sidebar, !prefs.sideIcons, !prefs.showsSpotifyPlayer {
            return "Turn on Spotify in the sidebar"
        }
        return needs(item)
    }

    /// What a dimmed dependent row says instead of its own line.
    static func needs(_ item: SettingsItem) -> String {
        switch item.id {
        case "pages.dusk":
            return "Only while Search isn't set to Light"
        case "inspector.dark":
            return "Only while Search isn't set to Dark"
        case "downloads.rememberFolder":
            return "Turn on Ask where to save each file in General › Downloads"
        case YouTubePiPSkip.key:
            return "Choose Search’s window under Browsing › The floating video"
        case "toolbar.left", "tabs.compact", "address.width", "window.top":
            return "Only with the tabs across the top"
        case "bookmarks.extras":
            return "Only with the bookmarks bar shown"
        case "tabs.click":
            return "Only with titles in the column or tabs across the top"
        case "sidebar.roomy", "sidebar.doorsUp", "sidebar.foldButton", "sidebar.narrowIcons", "sidebar.arc":
            return "Only with titles in the column"
        case "sidebar.narrowIcons.helm":
            return "Only with Narrow to icons on and back, forward or reload beside the tabs"
        case "sidebar.evenHelm":
            return "Only with titles in the column and two or more of back, forward and reload in it"
        case "sidebar.roomy.squares":
            return "Only with Roomier tabs on and titles in the column"
        case "pins.corner", "pins.size":
            return "Only with titles in the column"
        case "extensions.atAddress":
            return "Only with the address in the column"
        case "address.floatingOnCommand", "address.floatingOnClick":
            return "Only with Always show the address bar on"
        case "tabs.livePages":
            return "Only with Same tabs in every window on"
        case "address.paneToolbars":
            return "Only with Split View on and the address bar above the page"
        case "address.panelBeside":
            return "Only with the address bar above the page"
        case "address.panelToolbar":
            return "Only with A toolbar for the page beside the Side Panel on"
        case "tabs.liquid":
            return LiquidTab
                .available ? "Only with titles in the column, or the tabs across the top" : "Liquid Glass needs macOS 26"
        case "window.glass.style":
            return GlassStyle.liquidAvailable ? "Only with Glass on" : "Liquid Glass needs macOS 26"
        case "window.glass.clear", "window.glass.grain":
            return "With spaces on, in the space's menu › Colour…"
        case "sidebar.foldIcons", "sidebar.foldStays":
            return "Only with the column down a side and not hidden until the edge"
        case "sidebar.icons.pills":
            return "Only with ⌘S makes the column icons only on"
        case "layout.cardsFullScreen":
            return "Only with the tabs down a side and The page as a card on"
        case "sidebar.floating":
            return "Only with the tabs down a side and Edge to edge"
        case "icloud.erase":
            return "Only while Sync with iCloud is on"
        case "tabs.clickKeepsName":
            return "Only with the address bar always shown, and titles in the column or tabs across the top"
        case "tabs.clickRenames":
            return "Only with titles in the column or tabs across the top"
        case "profiles.extensions":
            return "Needs macOS 15.4 or later and more than one profile"
        case "profiles.oneWindow":
            return "Only with more than one profile"
        case "spaces.links", "links.ask", "spaces.buttons", "spaces.spread", "spaces.wrap", "spaces.heading",
             "pins.sameTab",
             "signins.manage":
            return "Only with Spaces on"
        case "spaces.dots", "spaces.plus":
            return "Only with One button per space on"
        case "spaces.spreadPages":
            return "Only with Every space side by side on"
        case "sidebar.player", "sidebar.spotify", SpotifyRowStyle.key:
            return "Only with titles in the sidebar"
        case "tabs.frontBeside", "tabs.newAfterCurrent":
            return "Only with New tab position on After current"
        case "newtab.recent", "newtab.arc":
            return "Only with the new tab in a floating field"
        case "mail.default":
            return "Only with a webmail chosen for email links"
        case "links.peek.stays", "links.peek.mission":
            return "Only when links or pins open peeks"
        case "tabs.splitRow":
            return "Only with Drop a tab onto another to split them on"
        case "launcher.key", "launcher.inSearch":
            return "Only with the address field from any app on"
        case "bookmarks.side":
            return "Only with the bookmarks bar shown and the tabs down a side"
        case "pins.folderPeek":
            return "Only with the tabs down a side or tab groups on"
        case "pins.slash", "pins.listedTiles", "pins.folderKeepsOpen":
            return "Only with Pinned rows on"
        case "fullscreen.keepsWindow":
            return "Only when Full screen in this window is off"
        default:
            return "Only with the tabs down a side"
        }
    }
}

// MARK: - merged controls

/// Tabs: across the top, a column down either side, or that column as
/// icons only. Reads and writes `sidebar` and `sidebar.position`, as the
/// two switches did, and `sidebar.icons`. Icons only keeps the side the
/// column was on.
enum TabsLayout: String, CaseIterable, Identifiable {
    case top, left, right, icons
    var id: String {
        rawValue
    }
    var title: String {
        switch self {
        case .top:
            return "Top"
        case .left:
            return "Left"
        case .right:
            return "Right"
        case .icons:
            return "Icons only"
        }
    }
}

/// Sleep tabs: Never, or how soon. `tabs.sleep` and `tabs.sleep.pace`.
enum SleepChoice: String, CaseIterable, Identifiable {
    case never, later, normal, sooner
    var id: String {
        rawValue
    }
    var title: String {
        self == .never ? "Never" : pace!.title
    }
    var pace: SleepPace? {
        SleepPace(rawValue: rawValue)
    }
    var detail: String {
        guard let pace else {
            return "Every tab keeps its page, however long you leave it."
        }
        return pace.detail.replacingOccurrences(of: ".", with: "") + ", a tab rests and wakes when you go back to it."
    }
}

/// Float the video on its own: `float.leave` and `float.away`.
enum FloatOwn: String, CaseIterable, Identifiable {
    case never, tabs, tabsOrApps
    var id: String {
        rawValue
    }
    var title: String {
        switch self {
        case .never:
            return "Never"
        case .tabs:
            return "Switching tabs"
        case .tabsOrApps:
            return "Tabs or apps"
        }
    }
}

/// Auto-play, as Safari's three. `media.sound` and `media.click`.
enum AutoplayChoice: String, CaseIterable, Identifiable {
    case all, muted, never
    var id: String {
        rawValue
    }
    var title: String {
        switch self {
        case .all:
            return "Allow All Auto-Play"
        case .muted:
            return "Stop Media with Sound"
        case .never:
            return "Never Auto-Play"
        }
    }
}

/// Peek at a link: Off, or the click that does it. `links.peek` and
/// `links.peekClick`.
enum PeekChoice: String, CaseIterable, Identifiable {
    case off, shift, optionShift, optionCommand, middle
    var id: String {
        rawValue
    }
    var title: String {
        self == .off ? "Off" : click!.title
    }
    var click: PeekClick? {
        PeekClick(rawValue: rawValue)
    }
}

extension Preferences {
    var tabsLayout: TabsLayout {
        get { !sidebar ? .top : sideIcons ? .icons : (sidePosition == .right ? .right : .left) }
        set {
            switch newValue {
            case .top:
                sidebar = false
            case .icons:
                sideIcons = true
                sidebar = true
            case .left, .right:
                sidePosition = newValue == .right ? .right : .left
                sideIcons = false
                sidebar = true
            }
        }
    }

    var sleepChoice: SleepChoice {
        get { sleepsTabs ? (SleepChoice(rawValue: sleepPace.rawValue) ?? .normal) : .never }
        set {
            if let pace = newValue.pace {
                sleepPace = pace
                sleepsTabs = true
            } else {
                sleepsTabs = false
            }
        }
    }

    /// Away alone (never seen from the switches, but possible) reads as the
    /// nearest choice that includes it.
    var floatOwn: FloatOwn {
        get { floatsAway ? .tabsOrApps : (floatsOnLeave ? .tabs : .never) }
        set {
            floatsOnLeave = newValue != .never
            floatsAway = newValue == .tabsOrApps
        }
    }

    var pinsKeepSite: Bool {
        get { pinsGoHome || pinsPeek }
        set {
            pinsGoHome = newValue
            pinsPeek = newValue
        }
    }

    /// Both on (never from Settings, but possible) reads as Never.
    var autoplay: AutoplayChoice {
        get { waitsForPlay ? .never : (playsSound ? .all : .muted) }
        set {
            waitsForPlay = newValue == .never
            playsSound = newValue == .all
        }
    }

    var peekChoice: PeekChoice {
        get { peeksLinks ? (PeekChoice(rawValue: peekClick.rawValue) ?? .shift) : .off }
        set {
            if let click = newValue.click {
                peekClick = click
                peeksLinks = true
            } else {
                peeksLinks = false
            }
        }
    }

    /// Set Up Like Arc: what it turns on, and what was there before, so
    /// Undo can put it back.
    struct ArcSetup {
        /// The three keys the tabs' layout is made of, so Undo puts back
        /// the side and icons a top layout kept underneath.
        var side: (shown: Bool, icons: Bool, position: SidebarPosition)
        var spaces: Bool
        var rows: Bool
        var keep: (home: Bool, peek: Bool)
        var floating: Bool
        /// Arc's habits, added after 1.0.7: tabs that close themselves,
        /// the video that floats out, swipe back closing a link's tab, and
        /// peek. Kept key by key, so Undo puts back the exact choice.
        var life: TabLife
        var float: (leave: Bool, away: Bool)
        var swipeCloses: Bool
        var peek: (on: Bool, click: PeekClick)
    }

    var arcSnapshot: ArcSetup {
        ArcSetup(
            side: (sidebar, sideIcons, sidePosition),
            spaces: usesSpaces,
            rows: listsPins,
            keep: (pinsGoHome, pinsPeek),
            floating: floatingNewTab,
            life: tabLife,
            float: (floatsOnLeave, floatsAway),
            swipeCloses: swipeBackCloses,
            peek: (peeksLinks, peekClick)
        )
    }

    /// Any duration, float or click someone chose counts: Set Up only
    /// turns on what is off, with Arc's own (12 hours, on leaving a tab,
    /// Shift-click), and leaves a choice already made alone.
    var looksLikeArc: Bool {
        tabsLayout == .left && usesSpaces && listsPins && pinsGoHome && pinsPeek && floatingNewTab
            && tabLife != .never && floatOwn != .never && swipeBackCloses && peeksLinks
    }

    /// Turns Arc's way on and says what changed.
    @discardableResult
    func setUpLikeArc() -> [String] {
        var changed: [String] = []
        if tabsLayout != .left {
            tabsLayout = .left
            changed.append("tabs on the left")
        }
        if !usesSpaces {
            usesSpaces = true
            changed.append("Spaces")
        }
        if !listsPins {
            listsPins = true
            changed.append("pinned rows")
        }
        if !(pinsGoHome && pinsPeek) {
            pinsKeepSite = true
            changed.append("pins keep their site")
        }
        if !floatingNewTab {
            floatingNewTab = true
            changed.append("the floating new tab")
        }
        if tabLife == .never {
            tabLife = .halfDay
            changed.append("tabs close after 12 hours")
        }
        if floatOwn == .never {
            floatOwn = .tabs
            changed.append("the video floats on its own")
        }
        if !swipeBackCloses {
            swipeBackCloses = true
            changed.append("swipe back closes a link's tab")
        }
        if !peeksLinks {
            peekChoice = .shift
            changed.append("Shift-click peeks at a link")
        }
        return changed
    }

    /// Only what differs is written back, so a key Set Up never touched
    /// stays as unwritten as it was.
    func restore(_ before: ArcSetup) {
        if sidePosition != before.side.position {
            sidePosition = before.side.position
        }
        if sideIcons != before.side.icons {
            sideIcons = before.side.icons
        }
        if sidebar != before.side.shown {
            sidebar = before.side.shown
        }
        if usesSpaces != before.spaces {
            usesSpaces = before.spaces
        }
        if listsPins != before.rows {
            listsPins = before.rows
        }
        if pinsGoHome != before.keep.home {
            pinsGoHome = before.keep.home
        }
        if pinsPeek != before.keep.peek {
            pinsPeek = before.keep.peek
        }
        if floatingNewTab != before.floating {
            floatingNewTab = before.floating
        }
        if tabLife != before.life {
            tabLife = before.life
        }
        if floatsOnLeave != before.float.leave {
            floatsOnLeave = before.float.leave
        }
        if floatsAway != before.float.away {
            floatsAway = before.float.away
        }
        if swipeBackCloses != before.swipeCloses {
            swipeBackCloses = before.swipeCloses
        }
        if peekClick != before.peek.click {
            peekClick = before.peek.click
        }
        if peeksLinks != before.peek.on {
            peeksLinks = before.peek.on
        }
    }
}

/// Set Up Like Arc, wherever it is offered (Settings, the welcome, after
/// Arc's spaces are brought over): what was there before it, for one Undo
/// shared by all three.
@MainActor
final class LikeArc: ObservableObject {
    static let shared = LikeArc()
    @Published private(set) var before: Preferences.ArcSetup?

    /// Sets it up, keeps what was there, and says what changed.
    @discardableResult
    func setUp(_ prefs: Preferences) -> [String] {
        let was = prefs.arcSnapshot
        let changed = prefs.setUpLikeArc()
        if !changed.isEmpty {
            before = was
        }
        return changed
    }

    func undo(_ prefs: Preferences) {
        guard let before else {
            return
        }
        prefs.restore(before)
        self.before = nil
    }

    /// Undo is there while it is still set up like Arc: changed by hand
    /// since, there is nothing to undo.
    func undoable(_ prefs: Preferences) -> Bool {
        before != nil && prefs.looksLikeArc
    }

    static func said(_ changed: [String]) -> String {
        changed.isEmpty ? "Already set up like Arc" : "Turned on: " + changed.joined(separator: ", ")
    }
}

// MARK: - for the bench

extension SettingsIndex {
    /// The merged controls as Settings shows them, and the switches whose
    /// defaults changed: what Tests/settings_layout.py reads back.
    @MainActor static func values(_ prefs: Preferences) -> [String: Any] {
        [
            "glyph": prefs.glyph.rawValue,
            "tabs.layout": prefs.tabsLayout.rawValue,
            "tabs.sleep": prefs.sleepChoice.rawValue,
            "float.own": prefs.floatOwn.rawValue,
            "pins.keep": prefs.pinsKeepSite,
            "pins.sameTab": prefs.pinsSameTab,
            "pins.home": prefs.pinsGoHome,
            "pins.peek": prefs.pinsPeek,
            "pins.linksNewTab": prefs.pinLinksOpenTabs,
            "keys.singleNavigation": prefs.singleKeyNavigation,
            "keys.backspaceBack": prefs.backspaceGoesBack,
            "keys.tabLinks": prefs.tabHighlightsLinks,
            "keys.escapeStops": prefs.escapeStopsLoading,
            "media.keepKeys": prefs.keepsMediaKeys,
            "motion.snappySpaces": prefs.snappySpaces,
            "swipe.taps": prefs.swipeTaps,
            "sites.scripts": prefs.userScripts,
            "tabs.newEveryTime": prefs.newTabEveryTime,
            "tabs.newAfterCurrent": prefs.newTabAfterCurrent,
            "tabs.groupCommandLinks": prefs.groupsCommandLinks,
            "links.peek": prefs.peekChoice.rawValue,
            "media.click": prefs.autoplay.rawValue,
            "pages.120": prefs.fastPages.rawValue,
            "swipe.history": prefs.holdsHistory,
            "tabs.address": prefs.showsAddress,
            "tabs.pullRequestStatus": prefs.showsPullRequestStatus,
            "sidebar.icons.pills": prefs.openedIconPills,
            "links.show": prefs.showsLinks,
            "float.flicks": prefs.floatFlicks,
            "arc": prefs.looksLikeArc,
            "profiles.extensions": prefs.profileExtensions,
            "profiles.oneWindow": prefs.profilesInOneWindow,
            "tabs.privateWindow": prefs.privateTabsInSeparateWindow,
            "tabs.newPrivate": prefs.newTabsArePrivate,
            "tabs.mirror": prefs.mirrorsTabs,
            "tabs.livePages": prefs.movesLivePages,
            "sidebar.slides": prefs.slidesColumn,
            "always": [
                "splitView": prefs.splitView,
                "tabs.groups": prefs.usesTabGroups,
                "panel.sites": prefs.sitesInPanel,
                "translate": PageTranslator.enabled,
                "tabs.keepAwake": prefs.keepsSitesAwake,
                "search.sites": prefs.searchesSites,
                "pins.shared": prefs.sharesPins,
                "pins.numberBack": prefs.pinNumberGoesBack,
                "switcher.keys": prefs.switcherKeys,
            ],
        ]
    }

    /// A merged control moved as Settings moves it. False for an id or a
    /// value it doesn't know.
    @MainActor static func apply(_ id: String, _ value: Any, to prefs: Preferences) -> Bool {
        switch id {
        case "tabs.layout":
            guard let layout = (value as? String).flatMap(TabsLayout.init) else {
                return false
            }
            prefs.tabsLayout = layout
        case "tabs.pullRequestStatus":
            guard let on = value as? Bool else {
                return false
            }
            prefs.showsPullRequestStatus = on
        case "sidebar.icons.pills":
            guard let on = value as? Bool else {
                return false
            }
            prefs.openedIconPills = on
        case "tabs.sleep":
            guard let choice = (value as? String).flatMap(SleepChoice.init) else {
                return false
            }
            prefs.sleepChoice = choice
        case YouTubePiPSkip.key:
            guard let on = value as? Bool else {
                return false
            }
            prefs.floatYouTubeSkipAd = on
        case "float.own":
            guard let choice = (value as? String).flatMap(FloatOwn.init) else {
                return false
            }
            prefs.floatOwn = choice
        case "pins.keep":
            guard let on = value as? Bool else {
                return false
            }
            prefs.pinsKeepSite = on
        case "tabs.privateWindow":
            guard let on = value as? Bool else {
                return false
            }
            prefs.privateTabsInSeparateWindow = on
        case "tabs.newPrivate":
            guard let on = value as? Bool else {
                return false
            }
            prefs.newTabsArePrivate = on
        case "tabs.mirror":
            guard let on = value as? Bool else {
                return false
            }
            prefs.mirrorsTabs = on
        case "tabs.livePages":
            guard let on = value as? Bool else {
                return false
            }
            prefs.movesLivePages = on
        case "pins.sameTab":
            guard let on = value as? Bool else {
                return false
            }
            prefs.pinsSameTab = on
        case "pins.folders":
            guard let on = value as? Bool else {
                return false
            }
            prefs.pinFolders = on
        case "pins.linksNewTab":
            guard let on = value as? Bool else {
                return false
            }
            prefs.pinLinksOpenTabs = on
        case "keys.singleNavigation":
            guard let on = value as? Bool else {
                return false
            }
            prefs.singleKeyNavigation = on
        case "keys.backspaceBack":
            guard let on = value as? Bool else {
                return false
            }
            prefs.backspaceGoesBack = on
        case "keys.tabLinks":
            guard let on = value as? Bool else {
                return false
            }
            prefs.tabHighlightsLinks = on
        case "keys.escapeStops":
            guard let on = value as? Bool else {
                return false
            }
            prefs.escapeStopsLoading = on
        case "media.keepKeys":
            guard let on = value as? Bool else {
                return false
            }
            prefs.keepsMediaKeys = on
        case "motion.snappySpaces":
            guard let on = value as? Bool else {
                return false
            }
            prefs.snappySpaces = on
        case "swipe.taps":
            guard let on = value as? Bool else {
                return false
            }
            prefs.swipeTaps = on
        case "sites.scripts":
            guard let on = value as? Bool else {
                return false
            }
            prefs.userScripts = on
        case "tabs.newEveryTime":
            guard let on = value as? Bool else {
                return false
            }
            prefs.newTabEveryTime = on
        case "tabs.newAfterCurrent":
            guard let on = value as? Bool else {
                return false
            }
            prefs.newTabAfterCurrent = on
        case "tabs.groupCommandLinks":
            guard let on = value as? Bool else {
                return false
            }
            prefs.groupsCommandLinks = on
        case "sidebar.slides":
            guard let on = value as? Bool else {
                return false
            }
            prefs.slidesColumn = on
        case "downloads.rememberFolder":
            guard let on = value as? Bool else {
                return false
            }
            prefs.remembersDownloadFolder = on
        case "downloads.icons":
            guard let on = value as? Bool else {
                return false
            }
            prefs.downloadIcons = on
        case "downloads.speed":
            guard let on = value as? Bool else {
                return false
            }
            prefs.showsDownloadSpeed = on
        case "tabs.numberStays":
            guard let on = value as? Bool else {
                return false
            }
            prefs.tabNumberStays = on
        case "field.bookmarksAfter":
            guard let on = value as? Bool else {
                return false
            }
            prefs.bookmarksAfterHistory = on
        case "sidebar.floating":
            guard let on = value as? Bool else {
                return false
            }
            prefs.floatingColumn = on
        case "window.lightsFullScreen":
            guard let on = value as? Bool else {
                return false
            }
            prefs.lightsInFullScreen = on
        case "window.menuBarOver":
            guard let on = value as? Bool else {
                return false
            }
            prefs.menuBarOverPage = on
        case "profiles.extensions":
            guard #available(macOS 15.4, *), let on = value as? Bool else {
                return false
            }
            prefs.profileExtensions = on
        case "profiles.oneWindow":
            guard let on = value as? Bool else {
                return false
            }
            prefs.profilesInOneWindow = on
        case "links.peek":
            guard let choice = (value as? String).flatMap(PeekChoice.init) else {
                return false
            }
            prefs.peekChoice = choice
        case "media.click":
            guard let choice = (value as? String).flatMap(AutoplayChoice.init) else {
                return false
            }
            prefs.autoplay = choice
        case InWindowFullScreen.key:
            guard let on = value as? Bool else {
                return false
            }
            prefs.fullScreenInWindow = on
        case "arc.setup":
            LikeArc.shared.setUp(prefs)
        case "arc.undo":
            LikeArc.shared.undo(prefs)
        default:
            return false
        }
        return true
    }

    static func describe(_ item: SettingsItem) -> [String: Any] {
        [
            "id": item.id,
            "page": item.page.rawValue,
            "group": item.group,
            "groupTitle": group(item.group)?.title ?? "",
            "title": item.title,
            "detail": item.detail,
            "keys": item.keys,
            "findOnly": item.findOnly,
            "note": item.kind == .note,
            "parent": item.parent ?? "",
            "advanced": item.advanced,
            "within": item.within ?? "",
        ]
    }
}
