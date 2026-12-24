import Foundation
import XCTest
import AppKit
import CloudKit
@testable import Search

/// Sync with iCloud (ICloudSync.swift), against SYNC.md in Search-iOS: the
/// JSON both apps read, latest wins, joining merges, no echo, what never
/// goes up. CloudKit itself never runs here: the engine is a stand-in that
/// keeps what would be sent and hands over what iCloud "has", and this Mac
/// is a stand-in too.
@MainActor
final class ICloudSyncTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    // MARK: - stand-ins

    /// Set while a CKSyncEngine delegate callback runs, the way CloudKit
    /// marks one: a task-local, which a Task started inside inherits and a
    /// detached one doesn't.
    enum Callback {
        @TaskLocal static var inside = false
    }

    /// iCloud, as far as one device can tell.
    final class FakeEngine: ICloudEngine {
        weak var sync: ICloudSync?
        /// What iCloud has, handed over on the next fetch.
        var cloud: [(key: String, data: Data, at: Date)] = []
        var saved: [String] = []
        var deleted: [String] = []
        var fetches = 0
        var failing = false
        var erased = false
        var state: ICloudSync.Account = .signedIn
        /// Calls CloudKit would have stopped the app for: awaited from
        /// inside a callback.
        var awaitedInside: [String] = []
        var sends = 0

        private func check(_ name: String) { if Callback.inside { awaitedInside.append(name) } }

        func save(_ keys: [String]) { saved += keys }
        func delete(_ keys: [String]) { deleted += keys }
        func fetch() async throws {
            check("fetch")
            fetches += 1
            if failing { throw URLError(.notConnectedToInternet) }
            let incoming = cloud
            cloud = []
            for record in incoming { sync?.arrived(record.key, data: record.data, at: record.at, fields: nil) }
        }
        func send() async throws { check("send"); sends += 1 }
        func eraseZone() async throws { check("eraseZone"); erased = true }
        var accountAsks = 0
        func account() async -> ICloudSync.Account { check("account"); accountAsks += 1; return state }
        /// Saves the engine still holds, to try again by itself.
        var waiting: Set<String> = []
        func unsent() -> Set<String> { waiting }
        func close() {}
    }

    /// This Mac: one or two spaces, their pins, bookmarks, four settings,
    /// open tabs.
    final class FakeMac: ICloudLocal {
        var deviceName = "Test Mac"
        var tabs: [DeviceTabs.Page] = []
        var spaceList: [Space] = [Space.first()]
        var pinList: [UUID: [PinDef]] = [:]
        var folderList: [UUID: [PinFolder]] = [:]
        var marks: [Bookmark] = []
        var copies: [[Bookmark]] = []
        var refuseBackup = false
        func backUpBookmarks(_ roots: [Bookmark], lost: Int) throws {
            if refuseBackup { throw BookmarkSync.Failure.backup }
            copies.append(roots)
        }
        var shared = SharedSettings(engine: "google", custom: "", suggest: "", look: "system")
        var adopted: [String] = []
        var removedSpaces = false

        func openTabs() -> [DeviceTabs.Page] { tabs }
        var groupList: [DeviceTabs.Group]?
        func openGroups(for pages: [DeviceTabs.Page]) -> [DeviceTabs.Group]? { groupList }
        func spaces() -> [Space] { spaceList }
        func adopt(spaces: [Space], removing: Bool) { spaceList = spaces; removedSpaces = removing; adopted.append("spaces") }
        func pins(_ space: UUID) -> [PinDef] { pinList[space] ?? [] }
        func adopt(pins: [PinDef], space: UUID) { pinList[space] = pins; adopted.append("pins") }
        func pinFolders(_ space: UUID) -> [PinFolder] { folderList[space] ?? [] }
        func adopt(pinFolders: [PinFolder], space: UUID) { folderList[space] = PinTree.sanitized(pinFolders); adopted.append("folders") }
        /// Pinned rows, as MacSide.showRows: on unless chosen either way.
        var rows: Bool? = nil
        func showRows() { if rows == nil { rows = true } }
        func bookmarks() -> [Bookmark] { marks }
        func adopt(bookmarks: [Bookmark]) { marks = bookmarks; adopted.append("bookmarks") }
        func settings() -> SharedSettings { shared }
        func adopt(settings: SharedSettings) { shared = settings; adopted.append("settings") }
        var spacesOn = true
        /// Spaces switched here by hand, either way, as Settings' key says:
        /// nil for a switch never touched (a fresh install's).
        var spacesSwitched: Bool? = nil
        func showSpaces() { if spacesSwitched == nil { spacesOn = true } }
        var homeID = Space.firstID
        func home() -> UUID { homeID }
        /// As MacSide does with its windows' tabs carried: the old home,
        /// left with no pins or folders, goes.
        func take(home space: UUID) {
            let old = homeID
            homeID = space
            adopted.append("home")
            if pins(old).isEmpty, pinFolders(old).isEmpty { spaceList.removeAll { $0.id == old } }
        }
    }

    private var defaults: UserDefaults!
    private var suite: String!

    override func setUp() {
        super.setUp()
        suite = "icloud-tests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
        super.tearDown()
    }

    private func make(_ mac: FakeMac, _ engine: FakeEngine, available: Bool = true, defaults: UserDefaults? = nil) -> ICloudSync {
        let sync = ICloudSync(local: mac, defaults: defaults ?? self.defaults, file: nil, available: available) { owner, _ in
            engine.sync = owner
            return engine
        }
        engine.sync = sync
        return sync
    }

    /// On, and the first fetch done.
    private func joined(_ mac: FakeMac, _ engine: FakeEngine) async -> ICloudSync {
        let sync = make(mac, engine)
        sync.turnOn()
        await sync.join()
        XCTAssertTrue(sync.joined)
        return sync
    }

    private func json<T: Encodable>(_ value: T) -> Data { ICloudMerge.encode(value)! }
    private func text(_ data: Data?) -> String { data.map { String(decoding: $0, as: UTF8.self) } ?? "nil" }

    private let first = Space.firstID
    private func pin(_ letter: String, _ home: String, id: UUID = UUID()) -> PinDef {
        PinDef(id: id, letter: letter, home: home, title: letter)
    }

    // MARK: - the shapes, as the iPhone writes and reads them

    /// The iPhone's own types (Sources/Sync.swift there), field for field.
    struct PhonePin: Codable, Equatable { var id: UUID; var letter: String; var home: String; var title: String; var name: String? }
    struct PhoneBookmark: Codable, Equatable { var id: UUID; var title: String; var url: String?; var children: [PhoneBookmark]? }
    struct PhoneSpace: Codable, Equatable { var id: UUID; var name: String; var icon: String? }

    func testTheIPhonesJSONReadsHere() throws {
        // As the iPhone writes them: sorted keys, dates as seconds since 2001.
        let pins = #"[{"home":"https://mail.example.com/","id":"6B1F3C1E-6A57-4C77-9E2B-1D6E0E7B9C01","letter":"m","name":"Mail","title":"Inbox"}]"#
        let decoded = try JSONDecoder().decode([PinDef].self, from: Data(pins.utf8))
        XCTAssertEqual(decoded.first?.home, "https://mail.example.com/")
        XCTAssertEqual(decoded.first?.name, "Mail")
        XCTAssertNil(decoded.first?.listed)
        XCTAssertNil(decoded.first?.folder)

        let marks = #"[{"children":[{"id":"0B9C3F57-36A4-4B7B-9C9F-4E0B3F1D2A11","title":"Docs","url":"https://docs.example.com/"}],"id":"3E1E5D7A-0C4B-4E2B-8F11-2A0C0F3D4B22","title":"Work"},{"id":"9D1C2B3A-4E5F-4A6B-8C7D-0E1F2A3B4C33","title":"News","url":"https://news.example.com/","extra":true}]"#
        let tree = try JSONDecoder().decode([Bookmark].self, from: Data(marks.utf8))
        XCTAssertTrue(tree[0].isFolder)
        XCTAssertEqual(tree[0].children?.first?.url, "https://docs.example.com/")
        XCTAssertEqual(tree[1].url, "https://news.example.com/", "unknown keys are ignored")

        let device = #"{"at":785000000.5,"name":"iPhone","platform":"ios","tabs":[{"title":"Example","url":"https://example.com/"}]}"#
        let tabs = try JSONDecoder().decode(DeviceTabs.self, from: Data(device.utf8))
        XCTAssertEqual(tabs.at, Date(timeIntervalSinceReferenceDate: 785000000.5))
        XCTAssertEqual(tabs.platform, "ios")
        XCTAssertEqual(tabs.tabs, [DeviceTabs.Page(url: "https://example.com/", title: "Example")])

        let settings = try JSONDecoder().decode(SharedSettings.self, from: Data(#"{"look":"dark"}"#.utf8))
        XCTAssertEqual(settings, SharedSettings(engine: nil, custom: nil, look: "dark"), "missing optional keys are nil")
    }

    func testWhatTheMacWritesReadsOnTheIPhone() throws {
        let def = PinDef(id: UUID(), letter: "g", home: "https://github.com/", title: "GitHub", name: nil)
        let back = try JSONDecoder().decode([PhonePin].self, from: json([def]))
        XCTAssertEqual(back, [PhonePin(id: def.id, letter: "g", home: "https://github.com/", title: "GitHub", name: nil)])
        XCTAssertFalse(text(json([def])).contains("listed"), "a pin with no row or folder writes neither")

        let mark = Bookmark.folder("Work", [Bookmark.site("Docs", URL(string: "https://docs.example.com/")!)])
        let phone = try JSONDecoder().decode([PhoneBookmark].self, from: json([mark]))
        XCTAssertEqual(phone.first?.children?.first?.url, "https://docs.example.com/")
        XCTAssertNil(phone.first?.url)

        var space = Space(id: UUID(), name: "Work", colour: 3, icon: "briefcase")
        space.downloads = "/Users/someone/Downloads/Work"
        let up = json([ICloudMerge.forCloud(space)])
        XCTAssertFalse(text(up).contains("downloads"), "a space's downloads folder is this Mac's")
        XCTAssertEqual(try JSONDecoder().decode([PhoneSpace].self, from: up), [PhoneSpace(id: space.id, name: "Work", icon: "briefcase")])

        let tabs = DeviceTabs(name: "Mac", platform: "macos", at: Date(timeIntervalSinceReferenceDate: 100), tabs: [])
        XCTAssertEqual(text(json(tabs)), #"{"at":100,"name":"Mac","platform":"macos","tabs":[]}"#)
        XCTAssertEqual(Space.firstID.uuidString, "00000000-0000-0000-0000-000000000001")
    }

    func testOnlyTheFourSettingsGo() throws {
        let data = json(SharedSettings(engine: "duckduckgo", custom: "https://x.example/?q=%s",
                                       suggest: "https://suggest.example/complete?q=%s", look: "dark"))
        let keys = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any]).keys.sorted()
        XCTAssertEqual(keys, ["custom", "engine", "look", "suggest"])
        // Values this build doesn't know are passed over, not guessed at.
        let prefs = Shared.prefs
        let engine = prefs.engine, look = prefs.look, suggest = prefs.customSuggest
        defer { prefs.customSuggest = suggest }
        ICloudMerge.apply(SharedSettings(engine: "altavista", custom: nil, suggest: "https://s.example/?q=%s",
                                         look: "sepia"), to: prefs)
        XCTAssertEqual(prefs.engine, engine)
        XCTAssertEqual(prefs.look, look)
        XCTAssertEqual(prefs.customSuggest, "https://s.example/?q=%s")
    }

    func testASuggestionsAddressComesAndGoesWithTheSettings() {
        let prefs = Shared.prefs
        let was = prefs.customSuggest
        defer { prefs.customSuggest = was }
        ICloudMerge.apply(SharedSettings(engine: nil, custom: nil, suggest: "https://s.example/?q=%s", look: nil), to: prefs)
        XCTAssertEqual(prefs.customSuggest, "https://s.example/?q=%s")
        ICloudMerge.apply(SharedSettings(engine: nil, custom: nil, suggest: "", look: nil), to: prefs)
        XCTAssertEqual(prefs.customSuggest, "", "an empty address clears it")
        prefs.customSuggest = "https://kept.example/?q=%s"
        ICloudMerge.apply(SharedSettings(engine: nil, custom: nil, suggest: nil, look: nil), to: prefs)
        XCTAssertEqual(prefs.customSuggest, "https://kept.example/?q=%s", "a record without one leaves it as it was")
    }

    // MARK: - SYNC.md's examples, as written there (its "…" ids made whole)

    private static let examples: [(key: String, json: String)] = [
        ("device.6F1C0000-0000-4000-8000-000000000001",
         #"{"at":785164000,"name":"iPhone","platform":"ios","tabs":[{"title":"Example Domain","url":"https://example.com/"}]}"#),
        ("pins.00000000-0000-0000-0000-000000000001",
         #"[{"home":"https://mail.google.com/","id":"0E4B0000-0000-4000-8000-000000000002","letter":"M","title":"Inbox"},"#
         + #"{"folder":"F0F00000-0000-4000-8000-000000000003","home":"https://github.com/","id":"7A2D0000-0000-4000-8000-000000000004","letter":"G","listed":true,"title":"GitHub"}]"#),
        ("bookmarks",
         #"[{"id":"B0000000-0000-4000-8000-000000000005","title":"Reading","children":[{"id":"B0000000-0000-4000-8000-000000000006","title":"Example","url":"https://example.com/"}]},"#
         + #"{"id":"B0000000-0000-4000-8000-000000000007","title":"Office Commun","url":"https://officecommun.com/"}]"#),
        ("spaces",
         #"[{"id":"00000000-0000-0000-0000-000000000001","name":"Personal","colour":0,"icon":"house"},"#
         + #"{"id":"5BAC0000-0000-4000-8000-000000000008","name":"Work","colour":3,"icon":"briefcase"}]"#),
        ("settings", #"{"custom":"","engine":"duckduckgo","look":"system","suggest":""}"#),
    ]

    private func object(_ data: Data?) -> NSObject? {
        data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? NSObject }
    }

    /// Each example decodes into the Mac's own type, and the Mac writes it
    /// back as the same JSON: no field lost, none added, none changed.
    func testEveryExampleRoundTrips() throws {
        for (key, text) in Self.examples {
            let data = Data(text.utf8)
            let written: Data?
            switch key {
            case _ where key.hasPrefix("device."):
                written = ICloudMerge.outgoing(try JSONDecoder().decode(DeviceTabs.self, from: data), over: nil, shape: .device)
            case _ where key.hasPrefix("pins."):
                written = ICloudMerge.outgoing(try JSONDecoder().decode([PinDef].self, from: data), over: nil, shape: .pins)
            case "bookmarks":
                written = ICloudMerge.outgoing(try JSONDecoder().decode([Bookmark].self, from: data), over: nil, shape: .bookmarks)
            case "spaces":
                written = ICloudMerge.outgoing(try JSONDecoder().decode([Space].self, from: data).map(ICloudMerge.forCloud), over: nil, shape: .spaces)
            default:
                written = ICloudMerge.outgoing(try JSONDecoder().decode(SharedSettings.self, from: data), over: nil, shape: .settings)
            }
            XCTAssertNotNil(object(data), key)
            XCTAssertNotNil(object(written), key)
            XCTAssertEqual(object(written), object(data), key)
        }
    }

    /// What each example says, read by the Mac.
    func testEveryExampleReadsAsItSays() throws {
        let get = { (key: String) in Data(Self.examples.first { $0.key == key || $0.key.hasPrefix(key) }!.json.utf8) }
        let device = try JSONDecoder().decode(DeviceTabs.self, from: get("device."))
        XCTAssertEqual(device.at, Date(timeIntervalSinceReferenceDate: 785164000))
        XCTAssertEqual(device.platform, "ios")
        XCTAssertEqual(device.tabs, [DeviceTabs.Page(url: "https://example.com/", title: "Example Domain")])

        let pins = try JSONDecoder().decode([PinDef].self, from: get("pins."))
        XCTAssertEqual(pins.map(\.letter), ["M", "G"])
        XCTAssertNil(pins[0].name, "a pin with no name has no name key")
        XCTAssertNil(pins[0].listed)
        XCTAssertEqual(pins[1].listed, true)
        XCTAssertEqual(pins[1].folder, UUID(uuidString: "F0F00000-0000-4000-8000-000000000003"))

        let marks = try JSONDecoder().decode([Bookmark].self, from: get("bookmarks"))
        XCTAssertTrue(marks[0].isFolder)
        XCTAssertEqual(marks[0].children?.first?.url, "https://example.com/")
        XCTAssertEqual(marks[1].url, "https://officecommun.com/")

        let spaces = try JSONDecoder().decode([Space].self, from: get("spaces"))
        XCTAssertTrue(spaces[0].isFirst)
        XCTAssertEqual(spaces[1].colour, 3)
        XCTAssertEqual(spaces[1].icon, "briefcase")

        let settings = try JSONDecoder().decode(SharedSettings.self, from: get("settings"))
        XCTAssertEqual(settings, SharedSettings(engine: "duckduckgo", custom: "", suggest: "", look: "system"))
        XCTAssertNotNil(Engine(rawValue: settings.engine!))
        XCTAssertNotNil(Look(rawValue: settings.look!))
    }

    /// SYNC.md's engine and look values are exactly the Mac's.
    func testEngineAndLookValuesMatchTheContract() {
        XCTAssertEqual(Engine.allCases.map(\.rawValue), ["google", "duckduckgo", "bing", "ecosia", "startpage", "kagi", "brave", "qwant", "custom"])
        XCTAssertEqual(Look.allCases.map(\.rawValue), ["light", "dark", "system"])
    }

    // MARK: - fields this Mac doesn't know ride along

    /// The fields the merge treats as the Mac's own are exactly what its
    /// types write with everything set: a field added to one of them can't
    /// be mistaken for someone else's.
    func testKnownFieldsAreTheTypesOwn() throws {
        func keys<T: Encodable>(_ value: T) throws -> Set<String> {
            let object = try JSONSerialization.jsonObject(with: ICloudMerge.encode(value)!)
            return Set(((object as? [String: Any]) ?? [:]).keys)
        }
        let pin = PinDef(id: UUID(), letter: "a", home: "h", title: "t", name: "n", listed: true, folder: UUID(), pair: UUID())
        XCTAssertEqual(try keys(pin), ICloudMerge.known[.pins])
        let mark = Bookmark(title: "t", url: "u", children: [])
        XCTAssertEqual(try keys(mark), ICloudMerge.known[.bookmarks])
        var space = Space(id: UUID(), name: "n", colour: 1, icon: "i", sharesSignIns: true, downloads: "/d", profile: UUID())
        space.gradient = SpaceGradient(colours: ["#000000", "#FFFFFF"])
        space.strength = .vivid
        XCTAssertEqual(try keys(space), ICloudMerge.known[.spaces])
        XCTAssertEqual(try keys(SharedSettings(engine: "e", custom: "c", suggest: "s", look: "l")),
                       ICloudMerge.known[.settings])
        let folder = ICloudMerge.CloudFolder(id: UUID(), name: "n", parent: UUID(), feed: URL(string: "https://f.example/feed"), color: 3)
        XCTAssertEqual(try keys(folder), ICloudMerge.known[.folders])
    }

    func testFieldsTheMacDoesntKnowSurviveItsWrite() async throws {
        let mac = FakeMac(), engine = FakeEngine()
        let sync = await joined(mac, engine)
        let id = UUID()
        // Another device's pin, with a field from a newer Search.
        let theirs = #"[{"home":"https://a.example/","id":"\#(id.uuidString)","letter":"A","title":"A","glow":{"hue":3}}]"#
        sync.arrived("pins.\(first.uuidString)", data: Data(theirs.utf8), at: Date(), fields: nil)
        engine.saved = []
        sync.publish()
        XCTAssertEqual(engine.saved, [], "read and unchanged: nothing goes up, unknown field and all")
        // The Mac renames it: its own field changes, the other rides along.
        mac.pinList[first]![0].name = "Alpha"
        sync.publish()
        XCTAssertEqual(engine.saved, ["pins.\(first.uuidString)"])
        let sent = try XCTUnwrap(object(sync.outgoing("pins.\(first.uuidString)")?.data) as? [[String: Any]])
        XCTAssertEqual(sent.first?["name"] as? String, "Alpha")
        XCTAssertEqual((sent.first?["glow"] as? [String: Any])?["hue"] as? Int, 3)
        // A field the Mac owns, cleared here, is cleared there.
        mac.pinList[first]![0].name = nil
        sync.publish()
        let again = try XCTUnwrap(object(sync.outgoing("pins.\(first.uuidString)")?.data) as? [[String: Any]])
        XCTAssertNil(again.first?["name"])
        XCTAssertNotNil(again.first?["glow"])
    }

    func testUnknownFieldsRideAlongInBookmarksSpacesAndSettings() throws {
        let folder = UUID(), site = UUID(), space = UUID()
        let marks = #"[{"id":"\#(folder.uuidString)","title":"F","colour":"red","children":[{"id":"\#(site.uuidString)","title":"S","url":"https://s.example/","tags":["x"]}]}]"#
        var tree = try JSONDecoder().decode([Bookmark].self, from: Data(marks.utf8))
        tree[0].children![0].title = "Site"
        let outMarks = try XCTUnwrap(object(ICloudMerge.outgoing(tree, over: ICloudMerge.canonical(Data(marks.utf8)), shape: .bookmarks)) as? [[String: Any]])
        XCTAssertEqual(outMarks[0]["colour"] as? String, "red")
        let child = (outMarks[0]["children"] as? [[String: Any]])?.first
        XCTAssertEqual(child?["title"] as? String, "Site")
        XCTAssertEqual(child?["tags"] as? [String], ["x"])

        let spaces = #"[{"id":"\#(space.uuidString)","name":"W","colour":2,"wallpaper":"dunes"}]"#
        var list = try JSONDecoder().decode([Space].self, from: Data(spaces.utf8))
        list[0].name = "Work"
        let outSpaces = try XCTUnwrap(object(ICloudMerge.outgoing(list, over: ICloudMerge.canonical(Data(spaces.utf8)), shape: .spaces)) as? [[String: Any]])
        XCTAssertEqual(outSpaces[0]["name"] as? String, "Work")
        XCTAssertEqual(outSpaces[0]["wallpaper"] as? String, "dunes")

        let settings = #"{"engine":"kagi","look":"dark","zoom":1.25}"#
        let outSettings = try XCTUnwrap(object(ICloudMerge.outgoing(SharedSettings(engine: "bing", custom: "", look: "dark"),
                                                                     over: ICloudMerge.canonical(Data(settings.utf8)), shape: .settings)) as? [String: Any])
        XCTAssertEqual(outSettings["engine"] as? String, "bing")
        XCTAssertEqual(outSettings["zoom"] as? Double, 1.25)
    }

    // MARK: - open tabs

    func testPrivatePinnedAndOtherTabsNeverGo() {
        let pages = ICloudMerge.pages([
            (url: URL(string: "https://a.example/"), title: "A", shy: false, pinned: false),
            (url: URL(string: "https://secret.example/"), title: "Private", shy: true, pinned: false),
            (url: URL(string: "https://pinned.example/"), title: "Pinned", shy: false, pinned: true),
            (url: URL(string: "file:///Users/someone/notes.html"), title: "File", shy: false, pinned: false),
            (url: URL(string: "about:blank"), title: "", shy: false, pinned: false),
            (url: nil, title: "Nothing yet", shy: false, pinned: false),
            (url: URL(string: "http://b.example/"), title: "B", shy: false, pinned: false),
            (url: URL(string: "https://a.example/"), title: "A again", shy: false, pinned: false),
        ])
        XCTAssertEqual(pages, [DeviceTabs.Page(url: "https://a.example/", title: "A"),
                               DeviceTabs.Page(url: "http://b.example/", title: "B")])
    }

    func testTabsGoUpOnlyWhenTheListChanges() async {
        let mac = FakeMac(), engine = FakeEngine()
        mac.tabs = [DeviceTabs.Page(url: "https://a.example/", title: "A")]
        let sync = await joined(mac, engine)
        XCTAssertTrue(engine.saved.contains(sync.ledger.deviceKey))
        engine.saved = []
        sync.publish()
        sync.publish()
        XCTAssertEqual(engine.saved, [], "the same tabs a moment later are not a change")
        mac.tabs.append(DeviceTabs.Page(url: "https://b.example/", title: "B"))
        sync.publish()
        XCTAssertEqual(engine.saved, [sync.ledger.deviceKey])
    }

    func testOtherDevicesTabsShowAndOurOwnRecordIsNotOneOfThem() async {
        let mac = FakeMac(), engine = FakeEngine()
        let sync = await joined(mac, engine)
        let phone = DeviceTabs(name: "iPhone", platform: "ios", at: Date(),
                               tabs: [DeviceTabs.Page(url: "https://recipes.example/soup", title: "Leek soup")])
        sync.arrived("device.PHONE-1", data: json(phone), at: Date(), fields: nil)
        sync.arrived(sync.ledger.deviceKey, data: json(DeviceTabs(name: "x", platform: "macos", at: Date(), tabs: [])), at: .distantPast, fields: nil)
        XCTAssertEqual(sync.others.keys.sorted(), ["PHONE-1"])
        XCTAssertEqual(sync.offers(for: "soup").map(\.url.absoluteString), ["https://recipes.example/soup"])
        XCTAssertEqual(sync.offers(for: "soup").first?.kind, .elsewhere)
        XCTAssertEqual(sync.offers(for: "s"), [], "one letter is too little to go looking")
        sync.removed("device.PHONE-1")
        XCTAssertTrue(sync.others.isEmpty)
    }

    // MARK: - tab groups with the open tabs (idea 1093)

    func testTabGroupsGoUpWithTheirTabsInOrder() throws {
        let work = TabGroup(id: UUID(), name: "Work", collapsed: true, colour: 3)
        let read = TabGroup(id: UUID(), name: "Read", collapsed: false)
        let unused = TabGroup(id: UUID(), name: "Empty", collapsed: false)
        let pages = ICloudMerge.pages([
            (url: URL(string: "https://b.example/"), title: "B", shy: false, pinned: false, group: read.id),
            (url: URL(string: "https://a.example/"), title: "A", shy: false, pinned: false, group: work.id),
            (url: URL(string: "https://secret.example/"), title: "Private", shy: true, pinned: false, group: work.id),
            (url: URL(string: "https://c.example/"), title: "C", shy: false, pinned: false, group: work.id),
            (url: URL(string: "https://d.example/"), title: "D", shy: false, pinned: false, group: nil),
        ])
        XCTAssertEqual(pages.map(\.group), [read.id, work.id, work.id, nil], "a private tab never goes, grouped or not")
        let groups = try XCTUnwrap(ICloudMerge.groups([work, read, unused, work], for: pages))
        XCTAssertEqual(groups, [DeviceTabs.Group(id: read.id, name: "Read", colour: nil, collapsed: nil),
                                DeviceTabs.Group(id: work.id, name: "Work", colour: 3, collapsed: true)],
                       "in the order the tabs name them, once each, none left empty")
        XCTAssertNil(ICloudMerge.groups([work], for: [DeviceTabs.Page(url: "https://x.example/", title: "X")]))
    }

    func testWithoutGroupsTheRecordIsTheJSONItAlwaysWas() throws {
        let tabs = DeviceTabs(name: "Mac", platform: "macos", at: Date(timeIntervalSinceReferenceDate: 100),
                              tabs: [DeviceTabs.Page(url: "https://a.example/", title: "A")])
        let out = text(ICloudMerge.outgoing(tabs, over: nil, shape: .device))
        XCTAssertEqual(out, #"{"at":100,"name":"Mac","platform":"macos","tabs":[{"title":"A","url":"https://a.example/"}]}"#)
    }

    /// What a Search from before groups (and the iPhone) has: the old shape.
    struct OldDeviceTabs: Codable, Equatable {
        struct Page: Codable, Equatable { var url: String; var title: String }
        var name: String; var platform: String; var at: Date; var tabs: [Page]
    }

    func testGroupsGoFromOneMacToAnotherAndAnOlderOneStillReadsTheTabs() async throws {
        // This Mac: two groups and a loose tab.
        let work = UUID(), read = UUID()
        let a = FakeMac(), cloudA = FakeEngine()
        a.deviceName = "Studio"
        a.tabs = [DeviceTabs.Page(url: "https://w1.example/", title: "W1", group: work),
                  DeviceTabs.Page(url: "https://w2.example/", title: "W2", group: work),
                  DeviceTabs.Page(url: "https://r1.example/", title: "R1", group: read),
                  DeviceTabs.Page(url: "https://loose.example/", title: "Loose")]
        a.groupList = [DeviceTabs.Group(id: work, name: "Work", colour: 2, collapsed: true),
                       DeviceTabs.Group(id: read, name: "Read")]
        let syncA = await joined(a, cloudA)
        let sent = try XCTUnwrap(syncA.outgoing(syncA.ledger.deviceKey)?.data)

        // The other Mac fetches it.
        let b = FakeMac(), cloudB = FakeEngine()
        let otherSuite = "icloud-tests-\(UUID().uuidString)"
        let otherDefaults = try XCTUnwrap(UserDefaults(suiteName: otherSuite))
        defer { otherDefaults.removePersistentDomain(forName: otherSuite) }
        let syncB = make(b, cloudB, defaults: otherDefaults)
        syncB.turnOn()
        await syncB.join()
        XCTAssertTrue(syncB.joined)
        XCTAssertNotEqual(syncB.ledger.deviceKey, syncA.ledger.deviceKey, "two devices")
        let id = String(syncA.ledger.deviceKey.dropFirst("device.".count))
        syncB.arrived(syncA.ledger.deviceKey, data: sent, at: Date(), fields: nil)
        let seen = try XCTUnwrap(syncB.others[id])
        let sections = seen.sections
        XCTAssertEqual(sections.map { $0.group?.name }, ["Work", "Read", nil])
        XCTAssertEqual(sections.map { $0.pages.map(\.title) }, [["W1", "W2"], ["R1"], ["Loose"]], "each group's tabs in order")
        XCTAssertEqual(sections[0].group?.colour, 2)
        XCTAssertEqual(sections[0].group?.collapsed, true)
        XCTAssertEqual(sections[1].group?.collapsed, nil, "open")

        // A Search from before groups, or the iPhone, reads the same record:
        // every tab, in one list.
        let old = try JSONDecoder().decode(OldDeviceTabs.self, from: sent)
        XCTAssertEqual(old.tabs.map(\.title), ["W1", "W2", "R1", "Loose"])
        // And its own record, without them, reads here as tabs in no group.
        let older = try JSONEncoder().encode(OldDeviceTabs(name: "Old Mac", platform: "macos", at: Date(),
                                                           tabs: [.init(url: "https://o.example/", title: "O")]))
        syncB.arrived("device.OLD", data: older, at: Date(), fields: nil)
        XCTAssertEqual(syncB.others["OLD"]?.sections.map { $0.group?.name }, [nil])

        // A group renamed, nothing else changed: it goes up again.
        cloudA.saved = []
        a.groupList?[1].name = "Reading"
        syncA.publish()
        XCTAssertEqual(cloudA.saved, [syncA.ledger.deviceKey])
        cloudA.saved = []
        syncA.publish()
        XCTAssertEqual(cloudA.saved, [], "the same groups a moment later are not a change")
        // A page naming a group the list doesn't have is in none.
        var stray = seen
        stray.groups = nil
        XCTAssertEqual(stray.sections.map { $0.pages.count }, [4])
    }

    // MARK: - joining

    func testNothingIsWrittenOverBeforeTheFirstFetch() async {
        let mac = FakeMac(), engine = FakeEngine()
        mac.pinList[first] = [pin("a", "https://a.example/")]
        engine.failing = true
        let sync = make(mac, engine)
        sync.turnOn()
        await sync.join()
        XCTAssertFalse(sync.joined, "a failed first fetch leaves it unjoined")
        sync.publish()
        XCTAssertEqual(engine.saved, [], "nothing goes up before iCloud has been read")
        // Arriving before the join is done: kept, not applied.
        sync.arrived("pins.\(first.uuidString)", data: json([pin("z", "https://z.example/")]), at: Date(), fields: nil)
        XCTAssertEqual(mac.adopted, [])
        XCTAssertNotNil(sync.problem)
    }

    func testJoiningMergesPinsAndBookmarksAndTakesICloudsSettings() async {
        let mac = FakeMac(), engine = FakeEngine()
        let shared = UUID()
        let theirs = [pin("m", "https://mail.example/", id: shared)]
        // Ours: one new, one the same page under another id, one the same id.
        mac.pinList[first] = [pin("n", "https://notes.example/"), pin("m", "https://mail.example/"),
                              pin("m", "https://mail.example/other", id: shared)]
        let theirMark = Bookmark.site("News", URL(string: "https://news.example/")!)
        mac.marks = [Bookmark.site("Mine", URL(string: "https://mine.example/")!),
                     Bookmark.site("News too", URL(string: "https://news.example/")!),
                     Bookmark.folder("Old", [Bookmark.site("News", URL(string: "https://news.example/")!)])]
        mac.shared = SharedSettings(engine: "google", custom: "", look: "light")
        let at = Date(timeIntervalSinceNow: -60)
        engine.cloud = [("pins.\(first.uuidString)", json(theirs), at),
                        ("bookmarks", json([theirMark]), at),
                        ("settings", json(SharedSettings(engine: "kagi", custom: "", look: "dark")), at)]
        let sync = await joined(mac, engine)

        XCTAssertEqual(mac.pins(first).map(\.home), ["https://mail.example/", "https://notes.example/"],
                       "iCloud's, then ours not already there by id or by address")
        XCTAssertEqual(mac.marks.map(\.title), ["News", "Mine"], "a folder with nothing new in it doesn't come along")
        XCTAssertEqual(mac.shared.look, "dark", "iCloud's settings win")
        XCTAssertEqual(mac.shared.engine, "kagi")
        // What changed goes up; iCloud's settings, taken as they were, don't.
        XCTAssertTrue(engine.saved.contains("pins.\(first.uuidString)"))
        XCTAssertTrue(engine.saved.contains("bookmarks"))
        XCTAssertFalse(engine.saved.contains("settings"))
        XCTAssertTrue(engine.saved.contains("spaces"), "nothing in iCloud yet: this Mac's go up")
        XCTAssertTrue(engine.saved.contains(sync.ledger.deviceKey))
    }

    func testJoiningKeepsOurSpacesAndAddsTheirs() async {
        let mac = FakeMac(), engine = FakeEngine()
        let ours = Space(id: UUID(), name: "Ours", colour: 1)
        mac.spaceList = [Space.first(), ours]
        let theirs = Space(id: UUID(), name: "Theirs", colour: 2, icon: "book")
        let theirPins = [pin("r", "https://read.example/")]
        engine.cloud = [("spaces", json([Space.first(), theirs]), Date()),
                        ("pins.\(theirs.id.uuidString)", json(theirPins), Date())]
        _ = await joined(mac, engine)
        XCTAssertEqual(mac.spaceList.map(\.name), ["Personal", "Theirs", "Ours"])
        XCTAssertFalse(mac.removedSpaces, "joining takes nothing away")
        XCTAssertEqual(mac.pins(theirs.id), theirPins, "a new space's pins come with it")
    }

    // MARK: - after joining

    func testLatestWinsConflictingEditsOfTheSameBookmark() async {
        let mac = FakeMac(), engine = FakeEngine()
        let sync = await joined(mac, engine)
        engine.saved = []
        mac.marks = [Bookmark.site("Ours", URL(string: "https://ours.example/")!)]
        sync.publish()
        XCTAssertEqual(engine.saved, ["bookmarks"])
        engine.saved = []
        let ourAt = sync.ledger.at["bookmarks"]!

        // Older than ours: ignored, and ours goes up again.
        var other = mac.marks[0]
        other.title = "Old"
        sync.arrived("bookmarks", data: json([other]),
                     at: ourAt.addingTimeInterval(-10), fields: nil)
        XCTAssertEqual(mac.marks.map(\.title), ["Ours"])
        XCTAssertEqual(engine.saved, ["bookmarks"])

        // Newer: taken.
        engine.saved = []
        other.title = "New"
        sync.arrived("bookmarks", data: json([other]),
                     at: ourAt.addingTimeInterval(10), fields: nil)
        XCTAssertEqual(mac.marks.map(\.title), ["New"])
        XCTAssertEqual(engine.saved, [])
    }

    func testOnePhoneBookmarkDoesNotReplaceTwentyEvenAfterConfirmation() async {
        let mac = FakeMac(), engine = FakeEngine()
        let mine = (1...20).map { Bookmark(title: "Site \($0)", url: "https://example.test/\($0)") }
        let phone = Bookmark(title: "Phone", url: "https://phone.test")
        engine.cloud = [("bookmarks", json(mine), .now)]
        let sync = await joined(mac, engine)
        engine.saved = []
        sync.arrived("bookmarks", data: json([phone]), at: .now, fields: nil)
        XCTAssertEqual(Set(mac.marks), Set(mine + [phone]))
        XCTAssertEqual(engine.saved, ["bookmarks"])
        let merged = mac.marks
        sync.saved("bookmarks", fields: nil, data: json(merged))
        engine.saved = []
        sync.arrived("bookmarks", data: json(merged), at: .now, fields: nil)
        sync.publish()
        XCTAssertEqual(mac.marks, merged)
        XCTAssertTrue(engine.saved.isEmpty)
    }

    func testPartialPhoneListAndOlderAcknowledgement() async {
        let mac = FakeMac(), engine = FakeEngine()
        let mine = (1...10).map { Bookmark(title: "Site \($0)", url: "https://example.test/\($0)") }
        engine.cloud = [("bookmarks", json(mine), .now)]
        let sync = await joined(mac, engine)
        let local = Bookmark(title: "Mine", url: "https://local.test")
        let phone = Bookmark(title: "Phone", url: "https://phone.test")
        mac.marks.append(local)
        sync.publish()
        sync.saved("bookmarks", fields: nil, data: json(mine))
        sync.arrived("bookmarks", data: json([mine[0], phone]), at: .now, fields: nil)
        XCTAssertEqual(Set(mac.marks), Set(mine + [local, phone]))
    }

    func testBookmarkBatchMergesBeforeApplyingAndRetiresTrailingParts() async {
        let mac = FakeMac(), engine = FakeEngine()
        let a = Bookmark(title: "A", url: "https://a.test")
        let b = Bookmark(title: "B", url: "https://b.test")
        let sync = await joined(mac, engine)
        sync.fetched([("bookmarks.2", json([b]), .now, Data()), ("bookmarks", json([a]), .now, Data())], gone: [])
        XCTAssertEqual(mac.marks, [a, b])
        sync.fetched([("bookmarks", json([b]), .now, Data())], gone: ["bookmarks.2"])
        XCTAssertEqual(mac.marks, [b])
        XCTAssertEqual(mac.copies, [[a, b]])
    }

    func testConcurrentBookmarkChangesAndRestore() async {
        let mac = FakeMac(), engine = FakeEngine()
        let a = Bookmark(title: "A", url: "https://a.test")
        let b = Bookmark(title: "B", url: "https://b.test")
        let c = Bookmark(title: "C", url: "https://c.test")
        let d = Bookmark(title: "D", url: "https://d.test")
        let start = Bookmark.folder("Folder", [a, b])
        engine.cloud = [("bookmarks", json([start]), .now)]
        let sync = await joined(mac, engine)
        var here = start, there = start
        here.children = [b, a, c]
        there.children = [b, d]
        there.title = "Renamed"
        mac.marks = [here]
        sync.publish()
        sync.conflict("bookmarks", serverData: json([there]), serverAt: .distantPast, fields: nil)
        XCTAssertEqual(mac.marks.first?.title, "Renamed")
        XCTAssertEqual(mac.marks.first?.children, [b, c, d])
        XCTAssertEqual(mac.copies, [[here]])
        let restored = BookmarkSync.join(mac.marks, mac.copies.first ?? [])
        XCTAssertEqual(restored.first?.title, "Renamed")
        XCTAssertEqual(Set(restored.first?.children ?? []), Set([a, b, c, d]))
        XCTAssertEqual(BookmarkSync.join(restored, [here]), restored)
    }

    func testMissingPartsAndBackupFailureNeverReplaceTheLocalList() async {
        let mac = FakeMac(), engine = FakeEngine()
        let mine = [Bookmark(title: "A", url: "https://a.test"), Bookmark(title: "B", url: "https://b.test")]
        engine.cloud = [("bookmarks", json(mine), .now)]
        let sync = await joined(mac, engine)
        engine.saved = []
        mac.refuseBackup = true
        sync.arrived("bookmarks", data: json([mine[0]]), at: .now, fields: nil)
        XCTAssertNotNil(sync.bookmarkProblem)
        XCTAssertEqual(mac.marks, mine)
        mac.refuseBackup = false
        sync.arrived("bookmarks.3", data: json([mine[0]]), at: .now, fields: nil)
        XCTAssertNotNil(sync.bookmarkProblem)
        sync.publish()
        XCTAssertTrue(engine.saved.isEmpty)
        XCTAssertEqual(mac.marks, mine)
    }

    private func sites(_ range: ClosedRange<Int>) -> [Bookmark] {
        range.map { Bookmark(title: "Site \($0)", url: "https://example.test/\($0)") }
    }

    /// An old list from before a folder came, with one bookmark added: the
    /// folder counts for what it holds, not as one deletion.
    func testAStaleListDoesntTakeAFolderAway() async {
        let mac = FakeMac(), engine = FakeEngine()
        let a = Bookmark(title: "A", url: "https://a.test"), new = Bookmark(title: "New", url: "https://new.test")
        let folder = Bookmark.folder("Imported", sites(1...20))
        engine.cloud = [("bookmarks", json([a, folder]), .now)]
        let sync = await joined(mac, engine)
        engine.saved = []
        sync.arrived("bookmarks", data: json([a, new]), at: .now, fields: nil)
        XCTAssertEqual(Set(mac.marks), Set([a, folder, new]))
        XCTAssertEqual(engine.saved, ["bookmarks"], "and every device gets it back")
        // The same list with nothing added, as saved with a phone's tabs.
        sync.saved("bookmarks", fields: nil, data: json(mac.marks))
        sync.arrived("bookmarks", data: json([a]), at: .now, fields: nil)
        XCTAssertEqual(Set(mac.marks), Set([a, folder, new]))
    }

    /// Another Mac in use for a day, this one asleep: what it deleted stays
    /// deleted, whatever it added.
    func testDeletionsBesideAdditionsStillCarry() async {
        let mac = FakeMac(), engine = FakeEngine()
        let mine = sites(1...10)
        engine.cloud = [("bookmarks", json(mine), .now)]
        let sync = await joined(mac, engine)
        engine.saved = []
        let theirs = Array(mine.dropFirst(3)) + [Bookmark(title: "New", url: "https://new.test")]
        sync.arrived("bookmarks", data: json(theirs), at: .now, fields: nil)
        XCTAssertEqual(mac.marks, theirs)
        XCTAssertEqual(mac.copies, [mine], "kept here first")
        XCTAssertEqual(engine.saved, [], "nothing to say back")
        // An edit elsewhere loses nothing: no copy.
        var edited = theirs
        edited[0].title = "Renamed"
        sync.arrived("bookmarks", data: json(edited), at: .now, fields: nil)
        XCTAssertEqual(mac.marks, edited)
        XCTAssertEqual(mac.copies.count, 1)
    }

    /// A part that never comes, or one that can't be read, holds bookmarks
    /// until the next whole fetch and no longer; nothing is deleted for it.
    func testAHoleBetweenPartsDoesntStopBookmarksForGood() async throws {
        for broken in [[("bookmarks.3", json(sites(21...21)))], [("bookmarks", Data())]] {
            let mac = FakeMac(), engine = FakeEngine()
            let mine = sites(1...4)
            engine.cloud = [("bookmarks", json(mine), .now)]
            let sync = await joined(mac, engine)
            for (key, data) in broken { sync.arrived(key, data: data, at: .now, fields: nil) }
            XCTAssertNotNil(sync.bookmarkProblem)
            XCTAssertEqual(mac.marks, mine)
            sync.refresh()
            for _ in 0..<100 where sync.bookmarkProblem != nil { try await Task.sleep(for: .milliseconds(20)) }
            XCTAssertNil(sync.bookmarkProblem)
            XCTAssertTrue(Set(mac.marks).isSuperset(of: mine))
            engine.saved = []
            mac.marks.append(Bookmark(title: "After", url: "https://after.test"))
            sync.publish()
            XCTAssertTrue(engine.saved.contains("bookmarks"), "going up again")
            sync.turnOff()
        }
    }

    func testJoiningPastAnUnreadablePartKeepsTheOthers() async {
        let mac = FakeMac(), engine = FakeEngine()
        let theirs = sites(1...5), ours = Bookmark(title: "Ours", url: "https://ours.test")
        mac.marks = [ours]
        engine.cloud = [("bookmarks", json(theirs), .now), ("bookmarks.2", Data("no".utf8), .now)]
        let sync = await joined(mac, engine)
        XCTAssertNil(sync.bookmarkProblem)
        XCTAssertEqual(mac.marks, theirs + [ours])
    }

    /// The same site or folder twice in a tree is not a tree that can't be
    /// read; a folder there twice holds what both did.
    func testTheSameBookmarkTwiceIsOne() throws {
        let one = sites(1...3), folder = Bookmark.folder("Folder", [one[0]])
        var again = folder
        again.children = [one[1]]
        let nested = Bookmark.folder("Outer", [again])
        let state = try BookmarkSync.read(["bookmarks": json([folder, one[2], nested, one[2]])])
        let merged = BookmarkSync.merge(base: [], local: [], remote: state, preferLocal: false)
        XCTAssertEqual(merged.count, 3)
        XCTAssertEqual(merged[0].children, [one[0], one[1]])
    }

    func testWhatCountsAsAListThatDidntRead() {
        let mine = sites(1...10)
        XCTAssertTrue(BookmarkSync.wiped(mine, in: []))
        XCTAssertTrue(BookmarkSync.wiped(mine, in: Array(mine.prefix(5))))
        XCTAssertFalse(BookmarkSync.wiped(mine, in: Array(mine.prefix(6))))
        XCTAssertFalse(BookmarkSync.wiped(Array(mine.prefix(3)), in: [mine[0]]), "two are deletions")
        XCTAssertFalse(BookmarkSync.wiped([], in: mine))
        XCTAssertFalse(BookmarkSync.wiped(mine, in: [.folder("All", mine)]), "moved, not gone")
    }

    /// The Mac's own list didn't read at launch: put back from the copy kept
    /// with the sync, never sent up as deletions. One deleted just before
    /// quitting stays deleted.
    func testAListThatDidntReadAtLaunchComesBack() async throws {
        let mac = FakeMac(), engine = FakeEngine()
        let mine = sites(1...6)
        engine.cloud = [("bookmarks", json(mine), .now)]
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("prep-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: file) }
        func made(_ engine: FakeEngine) -> ICloudSync {
            ICloudSync(local: mac, defaults: self.defaults, file: file, available: true) { sync, _ in engine.sync = sync; return engine }
        }
        let sync = await joined(mac, engine)
        XCTAssertEqual(mac.marks, mine)
        try JSONEncoder().encode(sync.ledger).write(to: file)
        mac.marks = []
        let next = FakeEngine(), after = made(next)
        after.start()
        XCTAssertEqual(mac.marks, mine)
        mac.marks.removeFirst()
        let last = FakeEngine(), again = made(last)
        again.start()
        again.publish()
        XCTAssertEqual(mac.marks, Array(mine.dropFirst()))
        XCTAssertEqual(last.saved.filter { $0 == "bookmarks" }.count, 1)
    }

    /// The only bookmark, or the only small folder, deleted elsewhere is
    /// deleted here; a folder of many still counts for what it holds, and
    /// the record itself gone is nobody's deletion.
    func testTheOnlyBookmarkDeletedElsewhereGoes() async {
        for (mine, goes) in [(sites(1...1), true), ([.folder("Few", sites(1...2))], true), ([.folder("Many", sites(1...20))], false)] {
            let mac = FakeMac(), engine = FakeEngine()
            engine.cloud = [("bookmarks", json(mine), .now)]
            let sync = await joined(mac, engine)
            sync.removed("bookmarks")
            XCTAssertEqual(mac.marks, mine)
            sync.saved("bookmarks", fields: nil, data: json(mine))
            sync.arrived("bookmarks", data: Data("[]".utf8), at: .now, fields: nil)
            XCTAssertEqual(mac.marks, goes ? [] : mine)
            XCTAssertEqual(mac.copies.count, goes ? 1 : 0)
            sync.turnOff()
        }
    }

    /// An agreed copy that doesn't read, or has a gap, doesn't hold
    /// bookmarks for good, nor delete anything; the records are whole after.
    func testAnAgreedCopyThatDoesntReadIsNothing() async throws {
        let mine = sites(1...4), new = Bookmark(title: "New", url: "https://new.test")
        for bad in [["bookmarks": Data("no".utf8)], ["bookmarks": json(mine), "bookmarks.3": json(sites(9...9))]] {
            let mac = FakeMac(), engine = FakeEngine()
            engine.cloud = [("bookmarks", json(mine), .now)]
            let file = FileManager.default.temporaryDirectory.appendingPathComponent("prep-\(UUID().uuidString).json")
            defer { try? FileManager.default.removeItem(at: file) }
            let before = await joined(mac, engine)
            var ledger = before.ledger
            before.turnOff()
            defaults.set(true, forKey: ICloudSync.onKey)
            ledger.bookmarks = BookmarkSync(agreed: bad)
            for (key, data) in bad { ledger.values[key] = data }
            try JSONEncoder().encode(ledger).write(to: file)
            let next = FakeEngine()
            let sync = ICloudSync(local: mac, defaults: defaults, file: file, available: true) { sync, _ in next.sync = sync; return next }
            sync.start()
            sync.arrived("bookmarks", data: json([mine[0], new]), at: .now, fields: nil)
            for _ in 0..<100 where sync.bookmarkProblem != nil { sync.refresh(); try await Task.sleep(for: .milliseconds(20)) }
            XCTAssertNil(sync.bookmarkProblem)
            XCTAssertTrue(Set(mac.marks).isSuperset(of: mine + [new]))
            sync.publish()
            XCTAssertTrue(BookmarkSync.whole(sync.ledger.values))
            XCTAssertEqual(try BookmarkSync.read(sync.ledger.values), mac.marks)
            sync.turnOff()
        }
    }

    /// Two different bookmarks under one id: both stay, and two devices give
    /// the second the same new id.
    func testTwoBookmarksWithOneIDBothStay() async throws {
        let id = UUID()
        let twins = [Bookmark(id: id, title: "A", url: "https://a.test"), Bookmark(id: id, title: "B", url: "https://b.test"),
                     Bookmark(id: id, title: "F", url: nil, children: sites(1...1))]
        let new = Bookmark(title: "New", url: "https://new.test")
        var ends: [[Bookmark]] = []
        for _ in 0..<2 {
            let mac = FakeMac(), engine = FakeEngine()
            mac.marks = twins
            engine.cloud = [("bookmarks", json(twins), .now)]
            let sync = await joined(mac, engine)
            sync.arrived("bookmarks", data: json(twins + [new]), at: .now, fields: nil)
            XCTAssertNil(sync.bookmarkProblem)
            XCTAssertEqual(Set(mac.marks.map(\.title)), ["A", "B", "F", "New"])
            XCTAssertEqual(Set(mac.marks.map(\.id)).count, 4)
            ends.append(mac.marks)
            sync.turnOff()
        }
        XCTAssertEqual(ends[0], ends[1])
        XCTAssertEqual(BookmarkSync.distinct(ends[0]), ends[0])
    }

    func testLateBookmarkAcknowledgementAndRestartKeepLocalAddition() throws {
        let a = Bookmark(title: "A", url: "https://a.test")
        let b = Bookmark(title: "B", url: "https://b.test")
        let c = Bookmark(title: "C", url: "https://c.test")
        var state = BookmarkSync(agreed: ["bookmarks": json([a])])
        state = try JSONDecoder().decode(BookmarkSync.self, from: json(state))
        let edit = BookmarkSync.Change(key: "bookmarks", data: json([a, c]), at: .now)
        let result = try state.receive([edit], local: [a, b], localDate: .distantPast)
        XCTAssertEqual(result, [a, c, b])
        XCTAssertEqual(try BookmarkSync.read(state.agreed), [a, c])
    }

    func testNoEcho() async {
        let mac = FakeMac(), engine = FakeEngine()
        let sync = await joined(mac, engine)
        engine.saved = []
        let phone = [pin("p", "https://phone.example/")]
        // The same JSON with its keys in another order: the iPhone's.
        let reordered = Data(#"[{"title":"p","letter":"p","id":"\#(phone[0].id.uuidString)","home":"https://phone.example/"}]"#.utf8)
        sync.arrived("pins.\(first.uuidString)", data: reordered, at: Date(), fields: nil)
        sync.arrived("settings", data: json(SharedSettings(engine: "bing", custom: "", look: "dark")), at: Date(), fields: nil)
        XCTAssertEqual(mac.pins(first), phone)
        sync.publish()
        XCTAssertEqual(engine.saved, [], "what was just read is not sent back")
        sync.publish()
        XCTAssertEqual(engine.saved, [])
    }

    /// Idea 1306: every Personal space writes its own pins record, the
    /// first space deleted (#1326) or never there (an import's spaces) too,
    /// and a later change to one space's pins goes up on the next publish.
    func testEverySpaceWritesItsPinsEvenWithoutTheFirstSpace() async {
        let mac = FakeMac(), engine = FakeEngine()
        let home = Space(id: UUID(), name: "Zen home", colour: 1), work = Space(id: UUID(), name: "Work", colour: 2)
        mac.spaceList = [home, work]
        mac.pinList = [home.id: [pin("m", "https://mail.example/")], work.id: [pin("g", "https://git.example/")]]
        let sync = await joined(mac, engine)
        XCTAssertTrue(engine.saved.contains("pins.\(home.id.uuidString)"))
        XCTAssertTrue(engine.saved.contains("pins.\(work.id.uuidString)"))
        XCTAssertFalse(engine.saved.contains("pins.\(first.uuidString)"), "no record for a space this Mac doesn't have")
        let sent = try? JSONDecoder().decode([PinDef].self, from: sync.outgoing("pins.\(home.id.uuidString)")?.data ?? Data())
        XCTAssertEqual(sent?.map(\.letter), ["m"])
        engine.saved = []
        mac.pinList[work.id]?.append(pin("d", "https://docs.example/"))
        sync.publish()
        XCTAssertEqual(engine.saved, ["pins.\(work.id.uuidString)"])
    }

    func testAnotherMacDeletingASpaceDeletesItHereButNeverTheFirst() async {
        let mac = FakeMac(), engine = FakeEngine()
        let work = Space(id: UUID(), name: "Work", colour: 1)
        let play = Space(id: UUID(), name: "Play", colour: 2)
        mac.spaceList = [Space.first(), work, play]
        let sync = await joined(mac, engine)
        sync.saved("spaces", fields: nil) // our list is in iCloud: agreed
        sync.arrived("spaces", data: json([work]), at: Date(timeIntervalSinceNow: 5), fields: nil)
        XCTAssertTrue(mac.removedSpaces)
        XCTAssertEqual(mac.spaceList.map(\.id), [Space.firstID, work.id], "Play goes, the first space stays")
    }

    func testRowsAndPinFoldersSurviveAnIPhoneChange() async {
        let mac = FakeMac(), engine = FakeEngine()
        let folder = UUID()
        var row = pin("d", "https://docs.example/")
        row.listed = true
        row.folder = folder
        mac.pinList[first] = [row]
        let sync = await joined(mac, engine)
        engine.saved = []
        // The iPhone renames it; its PinDef knows no rows or folders.
        let phone = #"[{"home":"https://docs.example/","id":"\#(row.id.uuidString)","letter":"d","name":"Docs","title":"d"}]"#
        sync.arrived("pins.\(first.uuidString)", data: Data(phone.utf8), at: Date(timeIntervalSinceNow: 5), fields: nil)
        XCTAssertEqual(mac.pins(first).first?.name, "Docs")
        XCTAssertEqual(mac.pins(first).first?.listed, true)
        XCTAssertEqual(mac.pins(first).first?.folder, folder)
        // Another Mac taking it out of its row says so, and that is taken.
        var mine = mac.pins(first)[0]
        mine.listed = false
        mine.folder = nil
        sync.arrived("pins.\(first.uuidString)", data: json([mine]), at: Date(timeIntervalSinceNow: 10), fields: nil)
        XCTAssertEqual(mac.pins(first).first?.listed, false)
        XCTAssertNil(mac.pins(first).first?.folder)
    }

    // MARK: - an empty list from another device (#1764)

    /// The iPhone sent Personal's pins as an empty list it didn't mean (a
    /// session that hadn't loaded, a cache read wrong) and the Mac took it:
    /// every pin gone. Now the Mac keeps its own and puts them back in
    /// iCloud, stamped after the empty one even when the iPhone's clock is
    /// ahead, so every other device takes them back too.
    func testAnEmptyPinsListFromAnotherDeviceIsNotTakenAndOursGoBackUp() async throws {
        let mac = FakeMac(), engine = FakeEngine()
        let ours = [pin("m", "https://mail.example/"), pin("d", "https://docs.example/")]
        mac.pinList[first] = ours
        let sync = await joined(mac, engine)
        engine.saved = []
        mac.adopted = []
        let key = "pins.\(first.uuidString)"
        let emptyAt = Date(timeIntervalSinceNow: 120)
        sync.arrived(key, data: Data("[]".utf8), at: emptyAt, fields: nil)

        XCTAssertEqual(mac.pins(first), ours, "the pins here stay")
        XCTAssertEqual(mac.adopted, [], "nothing here changed, so the folder sync has nothing to pass on")
        XCTAssertEqual(engine.saved, [key], "ours go up again over the empty one")
        XCTAssertGreaterThan(try XCTUnwrap(sync.ledger.at[key]), emptyAt, "stamped after it, whatever the clocks say")
        let sent = try JSONDecoder().decode([PinDef].self, from: try XCTUnwrap(sync.outgoing(key)?.data))
        XCTAssertEqual(sent.map(\.id), ours.map(\.id))

        // Saved over a newer server version: ours is newer, so it goes again.
        engine.saved = []
        sync.conflict(key, serverData: Data("[]".utf8), serverAt: emptyAt, fields: nil)
        XCTAssertEqual(engine.saved, [key])
        XCTAssertEqual(mac.pins(first), ours)

        // Another device that took the empty list gets ours back.
        let other = FakeMac(), otherEngine = FakeEngine()
        let otherSuite = "icloud-tests-\(UUID().uuidString)"
        let otherDefaults = try XCTUnwrap(UserDefaults(suiteName: otherSuite))
        defer { otherDefaults.removePersistentDomain(forName: otherSuite) }
        let otherSync = make(other, otherEngine, defaults: otherDefaults)
        otherSync.turnOn()
        await otherSync.join()
        XCTAssertTrue(otherSync.joined)
        otherSync.arrived(key, data: Data("[]".utf8), at: emptyAt, fields: nil)
        XCTAssertEqual(other.pins(first), [])
        let back = try XCTUnwrap(sync.outgoing(key))
        otherSync.arrived(key, data: back.data, at: back.at, fields: nil)
        XCTAssertEqual(other.pins(first).map(\.id), ours.map(\.id))
    }

    /// A server version the Mac lost a conflict to, empty: refused the same.
    func testAnEmptyPinsListThatWinsAConflictIsStillRefused() async {
        let mac = FakeMac(), engine = FakeEngine()
        mac.pinList[first] = [pin("m", "https://mail.example/")]
        let sync = await joined(mac, engine)
        let key = "pins.\(first.uuidString)"
        mac.pinList[first]?.append(pin("n", "https://notes.example/"))
        sync.publish()
        engine.saved = []
        let serverAt = sync.ledger.at[key]!.addingTimeInterval(5)
        sync.conflict(key, serverData: Data("[]".utf8), serverAt: serverAt, fields: nil)
        XCTAssertEqual(mac.pins(first).map(\.letter), ["m", "n"])
        XCTAssertEqual(engine.saved, [key])
        XCTAssertGreaterThan(sync.ledger.at[key]!, serverAt)
    }

    /// Unpinning some still carries; only an empty list is refused.
    func testUnpinningSomeElsewhereStillCarries() async {
        let mac = FakeMac(), engine = FakeEngine()
        let keep = pin("m", "https://mail.example/")
        mac.pinList[first] = [keep, pin("d", "https://docs.example/"), pin("n", "https://notes.example/")]
        let sync = await joined(mac, engine)
        engine.saved = []
        sync.arrived("pins.\(first.uuidString)", data: json([keep]), at: Date(timeIntervalSinceNow: 5), fields: nil)
        XCTAssertEqual(mac.pins(first), [keep])
        XCTAssertEqual(engine.saved, [])
    }

    /// The known price of the guard: unpinning a space's LAST pins on
    /// another device (one list going to empty) doesn't carry to this Mac,
    /// and this Mac's go back up, so they come back there. Removing them on
    /// this Mac does carry (its own empty list goes up as ever).
    func testUnpinningEveryPinElsewhereDoesntCarryButHereItDoes() async throws {
        let mac = FakeMac(), engine = FakeEngine()
        mac.pinList[first] = [pin("m", "https://mail.example/")]
        let sync = await joined(mac, engine)
        engine.saved = []
        let key = "pins.\(first.uuidString)"
        sync.arrived(key, data: Data("[]".utf8), at: Date(timeIntervalSinceNow: 5), fields: nil)
        XCTAssertEqual(mac.pins(first).count, 1)
        XCTAssertEqual(engine.saved, [key])

        engine.saved = []
        mac.pinList[first] = []
        sync.publish()
        XCTAssertEqual(engine.saved, [key], "this Mac's own unpin-all goes up")
        XCTAssertEqual(text(sync.outgoing(key)?.data), "[]")
    }

    /// Nothing here to keep: an empty list is just taken (no record sent).
    func testAnEmptyListOverNoPinsIsTakenQuietly() async {
        let mac = FakeMac(), engine = FakeEngine()
        let sync = await joined(mac, engine)
        engine.saved = []
        sync.arrived("pins.\(first.uuidString)", data: Data("[]".utf8), at: Date(timeIntervalSinceNow: 5), fields: nil)
        XCTAssertEqual(engine.saved, [])
        XCTAssertEqual(mac.pins(first), [])
    }

    /// Joining over an empty list in iCloud: ours stay and go up.
    func testJoiningOverAnEmptyListKeepsOurs() async {
        let mac = FakeMac(), engine = FakeEngine()
        let ours = [pin("m", "https://mail.example/")]
        mac.pinList[first] = ours
        engine.cloud = [("pins.\(first.uuidString)", Data("[]".utf8), Date(timeIntervalSinceNow: -5))]
        _ = await joined(mac, engine)
        XCTAssertEqual(mac.pins(first), ours)
        XCTAssertTrue(engine.saved.contains("pins.\(first.uuidString)"))
    }

    /// The same for the other lists: no spaces at all (never a choice:
    /// there is always one) and no bookmarks.
    func testAnEmptySpacesOrBookmarksListIsNotTakenEither() async throws {
        let mac = FakeMac(), engine = FakeEngine()
        let work = Space(id: UUID(), name: "Work", colour: 1)
        mac.spaceList = [Space.first(), work]
        mac.marks = [Bookmark.site("Mine", URL(string: "https://mine.example/")!),
                     Bookmark.site("Two", URL(string: "https://two.example/")!)]
        let sync = await joined(mac, engine)
        sync.saved("bookmarks", fields: nil, data: json(mac.marks))
        engine.saved = []
        mac.adopted = []
        let later = Date(timeIntervalSinceNow: 60)
        sync.arrived("spaces", data: Data("[]".utf8), at: later, fields: nil)
        sync.arrived("bookmarks", data: Data("[]".utf8), at: later, fields: nil)
        XCTAssertEqual(mac.spaceList.map(\.id), [Space.firstID, work.id])
        XCTAssertFalse(mac.removedSpaces)
        XCTAssertEqual(mac.marks.map(\.title), ["Mine", "Two"])
        XCTAssertEqual(mac.adopted, [])
        XCTAssertEqual(Set(engine.saved), ["spaces", "bookmarks"])
        XCTAssertGreaterThan(try XCTUnwrap(sync.ledger.at["spaces"]), later)
        XCTAssertGreaterThan(try XCTUnwrap(sync.ledger.at["bookmarks"]), later)
        // Deleting one bookmark of two elsewhere still carries.
        // The second device saw this version before it removed Mine.
        sync.saved("bookmarks", fields: nil, data: json(mac.marks))
        sync.arrived("bookmarks", data: json([mac.marks[1]]), at: Date(timeIntervalSinceNow: 120), fields: nil)
        XCTAssertEqual(mac.marks.map(\.title), ["Two"])
    }

    /// Idea 1458: a spaces list that has lost several of this Mac's spaces
    /// at once (a new install's, or one written from a spaces.json that
    /// didn't read) is refused: taken, each would be deleted here with its
    /// tabs, pins and folders. Ours stay and go back up.
    func testASpacesListMissingSeveralOfOursIsNotTaken() async throws {
        let mac = FakeMac(), engine = FakeEngine()
        let work = Space(id: UUID(), name: "Work", colour: 1), play = Space(id: UUID(), name: "Play", colour: 2)
        let study = Space(id: UUID(), name: "Study", colour: 3)
        mac.spaceList = [Space.first(), work, play, study]
        let sync = await joined(mac, engine)
        sync.saved("spaces", fields: nil) // our list is in iCloud: agreed
        engine.saved = []
        mac.adopted = []
        let later = Date(timeIntervalSinceNow: 60)
        sync.arrived("spaces", data: json([ICloudMerge.forCloud(Space.first())]), at: later, fields: nil)
        XCTAssertEqual(mac.spaceList.map(\.id), [Space.firstID, work.id, play.id, study.id])
        XCTAssertEqual(mac.adopted, [])
        XCTAssertEqual(engine.saved, ["spaces"])
        XCTAssertGreaterThan(try XCTUnwrap(sync.ledger.at["spaces"]), later)
        // One deleted elsewhere still carries, and a new one comes in.
        let fresh = Space(id: UUID(), name: "New", colour: 4)
        sync.arrived("spaces", data: json([Space.first(), work, play, fresh].map(ICloudMerge.forCloud)),
                     at: Date(timeIntervalSinceNow: 120), fields: nil)
        XCTAssertEqual(mac.spaceList.map(\.id), [Space.firstID, work.id, play.id, fresh.id])
        XCTAssertTrue(mac.removedSpaces)
    }

    /// A space made here, then another Mac's spaces list written before it
    /// had fetched that space (a rename there, days later): the record is
    /// one list, so latest-wins deleted the new space here, with its tabs.
    /// Now the two are merged against the list last agreed: the rename
    /// comes, the new space stays, and the merge goes back up.
    func testANewerListFromAMacThatNeverSawOurNewSpaceKeepsIt() async throws {
        let mac = FakeMac(), engine = FakeEngine()
        let work = Space(id: UUID(), name: "Work", colour: 1)
        mac.spaceList = [Space.first(), work]
        let sync = await joined(mac, engine)
        let fresh = Space(id: UUID(), name: "New", colour: 4)
        mac.spaceList.append(fresh)
        sync.publish()
        engine.saved = []
        var renamed = work
        renamed.name = "Office"
        sync.arrived("spaces", data: json([Space.first(), renamed].map(ICloudMerge.forCloud)),
                     at: Date(timeIntervalSinceNow: 60), fields: nil)
        XCTAssertEqual(mac.spaceList.map(\.id), [Space.firstID, work.id, fresh.id], "the new space stays")
        XCTAssertEqual(mac.spaceList[1].name, "Office", "the rename carries")
        XCTAssertEqual(engine.saved, ["spaces"])
        let sent = try JSONDecoder().decode([Space].self, from: try XCTUnwrap(sync.outgoing("spaces")?.data))
        XCTAssertEqual(sent.map(\.id), [Space.firstID, work.id, fresh.id])
        XCTAssertGreaterThan(try XCTUnwrap(sync.outgoing("spaces")?.at), Date(timeIntervalSinceNow: 59))
    }

    /// The other way round: this Mac, behind, renames a space and wins the
    /// conflict on time; the space another Mac added meanwhile is merged
    /// in here, not written over in iCloud.
    func testAConflictWonOnTimeKeepsTheSpaceAnotherMacAdded() async throws {
        let mac = FakeMac(), engine = FakeEngine()
        let sync = await joined(mac, engine)
        mac.spaceList[0].name = "Home"
        sync.publish()
        engine.saved = []
        let theirs = Space(id: UUID(), name: "Theirs", colour: 2)
        sync.conflict("spaces", serverData: json([Space.first(), theirs].map(ICloudMerge.forCloud)),
                      serverAt: Date(timeIntervalSinceNow: -60), fields: nil)
        XCTAssertEqual(mac.spaceList.map(\.id), [Space.firstID, theirs.id])
        XCTAssertEqual(mac.spaceList[0].name, "Home")
        XCTAssertEqual(engine.saved, ["spaces"])
        let sent = try JSONDecoder().decode([Space].self, from: try XCTUnwrap(sync.outgoing("spaces")?.data))
        XCTAssertEqual(sent.map(\.id), [Space.firstID, theirs.id])
    }

    /// And a conflict lost on time keeps the space made here.
    func testAConflictLostOnTimeKeepsOurNewSpace() async {
        let mac = FakeMac(), engine = FakeEngine()
        let sync = await joined(mac, engine)
        let ours = Space(id: UUID(), name: "Ours", colour: 3)
        mac.spaceList.append(ours)
        sync.publish()
        engine.saved = []
        let theirs = Space(id: UUID(), name: "Theirs", colour: 2)
        sync.conflict("spaces", serverData: json([Space.first(), theirs].map(ICloudMerge.forCloud)),
                      serverAt: Date(timeIntervalSinceNow: 60), fields: nil)
        XCTAssertEqual(mac.spaceList.map(\.id), [Space.firstID, theirs.id, ours.id])
        XCTAssertEqual(engine.saved, ["spaces"])
    }

    /// A space deleted on another Mac, one it had agreed on, still goes.
    func testASpaceDeletedElsewhereStillGoesWithTheMerge() async {
        let mac = FakeMac(), engine = FakeEngine()
        let work = Space(id: UUID(), name: "Work", colour: 1), play = Space(id: UUID(), name: "Play", colour: 2)
        mac.spaceList = [Space.first(), work, play]
        let sync = await joined(mac, engine)
        sync.saved("spaces", fields: nil) // our list is in iCloud: agreed
        engine.saved = []
        sync.arrived("spaces", data: json([Space.first(), work].map(ICloudMerge.forCloud)),
                     at: Date(timeIntervalSinceNow: 60), fields: nil)
        XCTAssertEqual(mac.spaceList.map(\.id), [Space.firstID, work.id])
        XCTAssertTrue(mac.removedSpaces)
        XCTAssertEqual(engine.saved, [])
    }

    /// A ledger from before the agreed list (the first deletion after the
    /// update): no merge, so a space deleted on another Mac still goes here,
    /// rather than coming back and being sent back up.
    func testWithNothingAgreedYetADeletionElsewhereStillGoes() async {
        let mac = FakeMac(), engine = FakeEngine()
        let work = Space(id: UUID(), name: "Work", colour: 1), play = Space(id: UUID(), name: "Play", colour: 2)
        mac.spaceList = [Space.first(), work, play]
        let sync = await joined(mac, engine)
        sync.forgetAgreedSpaces()
        engine.saved = []
        sync.arrived("spaces", data: json([Space.first(), work].map(ICloudMerge.forCloud)),
                     at: Date(timeIntervalSinceNow: 60), fields: nil)
        XCTAssertEqual(mac.spaceList.map(\.id), [Space.firstID, work.id])
        XCTAssertEqual(engine.saved, [])
    }

    /// One Mac, no other device (a report from 1.0.26): its own older
    /// list, written while its clock ran ahead, comes back from a fetch
    /// after a space was made and before the new list is saved. Stamped
    /// later, it won, and the new space went. Merged against the list
    /// agreed, the new space stays.
    func testOneMacsOwnListStampedAheadKeepsANewSpace() async {
        let mac = FakeMac(), engine = FakeEngine()
        let work = Space(id: UUID(), name: "Work", colour: 1)
        mac.spaceList = [Space.first(), work]
        let sync = await joined(mac, engine)
        let ahead = Date(timeIntervalSinceNow: 3600)
        let old = json([Space.first(), work].map(ICloudMerge.forCloud))
        sync.arrived("spaces", data: old, at: ahead, fields: nil)
        let fresh = Space(id: UUID(), name: "New", colour: 4)
        mac.spaceList.append(fresh)
        sync.publish()
        sync.arrived("spaces", data: old, at: ahead, fields: nil)
        XCTAssertEqual(mac.spaceList.map(\.id), [Space.firstID, work.id, fresh.id])
    }

    /// One Mac: its own lists echoed back, as a fetch or a conflict hands
    /// them, never take a space made since away.
    func testOneMacsOwnEchoesKeepANewSpace() async throws {
        let mac = FakeMac(), engine = FakeEngine()
        let work = Space(id: UUID(), name: "Work", colour: 1)
        mac.spaceList = [Space.first(), work]
        let sync = await joined(mac, engine)
        let before = try XCTUnwrap(sync.outgoing("spaces"))
        sync.saved("spaces", fields: nil, data: before.data)
        let fresh = Space(id: UUID(), name: "New", colour: 4)
        mac.spaceList.append(fresh)
        sync.publish()
        sync.arrived("spaces", data: before.data, at: before.at, fields: nil)
        sync.conflict("spaces", serverData: before.data, serverAt: before.at, fields: nil)
        sync.forgetAgreedSpaces()
        sync.arrived("spaces", data: before.data, at: before.at, fields: nil)
        XCTAssertEqual(mac.spaceList.map(\.id), [Space.firstID, work.id, fresh.id])
    }

    /// A save confirmed while a newer list waits to go up: what is agreed
    /// is what that save held, not the newer list. Taken from the list here,
    /// the space only the newer one has counted as agreed, and another
    /// Mac's list without it deleted it.
    func testASaveConfirmedWhileANewerListWaitsAgreesOnWhatWasSaved() async throws {
        let mac = FakeMac(), engine = FakeEngine()
        let a = Space(id: UUID(), name: "A", colour: 1)
        mac.spaceList = [Space.first(), a]
        let sync = await joined(mac, engine)
        let sent = try XCTUnwrap(sync.outgoing("spaces")).data
        let b = Space(id: UUID(), name: "B", colour: 2)
        mac.spaceList.append(b)
        sync.publish()
        sync.saved("spaces", fields: nil, data: sent)
        var renamed = a
        renamed.name = "A2"
        sync.arrived("spaces", data: json([Space.first(), renamed].map(ICloudMerge.forCloud)),
                     at: Date(timeIntervalSinceNow: 60), fields: nil)
        XCTAssertEqual(mac.spaceList.map(\.id), [Space.firstID, a.id, b.id])
        XCTAssertEqual(mac.spaceList[1].name, "A2")
    }

    /// Joining: what is agreed is iCloud's list. A space only this Mac had
    /// isn't in iCloud yet; taken as agreed, another Mac's list written
    /// before it got there deleted it.
    func testJoiningAgreesOnICloudsListNotOnSpacesOnlyHere() async {
        let mac = FakeMac(), engine = FakeEngine()
        let a = Space(id: UUID(), name: "A", colour: 1), mine = Space(id: UUID(), name: "Mine", colour: 2)
        mac.spaceList = [Space.first(), a, mine]
        engine.cloud = [("spaces", json([Space.first(), a].map(ICloudMerge.forCloud)), Date(timeIntervalSinceNow: -60))]
        let sync = await joined(mac, engine)
        var renamed = a
        renamed.name = "A2"
        sync.arrived("spaces", data: json([Space.first(), renamed].map(ICloudMerge.forCloud)),
                     at: Date(timeIntervalSinceNow: 60), fields: nil)
        XCTAssertEqual(mac.spaceList.map(\.id), [Space.firstID, a.id, mine.id])
        XCTAssertEqual(mac.spaceList[1].name, "A2")
    }

    /// And a space deleted on another Mac after joining, one iCloud had,
    /// still goes.
    func testJoiningStillTakesADeletionOfASpaceICloudHad() async {
        let mac = FakeMac(), engine = FakeEngine()
        let a = Space(id: UUID(), name: "A", colour: 1), b = Space(id: UUID(), name: "B", colour: 2)
        mac.spaceList = [Space.first(), a, b]
        engine.cloud = [("spaces", json([Space.first(), a, b].map(ICloudMerge.forCloud)), Date(timeIntervalSinceNow: -60))]
        let sync = await joined(mac, engine)
        sync.arrived("spaces", data: json([Space.first(), a].map(ICloudMerge.forCloud)),
                     at: Date(timeIntervalSinceNow: 60), fields: nil)
        XCTAssertEqual(mac.spaceList.map(\.id), [Space.firstID, a.id])
    }

    /// Joining an iCloud with no list yet: nothing is agreed. Another Mac
    /// joining at the same time, its list up first, keeps this Mac's own
    /// space: taken as agreed, that list without it deleted it here.
    func testJoiningAnEmptyICloudAgreesOnNothing() async {
        let mac = FakeMac(), engine = FakeEngine()
        let mine = Space(id: UUID(), name: "Mine", colour: 2), theirs = Space(id: UUID(), name: "Theirs", colour: 3)
        mac.spaceList = [Space.first(), mine]
        let sync = await joined(mac, engine)
        sync.arrived("spaces", data: json([Space.first(), theirs].map(ICloudMerge.forCloud)),
                     at: Date(timeIntervalSinceNow: 60), fields: nil)
        XCTAssertEqual(Set(mac.spaceList.map(\.id)), [Space.firstID, mine.id, theirs.id])
    }

    func testMergingSpacesAgainstWhatWasAgreed() {
        let a = Space(id: UUID(), name: "A", colour: 0), b = Space(id: UUID(), name: "B", colour: 0)
        let c = Space(id: UUID(), name: "C", colour: 0), d = Space(id: UUID(), name: "D", colour: 0)
        // Agreed a, b, c; the winner deleted c and added d; the loser deleted b.
        let merged = ICloudMerge.merge(spaces: [a, b, d], [a, c], agreed: [a.id, b.id, c.id])
        XCTAssertEqual(merged.map(\.id), [a.id, d.id])
        XCTAssertEqual(ICloudMerge.merge(spaces: [a], [a, b], agreed: nil).map(\.id), [a.id, b.id], "nothing agreed: none goes")
    }

    func testAConflictKeepsTheNewer() async {
        let mac = FakeMac(), engine = FakeEngine()
        let sync = await joined(mac, engine)
        mac.shared.look = "light"
        sync.publish()
        engine.saved = []
        let ours = sync.ledger.at["settings"]!
        sync.conflict("settings", serverData: json(SharedSettings(engine: nil, custom: nil, look: "dark")),
                      serverAt: ours.addingTimeInterval(-5), fields: nil)
        XCTAssertEqual(engine.saved, ["settings"], "ours is newer: it goes up again")
        XCTAssertEqual(mac.shared.look, "light")
        engine.saved = []
        sync.conflict("settings", serverData: json(SharedSettings(engine: "google", custom: "", look: "dark")),
                      serverAt: ours.addingTimeInterval(5), fields: nil)
        XCTAssertEqual(mac.shared.look, "dark", "theirs is newer: it is taken")
        XCTAssertEqual(engine.saved, [])
    }

    // MARK: - on and off

    func testOffByDefaultAndNothingRuns() {
        let mac = FakeMac(), engine = FakeEngine()
        let sync = make(mac, engine)
        XCTAssertFalse(sync.on)
        XCTAssertFalse(sync.isScheduled)
        sync.start()
        sync.publish()
        sync.refresh()
        XCTAssertFalse(sync.isScheduled)
        XCTAssertNil(engine.sync?.engine, "no engine made")
        XCTAssertEqual(engine.fetches, 0)
        XCTAssertEqual(engine.saved, [])
        XCTAssertNil(defaults.object(forKey: ICloudSync.onKey))
    }

    func testABuildWithoutICloudCantTurnItOn() {
        let sync = make(FakeMac(), FakeEngine(), available: false)
        sync.turnOn()
        XCTAssertFalse(sync.on)
        XCTAssertFalse(sync.isScheduled)
        XCTAssertEqual(sync.summary(otherwise: "x"), "Needs a build of Search signed for iCloud")
    }

    func testTurningOffTakesOnlyThisMacsTabsAway() async {
        let mac = FakeMac(), engine = FakeEngine()
        mac.tabs = [DeviceTabs.Page(url: "https://a.example/", title: "A")]
        let sync = await joined(mac, engine)
        let key = sync.ledger.deviceKey
        sync.turnOff()
        XCTAssertEqual(engine.deleted, [key])
        XCTAssertFalse(sync.on)
        XCTAssertFalse(sync.isScheduled)
        XCTAssertNil(defaults.object(forKey: ICloudSync.onKey))
        XCTAssertEqual(sync.ledger.deviceKey, key, "the same device when it comes back")
    }

    func testADeletedZoneTurnsSyncOffAndSaysWhy() async {
        let mac = FakeMac(), engine = FakeEngine()
        mac.tabs = [DeviceTabs.Page(url: "https://a.example/", title: "A")]
        engine.cloud = [("device.PHONE", json(DeviceTabs(name: "iPhone", platform: "ios", at: Date(),
                                                         tabs: [DeviceTabs.Page(url: "https://b.example/", title: "B")])), Date())]
        let sync = await joined(mac, engine)
        mac.pinList[first] = [pin("p", "https://p.example/")]
        engine.saved = []
        sync.zoneGone()
        XCTAssertFalse(sync.on)
        XCTAssertFalse(sync.isScheduled)
        XCTAssertNil(defaults.object(forKey: ICloudSync.onKey))
        XCTAssertTrue(sync.others.isEmpty, "the other devices' tabs go with it")
        XCTAssertFalse(sync.joined)
        XCTAssertEqual(sync.summary(otherwise: "x"), ICloudSync.deletedElsewhere)
        // Nothing goes back up, now or later.
        sync.publish()
        XCTAssertEqual(engine.saved, [])
        XCTAssertEqual(engine.deleted, [])
        XCTAssertEqual(mac.pins(first).count, 1, "what is on this Mac stays")
        // Turned on again: a device joining, and the line is its own again.
        sync.turnOn()
        XCTAssertTrue(sync.on)
        XCTAssertNil(sync.offReason)
    }

    /// Until `condition`, or two seconds.
    private func until(_ condition: () -> Bool) async {
        for _ in 0..<200 where !condition() { try? await Task.sleep(nanoseconds: 10_000_000) }
    }

    /// CloudKit's crash on a real account ("Cannot await a call into
    /// CKSyncEngine from within a delegate callback"): every path that can
    /// start from a callback, or from a button, timer or menu while one
    /// runs, awaits the engine only from a detached task.
    func testNothingAwaitsTheEngineFromInsideACallback() async {
        let mac = FakeMac(), engine = FakeEngine()
        let sync = make(mac, engine)

        // Turned on: the first fetch.
        Callback.$inside.withValue(true) { sync.turnOn() }
        await until { sync.joined }
        XCTAssertTrue(sync.joined)

        // Signed out and in again, as CKSyncEngine says it: a join, so a fetch.
        let before = engine.fetches
        Callback.$inside.withValue(true) {
            sync.accountChanged(.signedOut)
            sync.accountChanged(.signedIn)
        }
        await until { sync.joined && engine.fetches > before }
        XCTAssertTrue(sync.joined, "joined again after signing in")

        // Back in front, the timer: a fetch.
        let again = engine.fetches
        Callback.$inside.withValue(true) { sync.refresh() }
        await until { engine.fetches > again }
        XCTAssertGreaterThan(engine.fetches, again)

        // Turned off: this Mac's tabs deleted and sent.
        Callback.$inside.withValue(true) { sync.turnOff() }
        await until { engine.sends > 0 }
        XCTAssertEqual(engine.sends, 1)

        // On again, then Delete Search's data from iCloud.
        Callback.$inside.withValue(true) { sync.turnOn() }
        await until { sync.joined }
        Callback.$inside.withValue(true) { sync.erase() }
        await until { engine.erased }
        XCTAssertTrue(engine.erased)

        // On again, then the zone deleted elsewhere: off, nothing awaited.
        Callback.$inside.withValue(true) { sync.turnOn() }
        await until { sync.joined }
        Callback.$inside.withValue(true) { sync.zoneGone() }
        XCTAssertFalse(sync.on)

        XCTAssertEqual(engine.awaitedInside, [], "awaited from inside a callback: CloudKit would stop the app")
    }

    func testSigningOutForgetsTheLastAccount() async {
        let mac = FakeMac(), engine = FakeEngine()
        engine.cloud = [("device.PHONE", json(DeviceTabs(name: "iPhone", platform: "ios", at: Date(),
                                                         tabs: [DeviceTabs.Page(url: "https://a.example/", title: "A")])), Date())]
        let sync = await joined(mac, engine)
        XCTAssertFalse(sync.others.isEmpty)
        sync.accountChanged(.signedOut)
        XCTAssertTrue(sync.others.isEmpty)
        XCTAssertFalse(sync.joined)
        XCTAssertTrue(sync.ledger.values.isEmpty)
    }

    // MARK: - spaces off on both Macs, homes that differ (idea 1457)

    /// The Mac mini: spaces imported (the first space replaced by the
    /// imported home, as Browser.takeArc does), then spaces turned off. Its
    /// home shows three squares and six pin folders, each with a row in it.
    private func importedMini() -> (mac: FakeMac, home: Space, other: Space, folders: [PinFolder], pins: [PinDef]) {
        let mini = FakeMac()
        let home = Space(id: UUID(), name: "Perso", colour: 1, icon: "house", sharesSignIns: true)
        let other = Space(id: UUID(), name: "Work", colour: 2, icon: "briefcase", sharesSignIns: true)
        mini.spaceList = [home, other]
        mini.homeID = home.id
        mini.spacesOn = false
        // Imported spaces switched it on; it was switched off since.
        mini.spacesSwitched = false
        let folders = (1...6).map { PinFolder(id: UUID(), name: "Folder \($0)") }
        let squares = [pin("I", "https://instagram.com/"), pin("G", "https://mail.google.com/"), pin("C", "https://calendar.google.com/")]
        let rows = folders.enumerated().map { n, folder -> PinDef in
            var def = row("r\(n)", in: folder.id)
            def.home = "https://site\(n).example/"
            return def
        }
        mini.folderList[home.id] = folders
        mini.pinList[home.id] = squares + rows
        mini.pinList[other.id] = [pin("W", "https://work.example/")]
        return (mini, home, other, folders, squares + rows)
    }

    /// The second Mac joins from what the first sent.
    private func join(_ b: FakeMac, _ eb: FakeEngine, from sa: ICloudSync, _ ea: FakeEngine) async -> ICloudSync {
        let other = "\(suite!)-b"
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: other) }
        let sb = make(b, eb, defaults: UserDefaults(suiteName: other))
        sb.turnOn()
        for key in Array(NSOrderedSet(array: ea.saved)) as! [String] {
            if let out = sa.outgoing(key) { eb.cloud.append((key, out.data, out.at)) }
        }
        ea.saved = []
        await sb.join()
        XCTAssertTrue(sb.joined)
        return sb
    }

    func testWithSpacesOffANewMacShowsTheHomeTheOtherMacShows() async throws {
        let m = importedMini(), ea = FakeEngine()
        let sa = await joined(m.mac, ea)
        XCTAssertTrue(ea.saved.contains("pins.\(m.home.id.uuidString)"))
        XCTAssertTrue(ea.saved.contains(ICloudMerge.foldersKey(m.home.id)))

        // The new MacBook Air: spaces off, its first space, nothing pinned.
        let air = FakeMac(), eb = FakeEngine()
        air.spacesOn = false
        let sb = await join(air, eb, from: sa, ea)

        // What a window shows with spaces off there: the home's pins.
        XCTAssertEqual(air.home(), m.home.id, "the home the Mini shows, and the iPhone (first in spaces)")
        XCTAssertEqual(air.pins(air.home()), m.pins, "the squares and the rows, in order")
        XCTAssertEqual(air.pinFolders(air.home()).map(\.name), m.folders.map(\.name), "the six folders")
        XCTAssertEqual(air.pins(air.home()).compactMap(\.folder), m.folders.map(\.id), "each row in its folder")
        XCTAssertFalse(air.spaceList.contains { $0.isFirst }, "the empty first space went, as an import leaves it")

        // What goes up from the Air: the spaces without it, and no empty
        // pins over the Mini's.
        let sent = try XCTUnwrap(sb.outgoing("spaces")).data
        XCTAssertEqual(try JSONDecoder().decode([Space].self, from: sent).map(\.id), [m.home.id, m.other.id])
        XCTAssertNil(sb.outgoing("pins.\(Space.firstID.uuidString)"))
        try await relay(sb, eb, to: ea)
        XCTAssertEqual(m.mac.homeID, m.home.id)
        XCTAssertEqual(m.mac.spaceList.map(\.id), [m.home.id, m.other.id], "the Mini gets no first space back")
        XCTAssertEqual(m.mac.pins(m.home.id), m.pins)

        // From then on one list: a pin added on the Air is on the Mini.
        air.pinList[m.home.id]?.append(pin("N", "https://news.example/"))
        sb.publish()
        try await relay(sb, eb, to: ea)
        XCTAssertEqual(m.mac.pins(m.home.id).last?.home, "https://news.example/")
    }

    /// A Mac that joined before this fix, spaces on then or not: the next
    /// look with spaces off puts it right.
    func testAMacThatJoinedBeforeTakesTheHomeOnItsNextLook() async throws {
        let m = importedMini(), ea = FakeEngine()
        let sa = await joined(m.mac, ea)
        let air = FakeMac(), eb = FakeEngine()
        air.spacesOn = true
        let sb = await join(air, eb, from: sa, ea)
        XCTAssertEqual(air.home(), Space.firstID, "spaces on: every space shows, nothing to settle")
        XCTAssertEqual(air.spaceList.map(\.id), [m.home.id, m.other.id, Space.firstID], "as a join before the fix left it")
        try await relay(sb, eb, to: ea)
        XCTAssertEqual(m.mac.spaceList.map(\.id), [m.home.id, m.other.id, Space.firstID])

        air.spacesOn = false
        sb.publish()
        XCTAssertEqual(air.home(), m.home.id)
        XCTAssertEqual(air.pins(air.home()), m.pins)
        XCTAssertEqual(air.pinFolders(air.home()).map(\.name), m.folders.map(\.name))
        try await relay(sb, eb, to: ea)
        XCTAssertEqual(m.mac.spaceList.map(\.id), [m.home.id, m.other.id], "the empty first space leaves the Mini too")
        XCTAssertEqual(m.mac.homeID, m.home.id)

        // Once: nothing more moves.
        air.adopted = []
        sb.publish()
        XCTAssertFalse(air.adopted.contains("home"))
    }

    /// Idea 1457 (2 Dec): a fresh MacBook, its spaces switch never touched
    /// (off, a new install's), joins a Mac mini that shows its spaces. The
    /// spaces came, but stayed out of sight: a window there showed one
    /// space, the Mini's Personal pins, and no spaces at all.
    func testAFreshMacShowsTheSpacesThatCame() async throws {
        let m = importedMini(), ea = FakeEngine()
        m.mac.spacesOn = true
        m.mac.spacesSwitched = true
        let sa = await joined(m.mac, ea)
        let air = FakeMac(), eb = FakeEngine()
        air.spacesOn = false
        _ = await join(air, eb, from: sa, ea)
        XCTAssertTrue(air.spacesOn, "the Mini's spaces are shown here too")
        XCTAssertEqual(air.spaceList.map(\.id), [m.home.id, m.other.id], "its own empty first space went, as an import leaves it")
        XCTAssertEqual(air.home(), m.home.id)
        XCTAssertEqual(air.pins(m.home.id), m.pins)
        XCTAssertEqual(air.pins(m.other.id), m.mac.pins(m.other.id))
    }

    /// Switched off here by hand: a choice made here stands.
    func testSpacesSwitchedOffByHandStayOff() async throws {
        let m = importedMini(), ea = FakeEngine()
        let sa = await joined(m.mac, ea)
        let air = FakeMac(), eb = FakeEngine()
        air.spacesOn = false
        air.spacesSwitched = false
        _ = await join(air, eb, from: sa, ea)
        XCTAssertFalse(air.spacesOn)
    }

    func testASingleSpaceSwitchesNoSpacesOn() async throws {
        let lone = FakeMac(), el = FakeEngine()
        lone.pinList[first] = [pin("A", "https://a.example/")]
        let sl = await joined(lone, el)
        let fresh = FakeMac(), ef = FakeEngine()
        fresh.spacesOn = false
        _ = await join(fresh, ef, from: sl, el)
        XCTAssertFalse(fresh.spacesOn, "one space: nothing to show")
    }

    func testAHomeIsOnlyTakenOverAnEmptyFirstSpaceSignedInAlike() {
        let top = Space(id: UUID(), name: "Perso", colour: 1, sharesSignIns: true)
        let first = Space.first()
        let holding: Set<UUID> = [top.id]
        func take(here: UUID = Space.firstID, cloud: [Space]? = nil, local: [Space]? = nil, holds: Set<UUID> = holding) -> UUID? {
            ICloudMerge.home(here: here, cloud: cloud ?? [top, first], local: local ?? [top, first], holds: { holds.contains($0) })
        }
        XCTAssertEqual(take(), top.id)
        XCTAssertNil(take(here: top.id), "a home that isn't the first space is the person's choice")
        XCTAssertNil(take(holds: [top.id, Space.firstID]), "a first space with pins of its own stays the home")
        XCTAssertNil(take(holds: []), "nothing to gain from an empty space")
        XCTAssertEqual(take(cloud: [first, top]), top.id,
                       "iCloud's first is this Mac's own empty home (it turned on first): passed over (1457, reopened)")
        XCTAssertNil(take(cloud: [first]), "iCloud's only space is this home already")
        XCTAssertNil(take(cloud: []))
        var own = top
        own.sharesSignIns = false
        XCTAssertNil(take(local: [own, first]), "a space with sign-ins of its own would open signed out")
        own.sharesSignIns = nil
        XCTAssertNil(take(local: [own, first]))
        XCTAssertNil(take(local: [first]), "not a space this Mac has")
    }

    func testWithSpacesOnTheHomeStays() async throws {
        // Every space shows: the home moves nowhere.
        let m = importedMini(), ea = FakeEngine()
        let sa = await joined(m.mac, ea)
        let air = FakeMac(), eb = FakeEngine()
        air.spacesOn = true
        let sb = await join(air, eb, from: sa, ea)
        sb.publish()
        XCTAssertEqual(air.home(), Space.firstID)
        XCTAssertEqual(air.pins(m.home.id), m.pins, "the pins are in their space")
    }

    func testAHomeWithPinsOfItsOwnStays() async throws {
        // Spaces off, pins of its own in its home: joining merges into
        // spaces as always, and the home is the one it had.
        let m = importedMini(), ea = FakeEngine()
        let sa = await joined(m.mac, ea)
        let air = FakeMac(), eb = FakeEngine()
        air.spacesOn = false
        air.pinList[Space.firstID] = [pin("o", "https://own.example/")]
        _ = await join(air, eb, from: sa, ea)
        XCTAssertEqual(air.home(), Space.firstID)
        XCTAssertEqual(air.pins(Space.firstID).map(\.letter), ["o"])
        XCTAssertTrue(air.spaceList.contains { $0.isFirst })
    }

    /// Idea 1457, reopened: Sync with iCloud off on both Macs, Search's data
    /// deleted, then on again, the MacBook first. iCloud is empty when it
    /// joins, so its own empty first space goes up as `spaces`; the Mini,
    /// joining after, adds its spaces after that one. The first in `spaces`
    /// is then the MacBook's own home, and taking "iCloud's first" moved
    /// nothing: its window, spaces off, showed an empty first space while
    /// the Mini's squares and folders sat in a space it never shows.
    func testAfterDeletingTheDataAMacTurnedOnFirstStillGetsTheHomeTheOtherShows() async throws {
        // The MacBook: spaces off, nothing pinned, on first over an empty iCloud.
        let air = FakeMac(), eb = FakeEngine()
        air.spacesOn = false
        let sb = await joined(air, eb)
        XCTAssertEqual(try JSONDecoder().decode([Space].self, from: XCTUnwrap(sb.outgoing("spaces")).data).map(\.id),
                       [Space.firstID])

        // The Mini, on second: it joins over the MacBook's records.
        let m = importedMini(), ea = FakeEngine()
        let sa = await join(m.mac, ea, from: sb, eb)
        XCTAssertEqual(m.mac.homeID, m.home.id, "the Mini's home is its own")
        let cloud = try JSONDecoder().decode([Space].self, from: XCTUnwrap(sa.outgoing("spaces")).data)
        XCTAssertEqual(cloud.map(\.id), [Space.firstID, m.home.id, m.other.id], "the MacBook's empty first space leads")

        // The MacBook's next fetch and look.
        try await relay(sa, ea, to: eb)
        XCTAssertEqual(air.pins(m.home.id), m.pins, "the Mini's pins are on the MacBook, in their space")
        sb.publish()
        XCTAssertEqual(air.home(), m.home.id, "the home the Mini shows")
        XCTAssertEqual(air.pins(air.home()), m.pins, "the squares and the rows")
        XCTAssertEqual(air.pinFolders(air.home()).map(\.name), m.folders.map(\.name), "the six folders")
        XCTAssertFalse(air.spaceList.contains { $0.isFirst }, "its empty first space went")

        // Back on the Mini: the empty first space leaves `spaces`, so the
        // iPhone shows the Mini's home too, and the Mini's home stays.
        try await relay(sb, eb, to: ea)
        XCTAssertEqual(m.mac.homeID, m.home.id)
        XCTAssertEqual(m.mac.spaceList.map(\.id), [m.home.id, m.other.id])
        XCTAssertEqual(m.mac.pins(m.home.id), m.pins, "nothing of the Mini's lost")
    }

    func testAHomeSkipsSpacesThatHoldNothingHere() {
        let empty = Space(id: UUID(), name: "Empty", colour: 3, sharesSignIns: true)
        let full = Space(id: UUID(), name: "Perso", colour: 1, sharesSignIns: true)
        let later = Space(id: UUID(), name: "Work", colour: 2, sharesSignIns: true)
        let first = Space.first()
        let local = [first, empty, full, later]
        func take(_ cloud: [Space], holds: Set<UUID>) -> UUID? {
            ICloudMerge.home(here: Space.firstID, cloud: cloud, local: local, holds: { holds.contains($0) })
        }
        XCTAssertEqual(take([first, full, later], holds: [full.id, later.id]), full.id,
                       "this Mac's own empty first space at the top is passed over")
        XCTAssertEqual(take([empty, full, later], holds: [full.id, later.id]), full.id,
                       "so is any space with nothing pinned or foldered here")
        XCTAssertEqual(take([later, full], holds: [full.id, later.id]), later.id, "otherwise iCloud's order")
        XCTAssertNil(take([first, empty], holds: []), "nothing to gain")
        var own = full
        own.sharesSignIns = false
        XCTAssertEqual(ICloudMerge.home(here: Space.firstID, cloud: [first, full, later], local: [first, own, later],
                                        holds: { $0 != Space.firstID }), later.id,
                       "a space with sign-ins of its own is passed over, not a stop")
    }

    // MARK: - pin folders, between two Macs (idea 903)

    /// What one Mac sent, handed to the other as iCloud would on its next
    /// fetch: `only`, the records whose names start so, the rest held back.
    private func relay(_ from: ICloudSync, _ sent: FakeEngine, to engine: FakeEngine, only: String? = nil,
                       at: Date = Date()) async throws {
        let keys = Array(NSOrderedSet(array: sent.saved)) as! [String]
        var held: [String] = []
        for key in keys {
            if let only, !key.hasPrefix(only) { held.append(key); continue }
            guard let out = from.outgoing(key) else { continue }
            engine.cloud.append((key, out.data, max(out.at, at)))
        }
        sent.saved = held
        try await engine.fetch()
    }

    private func row(_ letter: String, in folder: UUID?) -> PinDef {
        var def = pin(letter, "https://\(letter).example/")
        def.listed = true
        def.folder = folder
        return def
    }

    private func names(_ mac: FakeMac) -> [String] { mac.pinFolders(first).map(\.name) }
    private func folderOf(_ mac: FakeMac, _ letter: String) -> String? {
        guard let id = mac.pins(first).first(where: { $0.letter == letter })?.folder else { return nil }
        return mac.pinFolders(first).first { $0.id == id }?.name ?? "unknown"
    }

    /// Two Macs on the same iCloud, both joined, A's folder Work holding pin
    /// w and a loose pin l.
    private func twoMacs() async throws -> (a: FakeMac, ea: FakeEngine, sa: ICloudSync, b: FakeMac, eb: FakeEngine, sb: ICloudSync, work: UUID) {
        let a = FakeMac(), ea = FakeEngine(), b = FakeMac(), eb = FakeEngine()
        let work = UUID()
        a.folderList[first] = [PinFolder(id: work, name: "Work")]
        a.pinList[first] = [row("w", in: work), row("l", in: nil)]
        let sa = await joined(a, ea)
        // The other Mac's own settings.
        let other = "\(suite!)-b"
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: other) }
        let sb = make(b, eb, defaults: UserDefaults(suiteName: other))
        sb.turnOn()
        for key in Array(NSOrderedSet(array: ea.saved)) as! [String] {
            if let out = sa.outgoing(key) { eb.cloud.append((key, out.data, out.at)) }
        }
        ea.saved = []
        await sb.join()
        XCTAssertTrue(sb.joined)
        eb.saved = []
        return (a, ea, sa, b, eb, sb, work)
    }

    func testAFolderOfPinsMadeOnOneMacIsAFolderOnTheOther() async throws {
        let m = try await twoMacs()
        XCTAssertEqual(names(m.b), ["Work"], "the folder came")
        XCTAssertEqual(m.b.pinFolders(first).first?.id, m.work)
        XCTAssertEqual(folderOf(m.b, "w"), "Work", "its pin is in it")
        XCTAssertNil(folderOf(m.b, "l"), "the loose pin is loose")
        // The record: what the folder is, never how a Mac shows it.
        let sent = try XCTUnwrap(object(m.sa.outgoing(ICloudMerge.foldersKey(first))?.data) as? [[String: Any]])
        XCTAssertEqual(Set(sent[0].keys), ["id", "name"])
    }

    func testFolderColorAndNoneFollowWithoutChangingTheOtherMacsFold() async throws {
        let m = try await twoMacs()
        m.b.folderList[first]![0].collapsed = true
        for color in [2, 5, nil] {
            m.a.folderList[first]![0].color = color
            m.sa.publish()
            XCTAssertEqual(m.ea.saved, [ICloudMerge.foldersKey(first)])
            try await relay(m.sa, m.ea, to: m.eb)
            let received = try XCTUnwrap(m.b.pinFolders(first).first)
            XCTAssertEqual(received.color, color)
            XCTAssertTrue(received.collapsed)
        }
    }

    func testRenamedNestedAndDeletedFoldersFollow() async throws {
        let m = try await twoMacs()
        // Renamed on A.
        m.a.folderList[first]![0].name = "Office"
        m.sa.publish()
        XCTAssertEqual(m.ea.saved, [ICloudMerge.foldersKey(first)], "a rename is the folders record alone")
        try await relay(m.sa, m.ea, to: m.eb)
        XCTAssertEqual(names(m.b), ["Office"])
        // A folder made inside it, a pin moved into that, on A.
        let inner = UUID()
        m.a.folderList[first]!.append(PinFolder(id: inner, name: "Docs", parent: m.work))
        m.a.pinList[first]![1].folder = inner
        m.sa.publish()
        try await relay(m.sa, m.ea, to: m.eb)
        XCTAssertEqual(m.b.pinFolders(first).first { $0.id == inner }?.parent, m.work, "nested as on A")
        XCTAssertEqual(folderOf(m.b, "l"), "Docs", "a pin moved into a folder")
        // Docs taken out to the top.
        m.a.folderList[first]![1].parent = nil
        m.sa.publish()
        try await relay(m.sa, m.ea, to: m.eb)
        XCTAssertNil(m.b.pinFolders(first).first { $0.id == inner }?.parent)
        // A pin moved out of its folder.
        m.a.pinList[first]![0].folder = nil
        m.sa.publish()
        try await relay(m.sa, m.ea, to: m.eb)
        XCTAssertNil(folderOf(m.b, "w"), "a pin moved out of a folder")
        // Docs deleted on A: what it held goes up to the top, as Delete Folder does.
        let gone = PinTree.removing(inner, folders: m.a.folderList[first]!, pins: m.a.pinList[first]!)
        m.a.folderList[first] = gone.folders
        m.a.pinList[first] = gone.pins
        m.sa.publish()
        try await relay(m.sa, m.ea, to: m.eb)
        XCTAssertEqual(names(m.b), ["Office"])
        XCTAssertEqual(m.b.pins(first).count, 2, "no pin lost")
        XCTAssertNil(folderOf(m.b, "l"))
        // The last folder deleted: the record says none, and B, which has
        // it, keeps it and puts it back (idea 1608, as pins do, #1764).
        m.a.folderList[first] = []
        m.sa.publish()
        try await relay(m.sa, m.ea, to: m.eb)
        XCTAssertEqual(names(m.b), ["Office"])
        try await relay(m.sb, m.eb, to: m.ea)
        XCTAssertEqual(names(m.a), ["Office"])
        // And B's own change goes the other way.
        m.b.folderList[first]!.append(PinFolder(id: UUID(), name: "From B"))
        m.sb.publish()
        // Later than the put-back's stamp, which may be a millisecond ahead.
        try await relay(m.sb, m.eb, to: m.ea, at: Date().addingTimeInterval(1))
        XCTAssertEqual(names(m.a), ["Office", "From B"])
    }

    // MARK: - folders never lost to another device's list (ideas 1457, 1608)

    /// Idea 1457, 1 Dec: the Mac mini's folders of 3–5 rows came to a new
    /// MacBook as loose squares. The folders and each pin's folder come
    /// whole; and the MacBook, whose pinned rows were never switched, shows
    /// them as rows, so the folders are drawn.
    func testTheMacMinisFoldersReachAFreshMacBookWholeAndAsRows() async throws {
        let mini = FakeMac(), em = FakeEngine()
        var folders: [PinFolder] = []
        var pins: [PinDef] = []
        for name in ["Tech", "News", "Football", "Books", "Entertainment", "Finance"] {
            let id = UUID()
            folders.append(PinFolder(id: id, name: name))
            for n in 0..<4 { pins.append(row("\(name)\(n)", in: id)) }
        }
        mini.folderList[first] = folders
        mini.pinList[first] = [pin("I", "https://instagram.example/")] + pins
        let sm = await joined(mini, em)
        let book = FakeMac(), eb = FakeEngine()
        for key in Array(NSOrderedSet(array: em.saved)) as! [String] {
            if let out = sm.outgoing(key) { eb.cloud.append((key, out.data, out.at)) }
        }
        let other = "\(suite!)-book"
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: other) }
        let sb = make(book, eb, defaults: UserDefaults(suiteName: other))
        sb.turnOn()
        await sb.join()
        XCTAssertEqual(names(book), names(mini), "every folder came")
        XCTAssertEqual(book.pins(first).map(\.folder), mini.pins(first).map(\.folder), "each pin in its folder")
        XCTAssertEqual(book.pins(first).map(\.listed), mini.pins(first).map(\.listed), "rows stay rows, squares squares")
        XCTAssertEqual(book.rows, true, "pinned rows shown, so the folders are drawn")
        XCTAssertEqual(Set(PinTree.lines(pins: book.pins(first).filter { $0.listed == true }.map { ($0.id, $0.folder) },
                                         folders: book.pinFolders(first)).compactMap { line -> Int? in
            if case .pin(_, let depth) = line { return depth }
            return nil
        }), [1], "drawn inside their folders, none loose")
        // And what the MacBook sent at its join changes nothing on the mini.
        XCTAssertFalse(eb.saved.contains(ICloudMerge.foldersKey(first)), "nothing to send back")
        XCTAssertFalse(eb.saved.contains("pins.\(first.uuidString)"))
    }

    func testRowsSwitchedOffByHandStayOff() async throws {
        let mac = FakeMac(), engine = FakeEngine()
        mac.rows = false
        engine.cloud = [("pins.\(first.uuidString)", json([row("r", in: nil)]), Date())]
        _ = await joined(mac, engine)
        XCTAssertEqual(mac.rows, false)
    }

    func testSquaresAloneSwitchNoRowsOn() async throws {
        let squares = FakeMac(), engine = FakeEngine()
        engine.cloud = [("pins.\(first.uuidString)", json([pin("s", "https://s.example/")]), Date())]
        _ = await joined(squares, engine)
        XCTAssertNil(squares.rows, "squares alone switch nothing")
    }

    /// Idea 1608: a Mac whose own folders list is empty (a file that didn't
    /// read, a list not come yet) sends `[]` over the folders record. The
    /// Mac with the folders kept taking it, and its pins were left flat.
    func testAnEmptyFoldersListFromAnotherMacNeverErasesOurs() async throws {
        let m = try await twoMacs()
        m.b.folderList[first] = []
        m.sb.publish()
        XCTAssertTrue(m.eb.saved.contains(ICloudMerge.foldersKey(first)), "B's empty list goes up, as it did")
        try await relay(m.sb, m.eb, to: m.ea)
        XCTAssertEqual(names(m.a), ["Work"], "A keeps its folder")
        XCTAssertEqual(folderOf(m.a, "w"), "Work", "and its pin is still in it")
        XCTAssertTrue(m.ea.saved.contains(ICloudMerge.foldersKey(first)), "and puts it back")
        try await relay(m.sa, m.ea, to: m.eb)
        XCTAssertEqual(names(m.b), ["Work"], "B gets it back")
    }

    func testSeveralFoldersGoneAtOnceAreKeptButOneDeletedStillCarries() async throws {
        let m = try await twoMacs()
        let more = [PinFolder(id: UUID(), name: "Two"), PinFolder(id: UUID(), name: "Three")]
        m.a.folderList[first]! += more
        m.sa.publish()
        try await relay(m.sa, m.ea, to: m.eb)
        XCTAssertEqual(names(m.b), ["Work", "Two", "Three"])
        // B's list loses two at once: refused on A.
        m.b.folderList[first] = [more[1]]
        m.sb.publish()
        try await relay(m.sb, m.eb, to: m.ea)
        XCTAssertEqual(names(m.a), ["Work", "Two", "Three"])
        try await relay(m.sa, m.ea, to: m.eb)
        XCTAssertEqual(names(m.b), ["Work", "Two", "Three"], "and B has them back")
        // One deleted on B: carried.
        m.b.folderList[first]!.removeAll { $0.name == "Two" }
        m.sb.publish()
        try await relay(m.sb, m.eb, to: m.ea, at: Date().addingTimeInterval(1))
        XCTAssertEqual(names(m.a), ["Work", "Three"])
    }

    /// Joining over an iCloud copy of the same pins that has them loose
    /// (written by a device that doesn't know folders, or had them flat):
    /// the pins here keep their folders and rows.
    func testJoiningOverAFlatCopyOfOurPinsKeepsTheirFolders() async throws {
        let mac = FakeMac(), engine = FakeEngine()
        let work = UUID()
        let w = row("w", in: work), v = row("v", in: work)
        mac.folderList[first] = [PinFolder(id: work, name: "Work")]
        mac.pinList[first] = [w, v]
        var flatW = w, flatV = v
        flatW.listed = nil; flatW.folder = nil
        flatV.listed = nil; flatV.folder = nil
        flatV.id = UUID()  // the same page pinned elsewhere: matched by address
        engine.cloud = [("pins.\(first.uuidString)", json([flatW, flatV]), Date())]
        _ = await joined(mac, engine)
        XCTAssertEqual(mac.pins(first).count, 2)
        XCTAssertEqual(mac.pins(first).map(\.folder), [work, work], "both still in Work")
        XCTAssertEqual(mac.pins(first).map(\.listed), [true, true])
        XCTAssertEqual(names(mac), ["Work"])
    }

    func testDropsFoldersOnlyForAllOrSeveral() {
        let a = PinFolder(id: UUID(), name: "A"), b = PinFolder(id: UUID(), name: "B"), c = PinFolder(id: UUID(), name: "C")
        XCTAssertTrue(ICloudMerge.dropsFolders(theirs: [], mine: [a]))
        XCTAssertTrue(ICloudMerge.dropsFolders(theirs: [c], mine: [a, b, c]))
        XCTAssertFalse(ICloudMerge.dropsFolders(theirs: [a, b], mine: [a, b, c]))
        XCTAssertFalse(ICloudMerge.dropsFolders(theirs: [a, b, c], mine: [a]))
        XCTAssertFalse(ICloudMerge.dropsFolders(theirs: [], mine: []))
    }

    func testPinsThatComeBeforeTheirFolderWaitForIt() async throws {
        let m = try await twoMacs()
        let later = UUID()
        m.a.folderList[first]!.append(PinFolder(id: later, name: "Later"))
        m.a.pinList[first]!.append(row("x", in: later))
        m.sa.publish()
        // The pins first, the folder held back.
        try await relay(m.sa, m.ea, to: m.eb, only: "pins.")
        XCTAssertEqual(m.b.pins(first).map(\.letter), ["w", "l", "x"], "the pin is here, not lost")
        XCTAssertEqual(m.b.pins(first).last?.folder, later, "and keeps its folder's id")
        XCTAssertEqual(folderOf(m.b, "x"), "unknown", "a folder not here yet: drawn at the top")
        // B writes its pins meanwhile: the folder's id goes with them.
        m.b.pinList[first]![0].name = "Renamed on B"
        m.sb.publish()
        let up = try XCTUnwrap(object(m.sb.outgoing("pins.\(first.uuidString)")?.data) as? [[String: Any]])
        XCTAssertEqual(up.last?["folder"] as? String, later.uuidString, "never stripped for a folder B doesn't have")
        XCTAssertFalse(m.eb.saved.contains(ICloudMerge.foldersKey(first)), "B doesn't write A's folders over")
        // The folder comes: the pin is in it.
        try await relay(m.sa, m.ea, to: m.eb)
        XCTAssertEqual(folderOf(m.b, "x"), "Later")
        XCTAssertEqual(names(m.b), ["Work", "Later"])
    }

    func testFoldingStaysOnEachMac() async throws {
        let m = try await twoMacs()
        m.a.folderList[first]![0].collapsed = true
        m.sa.publish()
        XCTAssertEqual(m.ea.saved, [], "folding a folder sends nothing")
        m.b.folderList[first]![0].collapsed = true
        m.a.folderList[first]![0].name = "Renamed"
        m.sa.publish()
        try await relay(m.sa, m.ea, to: m.eb)
        XCTAssertEqual(m.b.pinFolders(first).first?.name, "Renamed")
        XCTAssertEqual(m.b.pinFolders(first).first?.collapsed, true, "B's fold kept through A's rename")
    }

    func testAMacJoiningWithFoldersOfItsOwnKeepsThem() async throws {
        let mac = FakeMac(), engine = FakeEngine()
        let mine = UUID(), theirs = UUID()
        mac.folderList[first] = [PinFolder(id: mine, name: "Mine")]
        mac.pinList[first] = [row("m", in: mine)]
        engine.cloud = [(ICloudMerge.foldersKey(first), json([ICloudMerge.CloudFolder(id: theirs, name: "Theirs")]), Date()),
                        ("pins.\(first.uuidString)", json([row("t", in: theirs)]), Date())]
        let sync = await joined(mac, engine)
        XCTAssertEqual(names(mac), ["Theirs", "Mine"])
        XCTAssertEqual(folderOf(mac, "t"), "Theirs")
        XCTAssertEqual(folderOf(mac, "m"), "Mine")
        XCTAssertTrue(engine.saved.contains(ICloudMerge.foldersKey(first)), "the union goes up")
        _ = sync
    }

    func testASpaceWithNoFoldersWritesNoFolderRecord() async {
        let mac = FakeMac(), engine = FakeEngine()
        mac.pinList[first] = [pin("a", "https://a.example/")]
        let sync = await joined(mac, engine)
        XCTAssertFalse(engine.saved.contains(ICloudMerge.foldersKey(first)))
        XCTAssertNil(sync.outgoing(ICloudMerge.foldersKey(first)))
    }

    /// A Mac still on 1.0.16 kept the pinfolders record it couldn't read
    /// (canonical: "kept, never applied"). Updated, it merges it in on its
    /// first launch, before anything goes up: neither its own folders nor
    /// the other Mac's are written over.
    func testAMacUpdatedFrom1016TakesTheFoldersItSetAside() async throws {
        let theirs = UUID(), mine = UUID()
        var old = ICloudLedger()
        old.joined = true
        old.folders = nil
        let record = json([ICloudMerge.CloudFolder(id: theirs, name: "From A")])
        old.values[ICloudMerge.foldersKey(first)] = ICloudMerge.canonical(record)
        old.at[ICloudMerge.foldersKey(first)] = Date(timeIntervalSinceNow: -60)
        // As 1.0.16 wrote it: no "folders" key at all.
        var written = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(old)) as? [String: Any])
        XCTAssertNil(written["folders"])
        written["folders"] = nil
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("icloud-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: file) }
        try JSONSerialization.data(withJSONObject: written).write(to: file)

        let mac = FakeMac(), engine = FakeEngine()
        mac.folderList[first] = [PinFolder(id: mine, name: "Mine")]
        defaults.set(true, forKey: ICloudSync.onKey)
        let sync = ICloudSync(local: mac, defaults: defaults, file: file, available: true) { owner, _ in
            engine.sync = owner
            return engine
        }
        sync.start()
        await until { sync.ledger.folders == true }
        XCTAssertTrue(sync.joined, "an old ledger still reads")
        XCTAssertEqual(names(mac), ["From A", "Mine"])
        await until { engine.saved.contains(ICloudMerge.foldersKey(first)) }
        let up = try XCTUnwrap(object(sync.outgoing(ICloudMerge.foldersKey(first))?.data) as? [[String: Any]])
        XCTAssertEqual(up.compactMap { $0["name"] as? String }, ["From A", "Mine"])
        sync.turnOff()
    }

    /// What a Mac on 1.0.16 does with the new record, as its code reads it:
    /// a record name it doesn't know is kept as it came, never applied,
    /// never written; its pins, folder ids and all, read as before.
    func testARecordNameABuildDoesntKnowIsKeptAndLeftAlone() async throws {
        let mac = FakeMac(), engine = FakeEngine()
        let sync = await joined(mac, engine)
        engine.saved = []
        let data = Data(#"[{"id":"\#(UUID().uuidString)","name":"X"}]"#.utf8)
        sync.arrived("somethingnew.\(first.uuidString)", data: data, at: Date(), fields: nil)
        XCTAssertEqual(sync.ledger.values["somethingnew.\(first.uuidString)"], data)
        XCTAssertEqual(mac.adopted, [])
        sync.publish()
        XCTAssertEqual(engine.saved, [])
        // And a pins record whose folder ids point nowhere reads whole.
        let defs = try JSONDecoder().decode([PinDef].self, from: json([row("a", in: UUID())]))
        XCTAssertNotNil(defs.first?.folder)
    }

    // MARK: - a Mac set up from another (Migration Assistant)

    func testALedgerFromAnotherMacStartsAgainAsANewDevice() {
        var kept = ICloudLedger(mac: "aaaa")
        kept.joined = true
        kept.values["spaces"] = Data("[]".utf8)
        kept.state = Data("engine".utf8)
        XCTAssertEqual(kept.claimed(by: "aaaa"), kept, "the same Mac keeps everything")
        var older = kept
        older.mac = nil
        XCTAssertEqual(older.claimed(by: "bbbb").device, kept.device, "a ledger from before the fingerprint is this Mac's")
        XCTAssertEqual(older.claimed(by: "bbbb").mac, "bbbb")
        XCTAssertEqual(kept.claimed(by: nil), kept, "no fingerprint, nothing to tell")
        let copied = kept.claimed(by: "bbbb")
        XCTAssertNotEqual(copied.device, kept.device, "a copy gets an id of its own")
        XCTAssertFalse(copied.joined, "and joins again")
        XCTAssertNil(copied.state, "with an engine of its own")
        XCTAssertEqual(copied.mac, "bbbb")
        XCTAssertEqual(copied.folders, true)
        XCTAssertEqual(copied.fresh().mac, "bbbb", "turned off and on, it stays this Mac's")
        XCTAssertNotEqual(ThisMac.hash("X"), "X")
        XCTAssertEqual(ThisMac.hash("X").count, 16)
        XCTAssertNotNil(ThisMac.fingerprint, "IOKit tells this Mac")
    }

    func testTwoMacsWithTheSameCopiedLedgerSeeEachOther() async throws {
        // Mac A's ledger, joined, as Migration Assistant copies it to Mac B.
        let other = UUID()
        var old = ICloudLedger(mac: "mac-a")
        old.joined = true
        old.values["device.\(old.device)"] = json(DeviceTabs(name: "A", platform: "mac", at: Date(), tabs: []))
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("icloud-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: file) }
        try JSONEncoder().encode(old).write(to: file)

        // Mac B, launched with sync on: a new id, joining; B's own pins stay.
        let mac = FakeMac(), engine = FakeEngine()
        mac.pinList[first] = [pin("n", "https://notes.example/", id: other)]
        defaults.set(true, forKey: ICloudSync.onKey)
        let sync = ICloudSync(local: mac, defaults: defaults, file: file, available: true, mac: "mac-b") { owner, _ in
            engine.sync = owner
            return engine
        }
        sync.start()
        XCTAssertNotEqual(sync.ledger.device, old.device)
        XCTAssertEqual(sync.ledger.mac, "mac-b")
        XCTAssertNotNil(sync.others[old.device], "A's tabs are another Mac's, not B's own")
        await until { sync.joined }
        XCTAssertEqual(mac.pins(first).map(\.id), [other], "this Mac's pins stay")
        await until { engine.saved.contains(sync.ledger.deviceKey) }
        XCTAssertFalse(engine.deleted.contains("device.\(old.device)"), "Mac A's tabs are left alone")
        // Kept on disk, so the next launch is B again.
        await until { (try? JSONDecoder().decode(ICloudLedger.self, from: Data(contentsOf: file)))?.device == sync.ledger.device }
        sync.turnOff()

        // Mac A itself keeps its id.
        let fileA = FileManager.default.temporaryDirectory.appendingPathComponent("icloud-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: fileA) }
        try JSONEncoder().encode(old).write(to: fileA)
        defaults.set(true, forKey: ICloudSync.onKey)
        let a = ICloudSync(local: FakeMac(), defaults: defaults, file: fileA, available: true, mac: "mac-a") { owner, _ in
            engine.sync = owner
            return engine
        }
        a.start()
        XCTAssertEqual(a.ledger.device, old.device)
        XCTAssertTrue(a.joined)
        a.turnOff()
        // A pair cloned before the fingerprint parts with off and on.
        a.turnOn()
        XCTAssertNotEqual(a.ledger.device, old.device)
        XCTAssertEqual(a.ledger.mac, "mac-a")
        a.turnOff()
    }

    func testTheFolderSyncsIdIsThisMacsOwnToo() {
        let first = Sync.device(in: defaults, mac: "mac-a")
        XCTAssertEqual(Sync.device(in: defaults, mac: "mac-a"), first)
        XCTAssertEqual(Sync.device(in: defaults, mac: nil), first)
        let copied = Sync.device(in: defaults, mac: "mac-b")
        XCTAssertNotEqual(copied, first, "settings copied to another Mac: an id of its own")
        XCTAssertEqual(Sync.device(in: defaults, mac: "mac-b"), copied)
        defaults.removeObject(forKey: Sync.deviceMacKey)
        XCTAssertEqual(Sync.device(in: defaults, mac: "mac-c"), copied, "an id from before the fingerprint stays")
        XCTAssertEqual(defaults.string(forKey: Sync.deviceMacKey), "mac-c")
    }

    // MARK: - every account answer says why (idea 1330)

    func testCloudKitStatusesMapToTheirAccount() {
        XCTAssertEqual(ICloudSync.account(.available, signedInToICloud: true), .signedIn)
        XCTAssertEqual(ICloudSync.account(.noAccount, signedInToICloud: false), .signedOut)
        XCTAssertEqual(ICloudSync.account(.noAccount, signedInToICloud: true), .offForSearch)
        XCTAssertEqual(ICloudSync.account(.restricted, signedInToICloud: false), .restricted)
        XCTAssertEqual(ICloudSync.account(.temporarilyUnavailable, signedInToICloud: false), .needsAttention)
        XCTAssertEqual(ICloudSync.account(.couldNotDetermine, signedInToICloud: false), .unreachable)
        XCTAssertEqual(ICloudSync.account(nil, signedInToICloud: false), .unreachable, "asking failed")
    }

    func testEveryAccountAnswerSaysWhyUnderTheSwitch() async {
        let expected: [(ICloudSync.Account, String)] = [
            (.signedOut, "Sign in to iCloud in System Settings"),
            (.offForSearch, "Turn on iCloud for Search in System Settings › Apple Account › iCloud"),
            (.restricted, "iCloud is restricted on this Mac"),
            (.needsAttention, "Your Apple Account needs attention in System Settings"),
            (.unreachable, "Couldn't reach iCloud. Trying again."),
        ]
        for (state, line) in expected {
            let engine = FakeEngine()
            engine.state = state
            let sync = make(FakeMac(), engine)
            sync.retryScale = 1000 // no second try during this test
            sync.turnOn()
            await sync.join()
            await until { sync.account == state }
            XCTAssertFalse(sync.joined, "\(state)")
            XCTAssertEqual(engine.fetches, 0, "\(state): nothing fetched or written before signing in")
            XCTAssertEqual(sync.problem, line, "\(state)")
            XCTAssertEqual(sync.summary(otherwise: "off"), line, "\(state)")
            sync.turnOff()
        }
    }

    func testCouldNotReachTriesAgainGentlyThenJoins() async {
        let engine = FakeEngine()
        engine.state = .unreachable
        let sync = make(FakeMac(), engine)
        sync.retryScale = 0.001 // 30 ms, 60 ms, 120 ms…
        sync.turnOn()
        await until { sync.retries >= 1 }
        XCTAssertEqual(sync.problem, "Couldn't reach iCloud. Trying again.")
        await until { sync.retries >= 3 }
        XCTAssertEqual(sync.retryDelay, 120, "each wait longer than the last")
        XCTAssertEqual(ICloudSync.backoff(0), 30)
        XCTAssertEqual(ICloudSync.backoff(20), 900, "never more than 15 minutes")
        // Never a tight loop: one ask per wait.
        XCTAssertLessThanOrEqual(engine.accountAsks, sync.retries + 1)
        XCTAssertEqual(engine.fetches, 0)

        engine.state = .signedIn
        await until { sync.joined }
        XCTAssertTrue(sync.joined, "reached on a later try")
        XCTAssertNil(sync.problem)
        XCTAssertEqual(sync.retries, 0)
        XCTAssertNil(sync.retryDelay)
        let asks = engine.accountAsks
        try? await Task.sleep(nanoseconds: 300_000_000)
        XCTAssertEqual(engine.accountAsks, asks, "no more tries once joined")
        sync.turnOff()
    }

    func testAccountChangedAndComingBackToTheFrontJoin() async {
        let engine = FakeEngine()
        engine.state = .offForSearch
        let sync = make(FakeMac(), engine)
        sync.turnOn()
        await until { sync.account == .offForSearch }
        XCTAssertFalse(sync.joined)

        // iCloud turned on for Search in System Settings.
        engine.state = .signedIn
        NotificationCenter.default.post(name: .CKAccountChanged, object: nil)
        await until { sync.joined }
        XCTAssertTrue(sync.joined, "joined on CKAccountChanged")
        XCTAssertNil(sync.problem)
        sync.turnOff()

        // The Apple Account needed attention, sorted out while away.
        let other = FakeEngine()
        other.state = .needsAttention
        let again = make(FakeMac(), other)
        again.turnOn()
        await until { again.account == .needsAttention }
        XCTAssertEqual(again.problem, "Your Apple Account needs attention in System Settings")
        other.state = .signedIn
        NotificationCenter.default.post(name: NSApplication.didBecomeActiveNotification, object: nil)
        await until { again.joined }
        XCTAssertTrue(again.joined, "joined when the app came back to the front")
        again.turnOff()
    }

    func testICloudStartsBesideTheFolderSync() {
        // Both on make this Mac a bridge: nothing about the
        // folder sync keeps iCloud from starting or turning on.
        defaults.set(true, forKey: ICloudSync.onKey)
        let sync = make(FakeMac(), FakeEngine())
        sync.start()
        XCTAssertNotNil(sync.engine, "started")
        XCTAssertEqual(sync.summary(otherwise: "off"), "Checking iCloud…")
        let fresh = make(FakeMac(), FakeEngine(), defaults: UserDefaults(suiteName: "bridge-\(UUID().uuidString)")!)
        fresh.turnOn()
        XCTAssertTrue(fresh.on)
        XCTAssertNotNil(fresh.engine)
        sync.turnOff(); fresh.turnOff()
    }

    func testTheRowSaysWhichProfileSyncs() {
        XCTAssertNil(ICloudSync.profileLine(several: false, name: "Personal", elsewhere: false), "one profile: nothing about profiles")
        XCTAssertEqual(ICloudSync.profileLine(several: true, name: "Personal", elsewhere: false), "Syncs the Personal profile")
        XCTAssertEqual(ICloudSync.profileLine(several: true, name: "Me", elsewhere: true),
                       "Syncs the Me profile · Switch to Me to sync")
    }

    // MARK: - a big import (idea 1423)

    /// What a Zen import into Personal looks like: one folder with its
    /// subfolders and thousands of pages, each with a long address.
    private func bigImport(_ count: Int, folders: Int = 40) -> [Bookmark] {
        let per = count / folders
        let kids = (0..<folders).map { f in
            Bookmark.folder("Space \(f)", (0..<per).map { n in
                Bookmark.site("Some page title number \(f)-\(n) of a long reading list",
                              URL(string: "https://www.example.com/articles/2026/11/section-\(f)/a-fairly-long-slug-for-page-\(n)?utm_source=zen&ref=\(n)")!)
            })
        }
        return [Bookmark.folder("Zen", kids), Bookmark.site("Office Commun", URL(string: "https://officecommun.com/")!)]
    }

    func testABigImportIsPastOneRecordAndSplitsIntoPartsThatEachFit() throws {
        let tree = bigImport(6000)
        let whole = try XCTUnwrap(ICloudMerge.outgoing(tree, over: nil, shape: .bookmarks))
        XCTAssertGreaterThan(whole.count, 1_000_000, "6,000 pages with real addresses are past CloudKit's record (the bug)")
        let parts = ICloudMerge.splitBookmarks(whole)
        XCTAssertGreaterThan(parts.count, 1)
        for part in parts { XCTAssertLessThanOrEqual(part.count, ICloudMerge.recordBudget) }
        // Every part is a list of bookmarks as the iPhone has always read it.
        for part in parts { XCTAssertNotNil(try? JSONDecoder().decode([PhoneBookmark].self, from: part)) }
        // And the parts are the list again, order and all.
        let back = try XCTUnwrap(ICloudMerge.joinBookmarks(parts))
        XCTAssertEqual(try JSONDecoder().decode([Bookmark].self, from: back), tree)
        XCTAssertEqual(back, whole)
    }

    func testAListThatFitsIsTheOneRecordItAlwaysWas() throws {
        let tree = bigImport(400)
        let whole = try XCTUnwrap(ICloudMerge.outgoing(tree, over: nil, shape: .bookmarks))
        XCTAssertLessThan(whole.count, ICloudMerge.recordBudget)
        XCTAssertEqual(ICloudMerge.splitBookmarks(whole), [whole])
    }

    func testBookmarksPastOneRecordGoUpInPartsAndAnotherMacReadsThemBack() async throws {
        let mac = FakeMac(), engine = FakeEngine()
        mac.marks = bigImport(6000)
        let sync = await joined(mac, engine)
        let keys = engine.saved.filter { ICloudMerge.bookmarksPart($0) != nil }
        XCTAssertTrue(keys.contains("bookmarks") && keys.contains("bookmarks.2"), "\(keys)")
        var cloud: [(key: String, data: Data, at: Date)] = []
        for key in keys {
            let out = try XCTUnwrap(sync.outgoing(key))
            XCTAssertLessThan(out.data.count, 1_000_000, "\(key) fits a record")
            cloud.append((key, out.data, out.at))
        }
        // The other Mac, new to iCloud.
        let other = FakeMac(), otherEngine = FakeEngine()
        otherEngine.cloud = cloud
        let otherSuite = "icloud-tests-\(UUID().uuidString)"
        let otherDefaults = try XCTUnwrap(UserDefaults(suiteName: otherSuite))
        defer { otherDefaults.removePersistentDomain(forName: otherSuite) }
        let theirs = make(other, otherEngine, defaults: otherDefaults)
        theirs.turnOn()
        await theirs.join()
        XCTAssertTrue(theirs.joined)
        XCTAssertEqual(other.marks, mac.marks, "all of it, in order")
        XCTAssertFalse(otherEngine.saved.contains { ICloudMerge.bookmarksPart($0) != nil }, "nothing echoed")
        // No echo here either.
        engine.saved = []
        sync.publish()
        XCTAssertTrue(engine.saved.filter { ICloudMerge.bookmarksPart($0) != nil }.isEmpty)
    }

    func testBookmarksThatShrinkDeleteTheirLaterParts() async throws {
        let mac = FakeMac(), engine = FakeEngine()
        mac.marks = bigImport(6000)
        let sync = await joined(mac, engine)
        XCTAssertNotNil(sync.ledger.values["bookmarks.2"])
        mac.marks = [Bookmark.site("One", URL(string: "https://one.example/")!)]
        engine.saved = []
        sync.publish()
        XCTAssertEqual(engine.saved.filter { ICloudMerge.bookmarksPart($0) != nil }, ["bookmarks"])
        XCTAssertTrue(engine.deleted.contains("bookmarks.2"))
        XCTAssertNil(sync.ledger.values["bookmarks.2"])
    }

    func testAnIPhoneReadingOnlyTheFirstPartStillReadsTheShapes() throws {
        let whole = try XCTUnwrap(ICloudMerge.outgoing(bigImport(6000), over: nil, shape: .bookmarks))
        let first = try XCTUnwrap(ICloudMerge.splitBookmarks(whole).first)
        let list = try JSONDecoder().decode([PhoneBookmark].self, from: first)
        XCTAssertEqual(list.first?.title, "Zen")
        XCTAssertFalse(list.first?.children?.isEmpty ?? true)
    }

    /// The import itself, through the real code: Zen's bookmarks taken
    /// into a Personal list post the saved notification, and what that
    /// leaves goes up as a record.
    func testAnImportIntoPersonalPostsTheSavedNotificationAndGoesUp() async throws {
        let store = Bookmarks(file: "idea1423-\(UUID().uuidString).json")
        defer { store.retire() }
        let mac = FakeMac(), engine = FakeEngine()
        let sync = await joined(mac, engine)
        engine.saved = []
        var posted = 0
        let token = NotificationCenter.default.addObserver(forName: Bookmarks.saved, object: store, queue: nil) { _ in
            MainActor.assumeIsolated { posted += 1; mac.marks = store.roots }
        }
        defer { NotificationCenter.default.removeObserver(token) }

        let zen = bigImport(6000)[0].children ?? []
        XCTAssertEqual(store.takeNoting(zen, from: "Zen").added, 6000)
        XCTAssertEqual(posted, 1, "takeNoting saves, so sync hears of it")
        sync.publish()
        XCTAssertTrue(engine.saved.contains("bookmarks"))
        XCTAssertTrue(engine.saved.contains("bookmarks.2"), "past one record: in parts, not dropped")

        // The file import (bookmarks HTML, Safari export) is another way in.
        let more = [Bookmark.site("Another", URL(string: "https://another.example/")!)]
        _ = try await store.takeFile(more, from: "HTML", control: ImportFile.Control())
        XCTAssertEqual(posted, 2)
        // Moving one between folders, and taking an import back out.
        let id = try XCTUnwrap(store.roots.last?.id)
        store.move(id, into: store.roots.first?.id)
        XCTAssertEqual(posted, 3)
        store.withdraw([id])
        XCTAssertEqual(posted, 4)
    }

    // MARK: the line when something can't go up

    func testARecordThatCantGoUpSaysWhichAndWhy() {
        let big = ICloudSync.upload("bookmarks.2", failed: CKError(.limitExceeded))
        XCTAssertEqual(big, "Couldn\u{2019}t send bookmarks: too big for iCloud to take in one piece")
        XCTAssertTrue(ICloudSync.upload("pins.\(first.uuidString)", failed: CKError(.permissionFailure))?.hasPrefix("Couldn\u{2019}t send pins") == true)
        XCTAssertNotNil(ICloudSync.upload("settings", failed: CKError(.internalError)), "nothing is a quiet default")
        XCTAssertNil(ICloudSync.upload("bookmarks", failed: CKError(.networkFailure)), "the engine tries these again itself")
        XCTAssertNil(ICloudSync.upload("bookmarks", failed: CKError(.serviceUnavailable)))
    }

    /// iCloud full as this Mac joined: CKSyncEngine drops a save it won't
    /// retry, so the spaces never went, and with the open tabs going up
    /// later Settings said all was well. The other Mac showed one space.
    func testSpacesICloudRefusedGoUpLaterAndReachTheOtherMac() async throws {
        let a = FakeMac(), ea = FakeEngine()
        let design = Space(id: UUID(), name: "design", colour: 1, sharesSignIns: true)
        let ai = Space(id: UUID(), name: "AI", colour: 2, sharesSignIns: true)
        a.spaceList = [Space.first(), design, ai]
        a.tabs = [.init(url: "https://a.example/", title: "A")]
        let sa = await joined(a, ea)
        XCTAssertTrue(ea.saved.contains("spaces"))
        // Refused, all of it; then only the open tabs go through.
        ea.saved = []
        sa.failed("Couldn\u{2019}t send spaces: your iCloud is full", ["spaces"])
        sa.saved(sa.ledger.deviceKey, fields: nil)
        sa.sent()
        XCTAssertNotNil(sa.problem, "the spaces still aren't in iCloud")

        sa.refresh()
        for _ in 0..<200 where !ea.saved.contains("spaces") { try await Task.sleep(nanoseconds: 10_000_000) }
        XCTAssertTrue(ea.saved.contains("spaces"), "offered again, though nothing changed here")
        XCTAssertFalse(ea.saved.contains(sa.ledger.deviceKey), "what is in iCloud isn't sent again")

        let b = FakeMac(), eb = FakeEngine()
        _ = await join(b, eb, from: sa, ea)
        XCTAssertEqual(b.spaceList.map(\.name), ["Personal", "design", "AI"])

        for key in sa.ledger.unsent ?? [] { sa.saved(key, fields: nil) }
        sa.sent()
        XCTAssertNil(sa.problem)
        XCTAssertEqual(sa.ledger.unsent, [])
    }

    func testARefusedRecordIsOfferedAgainAtMostEveryQuarterHour() async {
        let engine = FakeEngine()
        let sync = await joined(FakeMac(), engine)
        engine.saved = []
        let now = Date()
        sync.resend(now: now)
        XCTAssertTrue(engine.saved.contains("spaces"))
        engine.saved = []
        sync.resend(now: now.addingTimeInterval(60))
        XCTAssertEqual(engine.saved, [])
        // Still with the engine, which tries again by itself: left to it.
        engine.waiting = Set(sync.ledger.values.keys)
        sync.resend(now: now.addingTimeInterval(1000))
        XCTAssertEqual(engine.saved, [])
        engine.waiting = []
        sync.resend(now: now.addingTimeInterval(1000))
        XCTAssertTrue(engine.saved.contains("spaces"))
    }

    /// A newer list offered while a save was on its way isn't confirmed by it.
    func testASaveOfAnOlderValueConfirmsNothing() async throws {
        let mac = FakeMac(), engine = FakeEngine()
        let sync = await joined(mac, engine)
        let old = try XCTUnwrap(sync.outgoing("spaces")).data
        mac.spaceList.append(Space(id: UUID(), name: "design", colour: 1))
        sync.publish()
        sync.saved("spaces", fields: nil, data: old)
        XCTAssertEqual(sync.ledger.unsent?.contains("spaces"), true)
        sync.saved("spaces", fields: nil, data: try XCTUnwrap(sync.outgoing("spaces")).data)
        XCTAssertEqual(sync.ledger.unsent?.contains("spaces"), false)
    }

    /// Another device's version taken: nothing of ours left to send for it.
    func testAVersionTakenIsNotSentBack() async {
        let engine = FakeEngine()
        let sync = await joined(FakeMac(), engine)
        engine.saved = []
        sync.arrived("settings", data: json(SharedSettings(engine: "bing", custom: "", suggest: "", look: "dark")),
                     at: Date().addingTimeInterval(60), fields: nil)
        sync.resend()
        XCTAssertFalse(engine.saved.contains("settings"))
    }

    /// A ledger from before `unsent`: what iCloud never had, or had only in
    /// an older version, is found by the server's own dates.
    func testAnOlderLedgerFindsWhatNeverWentUp() {
        var ledger = ICloudLedger()
        let saved = Date(timeIntervalSince1970: 1000), key = "pins.\(UUID().uuidString)"
        for name in ["spaces", "settings", key, "bookmarks", "device.OTHER", "newer.thing"] {
            ledger.values[name] = Data("[]".utf8)
            ledger.at[name] = saved.addingTimeInterval(-10)
            ledger.fields[name] = Data(name.utf8)
        }
        XCTAssertEqual(ledger.unconfirmed { _ in saved }, [])
        ledger.at["spaces"] = saved.addingTimeInterval(500)
        ledger.fields[key] = nil
        ledger.fields["bookmarks"] = nil
        ledger.fields["device.OTHER"] = nil
        ledger.fields["newer.thing"] = nil
        XCTAssertEqual(ledger.unconfirmed { _ in saved }, ["spaces", key])
    }

    /// Bookmarks refused before `unsent` was kept: told by what iCloud has.
    func testAnOlderLedgerFindsBookmarksThatNeverWentUp() {
        var ledger = ICloudLedger()
        ledger.values["bookmarks"] = Data("[1]".utf8)
        XCTAssertEqual(ledger.unconfirmed { _ in nil }, [])
        ledger.bookmarks = BookmarkSync(agreed: ["bookmarks": Data("[1]".utf8)])
        XCTAssertEqual(ledger.unconfirmed { _ in nil }, [])
        ledger.bookmarks = BookmarkSync(agreed: ["bookmarks": Data("[]".utf8)])
        XCTAssertEqual(ledger.unconfirmed { _ in nil }, ["bookmarks"])
    }

    /// Refused for good (too big): asked less and less, never in a loop.
    func testARecordRefusedForGoodIsOfferedLessAndLess() async {
        XCTAssertEqual([0, 1, 2, 3, 4, 5, 6, 500].map(ICloudSync.resendWait),
                       [900, 900, 1800, 3600, 7200, 14400, 14400, 14400])
        let engine = FakeEngine()
        let sync = await joined(FakeMac(), engine)
        engine.saved = []
        let start = Date()
        var rounds = 0
        for minute in stride(from: 0, to: 24 * 60, by: 5) {
            sync.resend(now: start.addingTimeInterval(Double(minute) * 60))
            if !engine.saved.isEmpty { rounds += 1; sync.failed("full", ["spaces"]) }
            engine.saved = []
        }
        XCTAssertLessThanOrEqual(rounds, 11)
        XCTAssertGreaterThanOrEqual(rounds, 8)
        // One refused gets in: iCloud has room, the others go soon.
        sync.saved("spaces", fields: nil)
        sync.resend(now: start.addingTimeInterval(25 * 3600))
        XCTAssertTrue(engine.saved.contains("settings"))
        XCTAssertFalse(engine.saved.contains("spaces"))
    }

    /// Offered again with the date it had: a version another device wrote
    /// since is taken in the conflict, not written over.
    func testARecordOfferedAgainNeverWinsOverANewerOne() async throws {
        let mac = FakeMac(), engine = FakeEngine()
        let id = UUID()
        mac.pinList[first] = [pin("a", "https://a.example/", id: id)]
        let sync = await joined(mac, engine)
        let key = "pins.\(first.uuidString)"
        let before = try XCTUnwrap(sync.outgoing(key)).at
        engine.saved = []
        sync.failed("full", [key])
        sync.resend(now: Date().addingTimeInterval(3600))
        XCTAssertTrue(engine.saved.contains(key))
        XCTAssertEqual(sync.outgoing(key)?.at, before)
        engine.saved = []
        let theirs = [pin("b", "https://b.example/")]
        sync.conflict(key, serverData: json(theirs), serverAt: before.addingTimeInterval(5), fields: nil)
        XCTAssertEqual(mac.pinList[first]?.map(\.letter), ["b"])
        XCTAssertFalse(engine.saved.contains(key))
        XCTAssertEqual(sync.ledger.unsent?.contains(key), false)
    }

    /// A space deleted on another Mac while ours waited isn't brought back.
    func testASpaceDeletedElsewhereStaysDeletedWhenOursIsOfferedAgain() async throws {
        let mac = FakeMac(), engine = FakeEngine()
        let gone = Space(id: UUID(), name: "gone", colour: 1, sharesSignIns: true)
        mac.spaceList = [Space.first(), gone]
        let sync = await joined(mac, engine)
        let sent = try XCTUnwrap(sync.outgoing("spaces"))
        sync.saved("spaces", fields: nil, data: sent.data)
        sync.failed("full", ["spaces"])
        engine.saved = []
        engine.cloud = [("spaces", json([ICloudMerge.forCloud(Space.first())]), sent.at.addingTimeInterval(5))]
        sync.refresh()
        for _ in 0..<200 where mac.spaceList.count > 1 { try await Task.sleep(nanoseconds: 10_000_000) }
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(mac.spaceList.map(\.id), [first])
        XCTAssertFalse(engine.saved.contains("spaces"))
    }

    /// A newer version this Search can't read isn't written over.
    func testAVersionThatCantBeReadIsNotWrittenOver() async {
        let engine = FakeEngine()
        let sync = await joined(FakeMac(), engine)
        engine.saved = []
        sync.conflict("settings", serverData: Data("{\"engine\":7}".utf8), serverAt: Date().addingTimeInterval(60), fields: nil)
        sync.resend()
        XCTAssertFalse(engine.saved.contains("settings"))
        XCTAssertTrue(engine.saved.contains("spaces"))
    }

    /// A refused deletion, or a record settled since, doesn't hold the line.
    func testOnlyWhatStillHasToGoHoldsTheLine() async {
        let sync = await joined(FakeMac(), FakeEngine())
        sync.failed("Couldn\u{2019}t send bookmarks: full", ["bookmarks.3"])
        XCTAssertEqual(sync.ledger.unsent?.contains("bookmarks.3"), false)
        sync.sent()
        XCTAssertNil(sync.problem)
    }

    /// Signed out, or off: nothing is offered, and nothing carries over.
    func testNothingIsOfferedAgainSignedOutOrOff() async {
        let engine = FakeEngine()
        let sync = await joined(FakeMac(), engine)
        sync.failed("full", ["spaces"])
        engine.saved = []
        sync.accountChanged(.signedOut)
        XCTAssertNil(sync.ledger.unsent)
        sync.resend()
        XCTAssertEqual(engine.saved, [])
        sync.turnOff()
        sync.resend()
        XCTAssertEqual(engine.saved, [])
    }

    func testTheLineGoesWhenRecordsGoUpAgain() async {
        let sync = await joined(FakeMac(), FakeEngine())
        sync.failed("Couldn\u{2019}t send bookmarks: too big")
        XCTAssertNotNil(sync.problem)
        sync.sent()
        XCTAssertNil(sync.problem)
    }
}
