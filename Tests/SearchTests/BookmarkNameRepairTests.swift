import XCTest
@testable import Search

/// Names emptied in 1.0.25 and 1.0.26 (#2175) given back once from the
/// history: only unnamed page bookmarks, only a list that stays on this Mac.
@MainActor
final class BookmarkNameRepairTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    private var made: [Bookmarks] = []
    private var histories: [History] = []

    override func tearDown() {
        for list in made { list.retire() }
        for history in histories { history.retire() }
        made = []
        histories = []
        super.tearDown()
    }

    private func url(_ text: String) -> URL { URL(string: text)! }
    private func page(_ title: String, _ address: String) -> Bookmark {
        Bookmark(title: title, url: address, children: nil)
    }

    private func list(_ nodes: [Bookmark]) -> Bookmarks {
        let list = Bookmarks(file: "bookmark-name-repair-\(UUID().uuidString).json")
        list.adopt(nodes)
        made.append(list)
        return list
    }

    /// Nothing read from disk: a history held in memory.
    private func history(_ visits: [(String, String, Date)] = []) -> History {
        let history = History(file: "history-name-repair-\(UUID().uuidString).json", read: { _ in nil })
        for (address, title, at) in visits { history.record(url(address), title: title, at: at) }
        histories.append(history)
        return history
    }

    private func settle(_ until: () -> Bool) {
        for _ in 0..<200 where !until() { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
    }

    private func repaired(_ list: Bookmarks, from histories: [History]) -> Int {
        var count: Int?
        BookmarkNameRepair.repair(list, from: histories) { count = $0 }
        settle { count != nil }
        return count ?? -1
    }

    private func defaults() -> UserDefaults {
        let name = "bookmark-name-repair-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        return defaults
    }

    func testOnlyUnnamedPagesTakeATitle() {
        let titles: [String: String] = [
            "https://a.example/": "Alpha",
            "https://named.example/": "From history",
            "javascript:void(0)": "Script",
        ]
        let blank = page("", "https://a.example/")
        let spaces = page("  ", "https://a.example/")
        let named = page("Mine", "https://named.example/")
        let unseen = page("", "https://unseen.example/")
        let script = page("", "javascript:void(0)")
        let folder = Bookmark.folder("", [blank])
        let names = BookmarkNameRepair.names(for: [spaces, named, unseen, script, folder]) { titles[$0.absoluteString] }
        XCTAssertEqual(names, [blank.id: "Alpha", spaces.id: "Alpha"], "inside a folder too; never a named one, a folder, or a non-page")
    }

    func testNewestTitleAcrossTheProfilesHistoriesForTheSamePage() {
        let old = Date(timeIntervalSinceNow: -86_400), new = Date(timeIntervalSinceNow: -60)
        let personal = history([("https://a.example/read#top", "Older title", old)])
        let space = history([("HTTPS://A.EXAMPLE/read", "Newer title", new), ("https://b.example/", "", new)])
        settle { personal.lastTitle(for: url("https://a.example/read")) != nil && space.lastTitle(for: url("https://a.example/read")) != nil }
        XCTAssertEqual(BookmarkNameRepair.title(for: url("https://a.example/read"), in: [personal, space]), "Newer title")
        XCTAssertNil(BookmarkNameRepair.title(for: url("https://b.example/"), in: [personal, space]), "a page seen without a title")
        XCTAssertNil(BookmarkNameRepair.title(for: url("https://a.example/other"), in: [personal, space]), "the exact page, not its site")
    }

    func testRepairWaitsForTheHistoryAndSavesOnce() {
        let history = history([("https://a.example/", "Alpha", Date()), ("https://c.example/", "Gamma", Date())])
        let blank = page("", "https://a.example/"), named = page("Beta", "https://b.example/")
        let inner = page(" ", "https://c.example/"), unseen = page("", "https://unseen.example/path")
        let list = list([blank, named, .folder("Reading", [inner]), unseen])
        var saves = 0
        let watch = NotificationCenter.default.addObserver(forName: Bookmarks.saved, object: list, queue: nil) { _ in saves += 1 }
        defer { NotificationCenter.default.removeObserver(watch) }

        XCTAssertEqual(repaired(list, from: [history]), 2)
        XCTAssertEqual(saves, 1, "one save, through the list's own, which is what sync hears")
        XCTAssertEqual(list.bookmark(blank.id)?.title, "Alpha")
        XCTAssertEqual(list.bookmark(named.id)?.title, "Beta")
        XCTAssertEqual(list.bookmark(inner.id)?.title, "Gamma")
        XCTAssertEqual(list.roots[2].title, "Reading")
        let left = list.bookmark(unseen.id)
        XCTAssertEqual(left?.title, "", "nothing in the history: left empty")
        XCTAssertEqual(left?.label, Address.pretty(url("https://unseen.example/path")), "and the list still reads it as its address")

        // Again: nothing left to do, nothing saved.
        XCTAssertEqual(repaired(list, from: [history]), 0)
        XCTAssertEqual(saves, 1)
    }

    func testANameTypedMeanwhileIsKept() {
        let blank = page("", "https://a.example/")
        let list = list([blank])
        list.update(blank.id, title: "Typed", url: nil)
        XCTAssertEqual(list.refill([blank.id: "From history"]), 0)
        XCTAssertEqual(list.bookmark(blank.id)?.title, "Typed")
    }

    func testOnceAndOnlyForListsThatStayHere() {
        let other = UUID()
        let history = history([("https://a.example/", "Alpha", Date())])
        settle { history.lastTitle(for: url("https://a.example/")) != nil }
        func lists() -> [UUID: Bookmarks] {
            [Profile.personalID: list([page("", "https://a.example/")]), other: list([page("", "https://a.example/")])]
        }
        func run(_ lists: [UUID: Bookmarks], _ defaults: UserDefaults) {
            var finished = false
            BookmarkNameRepair.atLaunch(profiles: [Profile.personalID, other], defaults: defaults,
                                        list: { lists[$0]! }, histories: { _ in [history] }, finished: { finished = true })
            settle { finished }
            XCTAssertTrue(finished)
        }
        func title(_ lists: [UUID: Bookmarks], _ id: UUID) -> String? { lists[id]!.roots.first?.title }

        // Nothing syncs: both lists, then remembered.
        let plain = defaults(), both = lists()
        run(both, plain)
        XCTAssertEqual(title(both, Profile.personalID), "Alpha")
        XCTAssertEqual(title(both, other), "Alpha")
        XCTAssertTrue(plain.bool(forKey: BookmarkNameRepair.doneKey))
        let later = lists()
        run(later, plain)
        XCTAssertEqual(title(later, Profile.personalID), "", "once: a name emptied later on purpose stays empty")

        // iCloud on: Personal's list goes there, and is left; the other's stays here.
        let icloud = defaults(), some = lists()
        icloud.set(true, forKey: ICloudSync.onKey)
        run(some, icloud)
        XCTAssertEqual(title(some, Profile.personalID), "")
        XCTAssertEqual(title(some, other), "Alpha")

        // The folder sync on: every profile's list goes there.
        let folder = defaults(), none = lists()
        folder.set("/Users/someone/Sync", forKey: Sync.folderKey)
        run(none, folder)
        XCTAssertEqual(title(none, Profile.personalID), "")
        XCTAssertEqual(title(none, other), "")
        XCTAssertTrue(folder.bool(forKey: BookmarkNameRepair.doneKey))
    }
}
