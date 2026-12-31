import Foundation
import XCTest
@testable import Search

/// Idea 1458: after a restart, three spaces with their pins, folders, groups
/// and tabs were gone. Every file that holds them is kept in Backups before
/// it is replaced, and one that doesn't read is set aside and the newest
/// copy that does is brought back, never an empty list written over it.
@MainActor
final class DataLossTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    private let files = FileManager.default

    override func setUp() {
        super.setUp()
        try? files.removeItem(at: Backups.folder)
    }

    override func tearDown() {
        try? files.removeItem(at: Backups.folder)
        super.tearDown()
    }

    private func entry(_ url: String) -> Session.Entry { Session.Entry(url: url, title: url) }

    private func row(_ count: Int) -> Session.Shape {
        Session.Shape(tabs: (0..<count).map { entry("https://site\($0).example/a/long/enough/path/to/make/the/file/grow") }, active: 0)
    }

    private func copies(_ sub: String) -> [String] {
        ((try? files.contentsOfDirectory(atPath: Backups.folder.appendingPathComponent(sub).path)) ?? []).sorted()
    }

    /// A full row written over by an empty one: the full one is kept twice,
    /// as the day's copy and as the one before it shrank.
    func testAFileReplacedIsKeptAndAShrinkIsKeptApart() throws {
        let space = UUID()
        Session.write(now: true, space: space, row(30))
        XCTAssertTrue(copies("").filter { $0.first?.isNumber == true }.isEmpty, "nothing to keep before the first write")
        Session.write(now: true, space: space, row(31))
        let day = try XCTUnwrap(copies("").first { $0.first?.isNumber == true })
        let kept = Backups.folder.appendingPathComponent(day).appendingPathComponent("session-\(space.uuidString).json")
        XCTAssertEqual(try JSONDecoder().decode(Session.Shape.self, from: Data(contentsOf: kept)).tabs.count, 30)
        // The day's copy is the first of the day: later writes leave it.
        Session.write(now: true, space: space, row(32))
        XCTAssertEqual(try JSONDecoder().decode(Session.Shape.self, from: Data(contentsOf: kept)).tabs.count, 30)
        XCTAssertTrue(copies("shrunk").isEmpty)
        // Emptied: kept apart, whatever the day's copy holds.
        Session.write(now: true, space: space, Session.Shape(tabs: [], active: 0))
        let shrunk = copies("shrunk")
        XCTAssertEqual(shrunk.count, 1)
        XCTAssertTrue(shrunk[0].hasPrefix("session-\(space.uuidString)."))
        let before = try Data(contentsOf: Backups.folder.appendingPathComponent("shrunk").appendingPathComponent(shrunk[0]))
        XCTAssertEqual(try JSONDecoder().decode(Session.Shape.self, from: before).tabs.count, 32)
        XCTAssertEqual(Session.read(space: space).tabs.count, 0, "an empty row written on purpose still reads as empty")
    }

    /// A session file cut short (a disk full, a copy interrupted): set aside,
    /// and the newest kept copy that reads comes back, not an empty row.
    func testATruncatedSessionComesBackFromItsCopy() throws {
        let space = UUID()
        Session.write(now: true, space: space, row(12))
        Session.write(now: true, space: space, row(13))
        let file = Store.file("session-\(space.uuidString).json")
        let whole = try Data(contentsOf: file)
        try whole.prefix(whole.count / 2).write(to: file)
        XCTAssertEqual(Session.read(space: space).tabs.count, 13, "what was last written, from Backups/latest")
        XCTAssertEqual(try JSONDecoder().decode(Session.Shape.self, from: Data(contentsOf: file)).tabs.count, 13,
                       "and put back in its place")
        let aside = try files.contentsOfDirectory(atPath: Store.folder.path)
            .filter { $0.hasPrefix("session-\(space.uuidString).unreadable-") }
        XCTAssertEqual(aside.count, 1, "what didn't read is set aside, not lost")
        aside.forEach { try? files.removeItem(at: Store.file($0)) }
    }

    /// No copy to go back to: an empty row, as before, and the file aside.
    func testATruncatedSessionWithNoCopyIsSetAside() throws {
        let space = UUID()
        let file = Store.file("session-\(space.uuidString).json")
        try Data(#"{"tabs":[{"url":"https://a.exa"#.utf8).write(to: file)
        XCTAssertEqual(Session.read(space: space).tabs.count, 0)
        XCTAssertFalse(files.fileExists(atPath: file.path))
        let aside = try files.contentsOfDirectory(atPath: Store.folder.path)
            .filter { $0.hasPrefix("session-\(space.uuidString).unreadable-") }
        XCTAssertEqual(aside.count, 1)
        aside.forEach { try? files.removeItem(at: Store.file($0)) }
    }

    /// spaces.json that doesn't read was every space but the first gone, in
    /// every window, then written so for good. Now its copy comes back.
    func testSpacesThatDontReadComeBackFromTheirCopy() throws {
        let file = Store.file("spaces.json")
        let had = try? Data(contentsOf: file)
        defer {
            if let had { try? had.write(to: file) } else { try? files.removeItem(at: file) }
            try? files.contentsOfDirectory(atPath: Store.folder.path)
                .filter { $0.hasPrefix("spaces.unreadable-") }
                .forEach { try? files.removeItem(at: Store.file($0)) }
        }
        let work = Space(id: UUID(), name: "Work", colour: 1), play = Space(id: UUID(), name: "Play", colour: 2)
        // No list before it: the day's copy is then this one, whatever
        // another suite left today.
        try? files.removeItem(at: file)
        Spaces.write([Space.first(), work, play])
        let more = Space(id: UUID(), name: "More", colour: 3)
        Spaces.write([Space.first(), work, play, more])
        try Data("[{\"id\":".utf8).write(to: file)
        let back = Spaces.read()
        XCTAssertEqual(back.map(\.id), [Space.firstID, work.id, play.id, more.id])
        // Without the latest copy, the day's.
        try? files.removeItem(at: Backups.folder.appendingPathComponent("latest"))
        try Data("[{\"id\":".utf8).write(to: file)
        XCTAssertEqual(Spaces.read().map(\.id), [Space.firstID, work.id, play.id])
    }

    /// A deleted space's tabs are set aside, not removed.
    func testADeletedSpacesSessionIsSetAside() throws {
        let space = UUID()
        Session.write(now: true, space: space, row(3))
        Session.erase(space: space, .bySync)
        XCTAssertFalse(files.fileExists(atPath: Store.file("session-\(space.uuidString).json").path))
        let removed = copies("removed")
        XCTAssertEqual(removed.count, 1)
        XCTAssertTrue(removed[0].hasPrefix("session-\(space.uuidString)."))
    }

    /// A space you deleted yourself: kept a week, then gone; one gone with
    /// its profile, not kept at all.
    func testASpaceYouDeletedIsKeptAWeek() throws {
        let mine = UUID(), profiles = UUID()
        Session.write(now: true, space: mine, row(3))
        Session.erase(space: mine, .byYou)
        XCTAssertEqual(copies("deleted").count, 1)
        XCTAssertTrue(copies("removed").isEmpty)
        Backups.expire(now: Date().addingTimeInterval(6 * 24 * 3600))
        XCTAssertEqual(copies("deleted").count, 1, "six days on: still there")
        Backups.expire(now: Date().addingTimeInterval(7 * 24 * 3600 + 60))
        XCTAssertTrue(copies("deleted").isEmpty, "a week on: gone")
        Session.write(now: true, space: profiles, row(3))
        Session.erase(space: profiles, .forGood)
        XCTAssertFalse(files.fileExists(atPath: Store.file("session-\(profiles.uuidString).json").path))
        XCTAssertTrue(copies("deleted").isEmpty && copies("removed").isEmpty)
    }

    /// Clearing history, from History or from an extension, and signing out
    /// of everything: Backups/ goes whole, and with it the rows set aside.
    func testClearingHistoryOrSigningOutEmptiesBackups() throws {
        let browser = Browser(record: WindowRecord())
        for clear in [{ browser.clearHistory() }, { browser.clearHistory(in: Space.firstID) }, { browser.clearSites() }] {
            let space = UUID()
            Session.write(now: true, space: space, row(3))
            Session.write(now: true, space: space, row(4))
            let aside = Store.file("session-\(space.uuidString).unreadable-1.json")
            try Data("{".utf8).write(to: aside)
            XCTAssertTrue(files.fileExists(atPath: Backups.folder.path))
            clear()
            XCTAssertFalse(files.fileExists(atPath: Backups.folder.path))
            XCTAssertFalse(files.fileExists(atPath: aside.path), "a row set aside goes too")
            try? files.removeItem(at: Store.file("session-\(space.uuidString).json"))
        }
    }

    /// A profile deleted: its spaces' copies and every copy of the shared
    /// files go; another space's stay.
    func testDeletingAProfileTakesItsBackups() throws {
        let made = Profiles.shared.add(named: "Backed up")
        let theirs = try XCTUnwrap(Spaces.read(profile: made.id).first?.id)
        let other = UUID()
        for space in [theirs, other] {
            Session.write(now: true, space: space, row(3))
            Session.write(now: true, space: space, row(4))
        }
        Spaces.write(Spaces.read())
        Spaces.write(Spaces.read())
        Profiles.shared.delete(made.id)
        Disk.drain()
        let left = (files.enumerator(atPath: Backups.folder.path)?.allObjects as? [String]) ?? []
        XCTAssertFalse(left.contains { $0.contains(theirs.uuidString) }, "\(left)")
        XCTAssertTrue(left.contains { $0.hasSuffix("session-\(other.uuidString).json") }, "\(left)")
        try? files.removeItem(at: Store.file("session-\(other.uuidString).json"))
    }

    /// pins.json that doesn't read: its copy, never pins rebuilt from the
    /// session files (which have no folders, pairs or shared pins) written
    /// over it.
    func testRecoverFindsTheNewestCopyThatReads() throws {
        let file = Store.file("pins.json")
        let had = try? Data(contentsOf: file)
        defer {
            if let had { try? had.write(to: file) } else { try? files.removeItem(at: file) }
            try? files.contentsOfDirectory(atPath: Store.folder.path)
                .filter { $0.hasPrefix("pins.unreadable-") }
                .forEach { try? files.removeItem(at: Store.file($0)) }
        }
        let space = UUID()
        let pin = PinDef(id: UUID(), letter: "m", home: "https://mail.example/", title: "Mail", folder: UUID())
        let good = try XCTUnwrap(Pins.encode(bySpace: [space: [pin]], shared: []))
        try good.write(to: file)
        Backups.before(replacing: file, with: 2)
        try Data("{\"oops".utf8).write(to: file)
        let data = try XCTUnwrap(Store.recover(file) { Pins.decode($0) != nil })
        XCTAssertEqual(Pins.decode(data)?.bySpace[space], [pin])
        XCTAssertEqual(Pins.decode(try Data(contentsOf: file))?.bySpace[space], [pin])
    }

    /// Idea 1608: pin-folders.json gone (not unreadable: gone) while its
    /// copies are kept. It was read as no folders, every pin drawn loose,
    /// and the next change wrote that over: brought back, as pins.json is.
    func testPinFoldersGoneComeBackFromTheirCopy() throws {
        let file = Store.file("pin-folders.json")
        let had = try? Data(contentsOf: file)
        defer { if let had { try? had.write(to: file) } else { try? files.removeItem(at: file) } }
        let space = UUID()
        let work = PinFolder(id: UUID(), name: "Work"), news = PinFolder(id: UUID(), name: "News", collapsed: true)
        let good = try XCTUnwrap(PinFolders.encode([space: [work, news]]))
        try good.write(to: file)
        Backups.wrote(file, good)
        try files.removeItem(at: file)
        XCTAssertEqual(PinFolders.read(file)[space], [work, news])
        XCTAssertEqual(PinFolders.decode(try Data(contentsOf: file))[space], [work, news], "and put back on disk")
        // Never there, no copy: no folders, nothing made up.
        try files.removeItem(at: file)
        try? files.removeItem(at: Backups.folder)
        XCTAssertEqual(PinFolders.read(file), [:])
        XCTAssertFalse(files.fileExists(atPath: file.path))
    }

    /// The day's copy can be older and still read (an empty list from the
    /// morning): what was last written comes first.
    func testTheLatestWinsOverAnOlderDayCopy() throws {
        let space = UUID()
        Session.write(now: true, space: space, Session.Shape(tabs: [], active: 0))
        Session.write(now: true, space: space, row(4))
        Session.write(now: true, space: space, row(6))
        let file = Store.file("session-\(space.uuidString).json")
        try Data("{".utf8).write(to: file)
        XCTAssertEqual(Session.read(space: space).tabs.count, 6)
        try? files.contentsOfDirectory(atPath: Store.folder.path)
            .filter { $0.hasPrefix("session-\(space.uuidString).unreadable-") }
            .forEach { try? files.removeItem(at: Store.file($0)) }
        try? files.removeItem(at: file)
    }

    /// `file` as macOS can hand it over for a moment: there, and refusing to
    /// be read.
    private func locked(_ file: URL, _ body: () throws -> Void) rethrows {
        try? files.setAttributes([.posixPermissions: 0], ofItemAtPath: file.path)
        defer { try? files.setAttributes([.posixPermissions: 0o644], ofItemAtPath: file.path) }
        try body()
    }

    private func sweepAside(_ stem: String) {
        ((try? files.contentsOfDirectory(atPath: Store.folder.path)) ?? [])
            .filter { $0.hasPrefix("\(stem).unreadable-") }
            .forEach { try? files.removeItem(at: Store.file($0)) }
    }

    /// A row that is there but can't be read was read as no row at all, and
    /// the next save put the empty one in its place: the kept copy comes
    /// back instead.
    func testASessionThatCantBeReadIsNotAnEmptyOne() throws {
        let space = UUID()
        Session.write(now: true, space: space, row(9))
        let file = Store.file("session-\(space.uuidString).json")
        defer { sweepAside("session-\(space.uuidString)"); try? files.removeItem(at: file) }
        locked(file) {
            XCTAssertEqual(Session.read(space: space).tabs.count, 9)
        }
        XCTAssertEqual(Session.read(space: space).tabs.count, 9)
        // Never there: an empty row, and nothing made up.
        XCTAssertEqual(Session.read(space: UUID()).tabs.count, 0)
    }

    /// The list of spaces and the list of profiles the same: unread, every
    /// profile's windows opened on Personal, their spaces gone.
    func testSpacesAndProfilesThatCantBeReadAreNotNone() throws {
        let made = Profiles.shared.add(named: "Work")
        defer {
            Profiles.shared.delete(made.id)
            sweepAside("spaces")
            sweepAside("profiles")
        }
        let more = Space(id: UUID(), name: "Clients", colour: 2)
        Spaces.write(Spaces.read(profile: made.id) + [more], profile: made.id)
        locked(Store.file("spaces.json")) {
            XCTAssertEqual(Spaces.read(profile: made.id).map(\.name), ["Work", "Clients"])
        }
        locked(Store.file("profiles.json")) {
            XCTAssertEqual(Profiles.read().map(\.name), ["Personal", "Work"])
        }
    }

    /// Another profile's window, brought back at launch. Its tabs are in its
    /// profile's session files, written as they change; its line in
    /// windows.json has a copy from the last time a window moved. After a
    /// crash or a forced quit that copy is the older one, and it was written
    /// over the files: a space filled since came back as it was before.
    func testAnotherProfilesWindowComesBackWithItsNewestTabs() throws {
        let made = Profiles.shared.add(named: "Work")
        let space = made.home
        var line = WindowRecord(space: space)
        line.rows = [space.uuidString: Session.Shape(tabs: [], active: 0)]
        let was = Browsers.all.map(ObjectIdentifier.init)
        defer {
            Profiles.shared.delete(made.id)
            try? files.removeItem(at: Store.file("windows.json"))
        }
        Session.write(now: true, space: space, row(7))
        Disk.drain()
        try JSONEncoder().encode([WindowRecord(), line]).write(to: Store.file("windows.json"))
        Browsers.restore()
        let window = try XCTUnwrap(Browsers.all.first { !was.contains(ObjectIdentifier($0)) && $0.profileID == made.id })
        XCTAssertTrue(window.usesFiles)
        XCTAssertEqual(window.tabs.filter { !$0.isBlank }.count, 7)
        XCTAssertEqual(Session.read(space: space).tabs.count, 7)
    }

    /// The window you were last in comes back in front. The oldest did: over
    /// another profile's at the same frame, that one's tabs all looked gone.
    func testTheWindowLastInFrontComesBackInFront() throws {
        var lines = [WindowRecord(), WindowRecord(), WindowRecord()]
        XCTAssertEqual(Browsers.inFront(lines), 0, "written before it was kept: the oldest")
        lines[2].front = true
        let read = try JSONDecoder().decode([WindowRecord].self, from: JSONEncoder().encode(lines))
        XCTAssertEqual(Browsers.inFront(read), 2)
        let first = Browser(record: WindowRecord()), second = Browser(record: WindowRecord())
        Browsers.register(first)
        Browsers.register(second)
        defer { Browsers.discard(second); Browsers.discard(first) }
        Front.shared.set(second)
        XCTAssertNil(Browsers.record(of: first, rows: false).front)
        XCTAssertEqual(Browsers.record(of: second, rows: false).front, true)
    }

    /// Its files missing, the line's copy is what there is.
    func testAnotherProfilesWindowFillsInAMissingFile() throws {
        let made = Profiles.shared.add(named: "Work")
        let space = made.home
        var line = WindowRecord(space: space)
        line.rows = [space.uuidString: row(4)]
        defer {
            Profiles.shared.delete(made.id)
            try? files.removeItem(at: Store.file("windows.json"))
        }
        Disk.drain()
        try JSONEncoder().encode([WindowRecord(), line]).write(to: Store.file("windows.json"))
        Browsers.restore()
        XCTAssertEqual(Session.read(space: space).tabs.count, 4)
    }

    /// Its file there but not reading, with no copy (Clear History took
    /// them): the line's copy again, not an empty row.
    func testAnotherProfilesWindowFillsInAFileThatDoesntRead() throws {
        let window = try relaunch(file: Data(#"{"tabs":[{"url":"htt"#.utf8), line: row(4), copies: false)
        XCTAssertEqual(window.tabs.filter { !$0.isBlank }.count, 4)
    }

    /// Every tab closed on purpose: a line from before doesn't bring them back.
    func testAnotherProfilesWindowEmptiedStaysEmpty() throws {
        let window = try relaunch(file: JSONEncoder().encode(Session.Shape(tabs: [], active: 0)), line: row(4), copies: true)
        XCTAssertEqual(window.tabs.filter { !$0.isBlank }.count, 0)
    }

    /// A space deleted, or a profile gone, since windows.json was written:
    /// nothing of theirs comes back.
    func testALineOfADeletedSpaceBringsNothingBack() throws {
        let made = Profiles.shared.add(named: "Work")
        let gone = UUID(), profileGone = UUID()
        var line = WindowRecord(space: made.home), other = WindowRecord(space: profileGone)
        let theirs = "https://\(gone.uuidString.lowercased()).example/"
        let row = Session.Shape(tabs: [entry(theirs + "1"), entry(theirs + "2")], active: 0)
        line.rows = [gone.uuidString: row]
        other.rows = [profileGone.uuidString: row]
        let was = Browsers.all.map(ObjectIdentifier.init)
        try JSONEncoder().encode([WindowRecord(), line, other]).write(to: Store.file("windows.json"))
        Browsers.restore()
        let came = Browsers.all.filter { !was.contains(ObjectIdentifier($0)) }
        defer {
            Profiles.shared.delete(made.id)
            came.forEach { if $0.profileID != made.id { Browsers.discard($0) } }
            try? files.removeItem(at: Store.file("windows.json"))
        }
        for space in [gone, profileGone] {
            XCTAssertFalse(files.fileExists(atPath: Store.file("session-\(space.uuidString).json").path))
        }
        XCTAssertEqual(came.count, 2)
        // Personal's own may be there: the window of the profile gone is its.
        for tab in came.flatMap({ $0.tabs + $0.parkedTabs }) {
            XCTAssertFalse((tab.pending ?? tab.address)?.absoluteString.hasPrefix(theirs) == true)
        }
    }

    /// Two windows of one profile: the first reads the files, the second
    /// keeps its own line's row, and neither takes the other's.
    func testTwoWindowsOfAProfileKeepTheirOwnTabs() throws {
        let made = Profiles.shared.add(named: "Work")
        let space = made.home
        var one = WindowRecord(space: space), two = WindowRecord(space: space)
        one.rows = [space.uuidString: row(1)]
        two.rows = [space.uuidString: row(3)]
        defer {
            Profiles.shared.delete(made.id)
            try? files.removeItem(at: Store.file("windows.json"))
        }
        Session.write(now: true, space: space, row(7))
        Disk.drain()
        try JSONEncoder().encode([WindowRecord(), one, two]).write(to: Store.file("windows.json"))
        Browsers.restore()
        let came = Browsers.all.filter { $0.profileID == made.id }
        XCTAssertEqual(came.map { $0.tabs.filter { !$0.isBlank }.count }, [7, 3])
        XCTAssertEqual(came.map(\.usesFiles), [true, false])
        XCTAssertEqual(Session.read(space: space).tabs.count, 7)
    }

    /// A window of a profile of its own, brought back over `file`.
    private func relaunch(file data: Data, line row: Session.Shape, copies: Bool) throws -> Browser {
        let made = Profiles.shared.add(named: "Work")
        let space = made.home
        var line = WindowRecord(space: space)
        line.rows = [space.uuidString: row]
        addTeardownBlock { @MainActor [self] in
            Profiles.shared.delete(made.id)
            sweepAside("session-\(space.uuidString)")
            try? files.removeItem(at: Store.file("windows.json"))
        }
        if copies { Session.write(now: true, space: space, row) }
        Disk.drain()
        try data.write(to: Store.file("session-\(space.uuidString).json"))
        let was = Browsers.all.map(ObjectIdentifier.init)
        try JSONEncoder().encode([WindowRecord(), line]).write(to: Store.file("windows.json"))
        Browsers.restore()
        return try XCTUnwrap(Browsers.all.first { !was.contains(ObjectIdentifier($0)) && $0.profileID == made.id })
    }

    /// Saved before last time's windows are back (a launch kept away for a
    /// link's small window): the one last in front is still the one.
    func testASaveBeforeTheOthersAreBackKeepsTheFrontOne() {
        var first = WindowRecord(), stored = [WindowRecord(), WindowRecord(), WindowRecord()]
        first.front = true
        stored[2].front = true
        let saved = Browsers.carried([first], over: stored)
        XCTAssertEqual(saved.map(\.id), [first.id, stored[1].id, stored[2].id])
        XCTAssertEqual(Browsers.inFront(saved), 2)
        stored[2].front = nil
        XCTAssertEqual(Browsers.inFront(Browsers.carried([first], over: stored)), 0)
    }

    /// No room on the disk to put the copy back: the list still comes from
    /// it, every time it is read, and the file that didn't read stays, so it
    /// is never taken for no list at all.
    func testACopyThatCantBePutBackIsStillRead() throws {
        let file = Store.file("windows.json")
        defer {
            try? files.removeItem(at: file)
            sweepAside("windows")
        }
        let lines = [WindowRecord(), WindowRecord()]
        let latest = Backups.folder.appendingPathComponent("latest", isDirectory: true)
        try files.createDirectory(at: latest, withIntermediateDirectories: true)
        try JSONEncoder().encode(lines).write(to: latest.appendingPathComponent("windows.json"))
        Disk.drain()
        try Data("[".utf8).write(to: file)
        // As a full disk has it: a file can be renamed, and none written.
        var limit = rlimit()
        getrlimit(RLIMIT_FSIZE, &limit)
        let handler = signal(SIGXFSZ, SIG_IGN)
        var none = limit
        none.rlim_cur = 0
        setrlimit(RLIMIT_FSIZE, &none)
        let read = (0..<2).map { _ in Browsers.read().map(\.id) }
        setrlimit(RLIMIT_FSIZE, &limit)
        signal(SIGXFSZ, handler)
        XCTAssertEqual(read, [lines.map(\.id), lines.map(\.id)])
        XCTAssertEqual(try Data(contentsOf: file), Data("[".utf8), "left as it is until there is room")
        XCTAssertEqual(Browsers.read().map(\.id), lines.map(\.id))
        XCTAssertNotEqual(try Data(contentsOf: file), Data("[".utf8), "then put back")
    }

    /// Hundreds of tabs: what launch reads twice stays far under a frame's
    /// notice, and no file there costs no waiting.
    func testReadingAtLaunchIsQuick() {
        let space = UUID()
        Session.write(now: true, space: space, row(800))
        defer { try? files.removeItem(at: Store.file("session-\(space.uuidString).json")) }
        let start = Date()
        XCTAssertTrue(Session.holds(space))
        let held = Date().timeIntervalSince(start)
        print("800 tabs held in \(held * 1000) ms")
        XCTAssertLessThan(held, 0.5)
        let none = Date()
        for _ in 0..<50 { XCTAssertFalse(Session.holds(UUID())) }
        XCTAssertLessThan(Date().timeIntervalSince(none), 1, "no retry for a file that isn't there")
    }

    /// Only the files that hold the browser's shape, and only in its folder.
    func testOnlyTheShapeFilesAreKept() {
        for name in ["spaces.json", "pins.json", "pin-folders.json", "windows.json", "profiles.json",
                     "session.json", "session-\(UUID().uuidString).json"] {
            XCTAssertTrue(Backups.keeps(name), name)
        }
        for name in ["history.json", "bookmarks.json", "icloud.json", "downloads.json"] {
            XCTAssertFalse(Backups.keeps(name), name)
        }
        let elsewhere = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("spaces.json")
        try? Data("[]".utf8).write(to: elsewhere)
        Backups.before(replacing: elsewhere, with: 0)
        XCTAssertTrue(copies("").isEmpty)
        try? files.removeItem(at: elsewhere)
    }

    /// A write killed half way (kill -9, a power cut) never leaves the file
    /// half written: it goes beside it and is renamed into place.
    func testAWriteNeverLandsHalfWritten() throws {
        let space = UUID()
        Session.write(now: true, space: space, row(5))
        let file = Store.file("session-\(space.uuidString).json")
        // What a write killed before its rename leaves: a stray beside it.
        let stray = Store.folder.appendingPathComponent(".session-\(space.uuidString).json.99999.writing")
        try Data(#"{"tabs":["#.utf8).write(to: stray)
        XCTAssertEqual(Session.read(space: space).tabs.count, 5)
        try? files.removeItem(at: stray)
        try? files.removeItem(at: file)
    }
}
