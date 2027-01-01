import AppKit
import WebKit
import XCTest
@testable import Search

/// Folders among the pinned rows (PinFolders.swift): the files staying
/// readable both ways, what is drawn, what may go where, and Arc's nested
/// folders coming in nested. In memory only.
final class PinFoldersTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    private func def(_ letter: String, folder: UUID? = nil) -> PinDef {
        PinDef(id: UUID(), letter: letter, home: "https://\(letter.lowercased()).example/",
               title: letter, name: nil, listed: true, folder: folder)
    }

    private func folder(_ name: String, in parent: UUID? = nil, collapsed: Bool = false) -> PinFolder {
        PinFolder(id: UUID(), name: name, parent: parent, collapsed: collapsed)
    }

    // MARK: - the files

    /// pins.json and pin-folders.json exactly as 1.0.16 wrote them (idea
    /// 1608, a person updating from 1.0.16 to 1.0.24): every pin keeps its
    /// folder and every folder reads, nested and folded as it was.
    func testFilesWrittenBy1016ReadWithEveryFolder() throws {
        let space = "6B1F0A52-3C4D-4E5F-8A9B-0C1D2E3F4A5B"
        let tech = "11111111-2222-3333-4444-555555555555", inner = "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE"
        let pins = """
        {"\(space)":[{"id":"0E4B0E4B-0E4B-0E4B-0E4B-0E4B0E4B0E4B","letter":"I","home":"https://www.instagram.com/","title":"Instagram"},
        {"id":"7A2D7A2D-7A2D-7A2D-7A2D-7A2D7A2D7A2D","letter":"G","home":"https://github.com/","title":"GitHub","listed":true,"folder":"\(tech)"},
        {"id":"9C3E9C3E-9C3E-9C3E-9C3E-9C3E9C3E9C3E","letter":"V","home":"https://www.theverge.com/","title":"Verge","listed":true,"folder":"\(inner)"}]}
        """
        let folders = """
        {"\(space)":[{"id":"\(tech)","name":"Tech","collapsed":false},{"id":"\(inner)","name":"Reads","parent":"\(tech)","collapsed":true}]}
        """
        let defs = try XCTUnwrap(Pins.decode(Data(pins.utf8))?.bySpace[UUID(uuidString: space)!])
        XCTAssertEqual(defs.map(\.folder?.uuidString), [nil, tech, inner])
        XCTAssertEqual(defs.map(\.listed), [nil, true, true])
        let read = try XCTUnwrap(PinFolders.decode(Data(folders.utf8))[UUID(uuidString: space)!])
        XCTAssertEqual(read.map(\.name), ["Tech", "Reads"])
        XCTAssertEqual(read[1].parent?.uuidString, tech)
        XCTAssertEqual(read[1].collapsed, true)
        let lines = PinTree.lines(pins: defs.filter { $0.listed == true }.map { ($0.id, $0.folder) }, folders: read)
        XCTAssertEqual(lines.count, 3, "Tech, Reads, and GitHub in Tech (Verge folded away in Reads)")
        // Written again as 1.0.24 writes them: the same folders.
        let again = try XCTUnwrap(PinFolders.encode([UUID(uuidString: space)!: read]))
        XCTAssertEqual(PinFolders.decode(again)[UUID(uuidString: space)!], read)
    }

    func testAPinInNoFolderIsWrittenAsItAlwaysWas() throws {
        let data = try JSONEncoder().encode(def("A"))
        let keys = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any]).keys
        XCTAssertFalse(keys.contains("folder"))
    }

    func testAPinsFolderRoundTripsAndAnOldPinReadsAsInNone() throws {
        let f = UUID()
        let a = def("A", folder: f)
        XCTAssertEqual(try JSONDecoder().decode(PinDef.self, from: JSONEncoder().encode(a)), a)
        let old = #"{"id":"\#(UUID().uuidString)","letter":"G","home":"https://g.example/","title":"G"}"#
        XCTAssertNil(try JSONDecoder().decode(PinDef.self, from: Data(old.utf8)).folder)
    }

    func testAPinsFileWithFoldersStillReadsAsPins() throws {
        let space = UUID()
        let a = def("A", folder: UUID())
        let data = try XCTUnwrap(Pins.encode(bySpace: [space: [a]], shared: []))
        XCTAssertEqual(Pins.decode(data)?.bySpace[space], [a])
    }

    func testAFolderSavedWithoutItsStateIsOpenAtTheTop() throws {
        let id = UUID()
        let json = #"{"id":"\#(id.uuidString)","name":"Work","parent":"not an id"}"#
        let read = try JSONDecoder().decode(PinFolder.self, from: Data(json.utf8))
        XCTAssertEqual(read, PinFolder(id: id, name: "Work", parent: nil, collapsed: false))
    }

    func testFolderColorRoundTripsAndUnknownColorsStayReadable() throws {
        let id = UUID()
        var work = folder("Work")
        let plain = try JSONEncoder().encode(work)
        XCTAssertFalse(String(decoding: plain, as: UTF8.self).contains("\"color\""))
        for index in [1, 2, 3, 4, 5, 0, -1, 999] {
            work.color = index
            let data = try XCTUnwrap(PinFolders.encode([id: [work]]))
            let read = try XCTUnwrap(PinFolders.decode(data)[id]?.first)
            XCTAssertEqual(read, work)
            XCTAssertEqual(read.paletteIndex, (1...5).contains(index) ? index : nil)
        }
        let malformed = #"{"id":"\#(work.id)","name":"Work","color":"blue"}"#
        let recovered = try JSONDecoder().decode(PinFolder.self, from: Data(malformed.utf8))
        XCTAssertEqual(recovered.name, "Work")
        XCTAssertNil(recovered.color)
    }

    func testASpaceWhoseFoldersDontReadLosesNoOtherSpace() throws {
        let good = UUID(), bad = UUID()
        let work = folder("Work")
        let encoded = try XCTUnwrap(PinFolders.encode([good: [work]]))
        var top = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        top[bad.uuidString] = [["name": 3]]
        top["not a space"] = []
        let read = PinFolders.decode(try JSONSerialization.data(withJSONObject: top))
        XCTAssertEqual(read, [good: [work]])
    }

    func testSharingAPinTakesItOutOfItsFolder() {
        let a = def("A", folder: UUID())
        let moved = Pins.share(a.id, own: [a], shared: [])
        XCTAssertNil(moved.shared.first?.folder)
    }

    // MARK: - what is drawn

    func testFoldersComeFirstThenPinsEachFolderFollowedByWhatItHolds() {
        let work = folder("Work"), docs = folder("Docs", in: work.id)
        let a = def("A"), b = def("B", folder: work.id), c = def("C", folder: docs.id)
        let lines = PinTree.lines(pins: [a, b, c].map { ($0.id, $0.folder) }, folders: [work, docs])
        XCTAssertEqual(lines, [
            .folder(work, depth: 0),
            .folder(docs, depth: 1),
            .pin(c.id, depth: 2),
            .pin(b.id, depth: 1),
            .pin(a.id, depth: 0),
        ])
    }

    func testAFoldedFolderHidesWhatItHoldsButThePageYouAreOn() {
        let work = folder("Work", collapsed: true), docs = folder("Docs", in: work.id)
        let b = def("B", folder: work.id), c = def("C", folder: docs.id)
        let pins = [b, c].map { ($0.id, $0.folder) }
        XCTAssertEqual(PinTree.lines(pins: pins, folders: [work, docs]), [.folder(work, depth: 0)])
        XCTAssertEqual(PinTree.lines(pins: pins, folders: [work, docs], showing: c.id),
                       [.folder(work, depth: 0), .pin(c.id, depth: 2)])
    }

    /// Open pins stay under a folded folder (#1603): the pins kept are drawn
    /// under its heading, in the folder's order, with the page you are on.
    func testAFoldedFolderKeepsItsOpenPinsUnderItsHeading() {
        let work = folder("Work", collapsed: true)
        let b = def("B", folder: work.id), c = def("C", folder: work.id), d = def("D", folder: work.id)
        let pins = [b, c, d].map { ($0.id, $0.folder) }
        XCTAssertEqual(PinTree.lines(pins: pins, folders: [work], kept: [b.id, d.id]),
                       [.folder(work, depth: 0), .pin(b.id, depth: 1), .pin(d.id, depth: 1)])
        XCTAssertEqual(PinTree.lines(pins: pins, folders: [work], showing: c.id, kept: [d.id]),
                       [.folder(work, depth: 0), .pin(c.id, depth: 1), .pin(d.id, depth: 1)])
        // An open folder draws every pin, kept or not.
        let open = folder("Open")
        let e = def("E", folder: open.id), f = def("F", folder: open.id)
        XCTAssertEqual(PinTree.lines(pins: [e, f].map { ($0.id, $0.folder) }, folders: [open], kept: [e.id]),
                       [.folder(open, depth: 0), .pin(e.id, depth: 1), .pin(f.id, depth: 1)])
    }

    /// The open pins of a folder inside the folded one stay too, that folder
    /// folded or not: its heading goes, they are listed as the page you are
    /// on is. A folded folder inside an open one keeps its own.
    func testAFoldedFolderKeepsTheOpenPinsOfTheFoldersInside() {
        let outer = folder("Outer", collapsed: true)
        let inner = folder("Inner", in: outer.id, collapsed: true)
        let x = def("X", folder: inner.id), y = def("Y", folder: outer.id)
        let pins = [x, y].map { ($0.id, $0.folder) }
        XCTAssertEqual(PinTree.lines(pins: pins, folders: [outer, inner], kept: [x.id]),
                       [.folder(outer, depth: 0), .pin(x.id, depth: 2)])
        XCTAssertEqual(PinTree.lines(pins: pins, folders: [outer, inner], kept: [x.id, y.id]),
                       [.folder(outer, depth: 0), .pin(x.id, depth: 2), .pin(y.id, depth: 1)])
        XCTAssertEqual(PinTree.lines(pins: pins, folders: [outer, inner]), [.folder(outer, depth: 0)])
        var unfolded = inner
        unfolded.collapsed = false
        XCTAssertEqual(PinTree.lines(pins: pins, folders: [outer, unfolded], kept: [x.id]),
                       [.folder(outer, depth: 0), .pin(x.id, depth: 2)])
        var opened = outer
        opened.collapsed = false
        XCTAssertEqual(PinTree.lines(pins: pins, folders: [opened, inner], kept: [x.id]),
                       [.folder(opened, depth: 0), .folder(inner, depth: 1), .pin(x.id, depth: 2), .pin(y.id, depth: 1)])
    }

    /// Which pins a folded folder keeps in view, each way a pin comes to
    /// hold no page (Tab.keptInView): open, or put to sleep by Search, by
    /// the clock or by hand, stays; not opened since launch, or closed with
    /// ⌘W, goes back in, and comes out again once opened.
    @MainActor
    func testWhichPinsAFoldedFolderKeeps() {
        _ = NSApplication.shared
        let site = URL(string: "https://pinned.example/")!
        let work = folder("Work", collapsed: true)
        func restored(_ name: String) -> Search.Tab {
            let tab = Search.Tab()
            tab.restore(url: site, title: name)
            return tab
        }
        func awake(_ name: String) -> Search.Tab {
            let configuration = WKWebViewConfiguration()
            configuration.websiteDataStore = .nonPersistent()
            let tab = Search.Tab(configuration: configuration)
            tab.setAddressOptimistically(site)
            _ = tab.web
            return tab
        }
        let open = awake("open")
        let unopened = restored("unopened")
        let closed = restored("closed")
        closed.rest()
        let slept = awake("slept")
        slept.sleep(picture: nil)
        let sleptByHand = awake("sleptByHand")
        sleptByHand.sleep(picture: nil, showingConfirmation: true)
        let sleptThenClosed = awake("sleptThenClosed")
        sleptThenClosed.sleep(picture: nil)
        sleptThenClosed.rest()
        let reopened = awake("reopened")
        reopened.rest()
        _ = reopened.wake()
        let table: [(name: String, tab: Search.Tab, kept: Bool)] = [
            ("open", open, true), ("unopened", unopened, false), ("closed", closed, false), ("slept", slept, true),
            ("sleptByHand", sleptByHand, true), ("sleptThenClosed", sleptThenClosed, false), ("reopened", reopened, true),
        ]
        for row in table {
            row.tab.pin = String(row.name.prefix(1)).uppercased()
            row.tab.listed = true
            row.tab.pinFolder = work.id
            XCTAssertEqual(row.tab.keptInView, row.kept, row.name)
        }
        let names = Dictionary(uniqueKeysWithValues: table.map { ($0.tab.id, $0.name) })
        let rows = table.map(\.tab)
        let drawn = { (keeps: FolderKeeps, showing: Search.Tab.ID?) -> [String] in
            Browser.pinRowLines(rows, folders: [work], showing: showing, keeps: keeps).compactMap { line in
                if case .pin(let tab, 1) = line { return names[tab.id] }
                return nil
            }
        }
        XCTAssertEqual(drawn(.all, nil), ["open", "slept", "sleptByHand", "reopened"])
        XCTAssertEqual(drawn(.all, closed.id), ["open", "closed", "slept", "sleptByHand", "reopened"])
        XCTAssertFalse(Search.Tab.keptInView(asleep: true, restored: true, tucked: false))
        XCTAssertFalse(Search.Tab.keptInView(asleep: true, restored: false, tucked: true))
        XCTAssertTrue(Search.Tab.keptInView(asleep: true, restored: false, tucked: false))
        XCTAssertTrue(Search.Tab.keptInView(asleep: false, restored: false, tucked: false))
        XCTAssertFalse(Search.Tab.keptInView(asleep: false, restored: false, tucked: true),
                       "one of Search's own pages closed with ⌘W holds no page to let go of")
    }

    /// The switch off, a folded folder draws what it drew before: its
    /// heading, and under it only the page you are on, open pins or not.
    @MainActor
    func testWithTheSwitchOffAFoldedFolderIsAsBefore() {
        _ = NSApplication.shared
        let work = folder("Work", collapsed: true)
        let tabs = (0..<3).map { index -> Search.Tab in
            let configuration = WKWebViewConfiguration()
            configuration.websiteDataStore = .nonPersistent()
            let tab = Search.Tab(configuration: configuration)
            tab.setAddressOptimistically(URL(string: "https://open\(index).example/")!)
            _ = tab.web
            tab.pin = "\(index)"
            tab.listed = true
            tab.pinFolder = work.id
            return tab
        }
        XCTAssertTrue(tabs.allSatisfy(\.keptInView), "all three are open")
        let pins = { (showing: Search.Tab.ID?) -> [UUID] in
            Browser.pinRowLines(tabs, folders: [work], showing: showing).compactMap { line in
                if case .pin(let tab, _) = line { return tab.id }
                return nil
            }
        }
        XCTAssertEqual(pins(nil), [])
        XCTAssertEqual(pins(tabs[1].id), [tabs[1].id])
        XCTAssertEqual(Browser.pinRowLines(tabs, folders: [work], showing: nil, keeps: .none).count, 1, "the heading alone")
        // The same rows with the switch on: all three, so it is the switch
        // alone that keeps them folded away.
        let on = Browser.pinRowLines(tabs, folders: [work], showing: tabs[1].id, keeps: .all).compactMap { line -> UUID? in
            if case .pin(let tab, _) = line { return tab.id }
            return nil
        }
        XCTAssertEqual(on, tabs.map(\.id))
    }

    /// Off unless turned on, a line inside Peek into folded folders.
    @MainActor
    func testOpenPinsUnderAFoldedFolderIsOffAndALineOfThePeekRow() throws {
        let key = "pins.folderKeepsOpen"
        let saved = Store.settings.object(forKey: key)
        defer { Store.settings.set(saved, forKey: key) }
        Store.settings.removeObject(forKey: key)
        XCTAssertFalse(Preferences().folderKeepsOpen)
        XCTAssertNil(Store.settings.object(forKey: key), "nothing written for the default")
        Preferences().folderKeepsOpen = true
        XCTAssertTrue(Preferences().folderKeepsOpen, "turned on, it stays on")
        let line = try XCTUnwrap(SettingsIndex.item(key))
        XCTAssertEqual(line.keys, [key, "pins.folderKeepsLast"])
        XCTAssertEqual(line.within, "pins.folders")
        XCTAssertTrue(SettingsIndex.find("open pins folded folder").contains { $0.id == key })
    }

    /// Only the last used (reported by email): one pin for each folded folder
    /// in sight, subfolders counted with the one they are folded in; the page
    /// in front is its folder's. The open folder's pins don't come into it.
    func testOnlyTheLastUsedPinStaysInEachFoldedFolder() {
        let work = folder("Work", collapsed: true), inner = folder("Inner", in: work.id)
        let home = folder("Home", collapsed: true), open = folder("Open")
        let a = UUID(), b = UUID(), c = UUID(), d = UUID(), e = UUID(), loose = UUID()
        func at(_ seconds: Double) -> Date { Date(timeIntervalSinceReferenceDate: seconds) }
        let pins: [(id: UUID, folder: UUID?, looked: Date?)] = [
            (a, work.id, at(10)), (b, work.id, at(20)), (c, inner.id, at(30)), (d, home.id, at(5)), (e, open.id, at(99)), (loose, nil, at(100))]
        let folders = [work, inner, home, open]
        let all: Set<UUID> = [a, b, c, d, e, loose]
        XCTAssertEqual(PinTree.lastKept(all, pins: pins, folders: folders), [c, d])
        XCTAssertEqual(PinTree.lastKept([a, b, d], pins: pins, folders: folders), [d], "the last used of Work was closed: the one before it stays folded away")
        XCTAssertEqual(PinTree.lastKept(all, pins: pins, folders: folders, showing: a), [a, d], "the page in front")
        XCTAssertEqual(PinTree.lastKept([], pins: pins, folders: folders), [])
    }

    @MainActor
    func testTheChoiceOfOpenPinsKeepsWhatWasChosenBefore() {
        let keys = ["pins.folderKeepsOpen", "pins.folderKeepsLast"]
        let saved = keys.map { ($0, Store.settings.object(forKey: $0)) }
        defer { for (key, value) in saved { Store.settings.set(value, forKey: key) } }
        keys.forEach(Store.settings.removeObject(forKey:))
        XCTAssertEqual(Preferences().folderKeeps, .none)
        // Turned on by the switch it was until now: every open pin, still.
        Store.settings.set(true, forKey: keys[0])
        XCTAssertEqual(Preferences().folderKeeps, .all)
        Preferences().folderKeeps = .last
        XCTAssertEqual(Preferences().folderKeeps, .last)
        XCTAssertTrue(Preferences().folderKeepsOpen)
        Preferences().folderKeeps = .none
        XCTAssertFalse(Preferences().folderKeepsOpen)
        // What's New's switch turns the same one back on.
        Preferences().folderKeepsOpen = true
        XCTAssertEqual(Preferences().folderKeeps, .last)
    }

    func testAPinWhoseFolderIsGoneIsAtTheTop() {
        let a = def("A", folder: UUID())
        XCTAssertEqual(PinTree.lines(pins: [(a.id, a.folder)], folders: []), [.pin(a.id, depth: 0)])
    }

    func testOrderedPutsThePinsInTheOrderTheyAreDrawn() {
        let work = folder("Work")
        let a = def("A"), b = def("B", folder: work.id)
        XCTAssertEqual(PinTree.ordered([a, b], folders: [work]), [b, a])
    }

    // MARK: - what may go where

    func testRepeatedFolderIDsKeepTheFirstAndRowsStayInOrder() {
        let work = folder("Work"), child = folder("Notes", in: work.id)
        var duplicate = work
        duplicate.name = "Other"
        duplicate.collapsed = true
        var live = folder("Feed")
        live.feed = URL(string: "https://example.org/feed")
        let a = UUID(), b = UUID(), c = UUID(), d = UUID(), e = UUID()
        let rows: [(id: UUID, folder: UUID?)] = [
            (a, live.id), (b, work.id), (c, UUID()), (d, child.id), (e, work.id)
        ]
        XCTAssertEqual(PinTree.lines(pins: rows, folders: [child, work, duplicate, live]), [
            .folder(work, depth: 0), .folder(child, depth: 1), .pin(d, depth: 2),
            .pin(b, depth: 1), .pin(e, depth: 1), .folder(live, depth: 0),
            .pin(a, depth: 0), .pin(c, depth: 0)
        ])
        XCTAssertEqual(PinTree.lines(pins: rows, folders: []), rows.map { .pin($0.id, depth: 0) })
    }

    func testDeepestFolderFirstStillFindsTheLastAllowedParent() {
        let a = folder("A"), b = folder("B", in: a.id), c = folder("C", in: b.id)
        let d = folder("D", in: c.id), e = folder("E", in: d.id)
        let f = folder("F", in: e.id), g = folder("G", in: f.id)
        let clean = PinTree.sanitized([g, f, e, d, c, b, a])
        XCTAssertEqual(clean.prefix(3).map(\.parent), [d.id, d.id, d.id])
    }

    func testAFolderThatWouldHoldItselfOrHasNoParentGoesToTheTop() {
        var x = folder("X"), y = folder("Y")
        x.parent = y.id
        y.parent = x.id
        let lost = folder("Lost", in: UUID())
        let clean = PinTree.sanitized([x, y, lost])
        XCTAssertTrue(clean.contains { $0.parent == nil && ($0.id == x.id || $0.id == y.id) })
        XCTAssertNil(clean.first { $0.id == lost.id }?.parent)
        XCTAssertEqual(PinTree.lines(pins: [], folders: [x, y, lost]).count, 3)
    }

    func testAFolderTooDeepGoesUpToTheDeepestThatMayHoldIt() {
        let one = folder("1"), two = folder("2", in: one.id), three = folder("3", in: two.id)
        let four = folder("4", in: three.id), five = folder("5", in: four.id), six = folder("6", in: five.id)
        let clean = PinTree.sanitized([one, two, three, four, five, six])
        XCTAssertEqual(clean.first { $0.id == five.id }?.parent, four.id)
        XCTAssertEqual(clean.first { $0.id == six.id }?.parent, four.id)
        XCTAssertTrue(clean.allSatisfy { PinTree.depth(of: $0.id, in: clean) <= PinTree.maxDepth })
    }

    func testNestingStaysWithinTheLimitAndNeverInsideItself() {
        let one = folder("1"), two = folder("2", in: one.id), three = folder("3", in: two.id)
        let four = folder("4", in: three.id), five = folder("5", in: four.id)
        let other = folder("Other"), inner = folder("Inner", in: other.id)
        let all = [one, two, three, four, five, other, inner]
        XCTAssertEqual(PinTree.maxDepth, 5)
        XCTAssertTrue(PinTree.canMake(in: four.id, in: all))
        XCTAssertFalse(PinTree.canMake(in: five.id, in: all))
        XCTAssertFalse(PinTree.canMove(one.id, into: three.id, in: all))
        XCTAssertFalse(PinTree.canMove(one.id, into: one.id, in: all))
        // Other holds a level of its own: 3 + 2 fits, 4 + 2 doesn't.
        XCTAssertTrue(PinTree.canMove(other.id, into: three.id, in: all))
        XCTAssertFalse(PinTree.canMove(other.id, into: four.id, in: all))
        XCTAssertTrue(PinTree.canMove(inner.id, into: four.id, in: all))
        XCTAssertTrue(PinTree.canMove(three.id, into: nil, in: all))
    }

    func testMergedGapsKeepHeadingOrderEvenWhenFileOrderDiffers() {
        let a = def("A"), b = def("B"), c = def("C")
        var first = folder("First"), second = folder("Second"), third = folder("Third")
        first.afterPin = a.id
        second.afterPin = b.id
        third.afterPin = c.id
        let kept = PinTree.leaving([b.id, c.id], in: [a, b, c], folders: [third, second, first])
        XCTAssertEqual(kept.map(\.id), [first.id, second.id, third.id])
        XCTAssertEqual(kept.map(\.afterPin), [a.id, a.id, a.id])
    }

    /// Two Macs with the folder in two places keep and send the same list,
    /// and each still draws its own: neither writes the other's again.
    func testWhereAFolderStandsNeverChangesTheListKept() {
        var square = def("S")
        square.listed = nil
        let work = folder("Work"), docs = folder("Docs", in: work.id)
        let a = def("A"), b = def("B", folder: work.id), c = def("C", folder: docs.id), d = def("D")
        var here = work, inner = docs
        here.afterPin = a.id
        inner.afterPin = b.id
        let there = [work, docs], mine = [here, inner]
        let shownThere = PinTree.ordered([a, b, c, d], folders: there), shownHere = PinTree.ordered([a, b, c, d], folders: mine)
        XCTAssertEqual(shownThere, [c, b, a, d])
        XCTAssertEqual(shownHere, [a, b, c, d])
        let kept = PinTree.kept([square] + shownHere, folders: mine)
        XCTAssertEqual(kept, [square] + shownThere)
        XCTAssertEqual(PinTree.kept([square] + shownThere, folders: there), kept)
        XCTAssertEqual(PinTree.ordered(Array(kept.dropFirst()), folders: mine), shownHere, "drawn as it was")
    }

    func testNestedGapsStayLocalAndSurviveRemovingTheirParent() {
        let a = def("A")
        var group = folder("Group")
        group.afterPin = a.id
        let b = def("B", folder: group.id)
        let first = folder("First", in: group.id)
        var second = folder("Second", in: group.id)
        second.afterPin = b.id
        let rows = PinTree.lines(pins: [(a.id, nil), (b.id, group.id)], folders: [group, second, first])
        XCTAssertEqual(rows, [.pin(a.id, depth: 0), .folder(group, depth: 0), .folder(first, depth: 1),
                              .pin(b.id, depth: 1), .folder(second, depth: 1)])
        let after = PinTree.removing(group.id, folders: [group, second, first], pins: [a, b])
        XCTAssertEqual(after.folders.map(\.afterPin), [b.id, a.id])
        second.afterPin = a.id // No such sibling inside Group.
        XCTAssertEqual(PinTree.lines(pins: [(a.id, nil)], folders: [group, second]),
                       [.pin(a.id, depth: 0), .folder(group, depth: 0), .folder(second, depth: 1)])
    }

    func testRemovingAFolderHandsWhatItHeldToItsParent() {
        let work = folder("Work"), docs = folder("Docs", in: work.id), old = folder("Old", in: docs.id)
        let a = def("A", folder: docs.id), b = def("B", folder: work.id)
        let after = PinTree.removing(docs.id, folders: [work, docs, old], pins: [a, b])
        XCTAssertEqual(after.folders.map(\.id), [work.id, old.id])
        XCTAssertEqual(after.folders.last?.parent, work.id)
        XCTAssertEqual(after.pins.map(\.folder), [work.id, work.id])
    }

    func testCarryingAFolderTakesWhatIsSetInItToTheTopOfTheOtherSpace() {
        var work = folder("Work"), docs = folder("Docs", in: work.id)
        let deep = folder("Deep", in: docs.id)
        work.color = 2
        docs.color = 5
        let home = folder("Home"), other = folder("Other")
        let after = PinTree.carrying(work.id, from: [work, home, docs, deep], onto: [other])
        XCTAssertEqual(after.left.map(\.name), ["Home"])
        XCTAssertEqual(after.there.map(\.name), ["Other", "Work", "Docs", "Deep"])
        XCTAssertEqual(after.there.map(\.color), [nil, 2, 5, nil])
        XCTAssertNil(after.there[1].parent)
        XCTAssertEqual(after.there[2].parent, work.id)
        XCTAssertEqual(after.there[3].parent, docs.id)
    }

    func testCarryingANestedFolderPutsItAtTheTop() {
        let work = folder("Work"), docs = folder("Docs", in: work.id)
        let after = PinTree.carrying(docs.id, from: [work, docs], onto: [])
        XCTAssertEqual(after.left.map(\.name), ["Work"])
        XCTAssertEqual(after.there.map(\.name), ["Docs"])
        XCTAssertNil(after.there[0].parent)
    }

    func testCarryingKeepsFoldAndFeed() throws {
        let feed = try XCTUnwrap(URL(string: "https://example.com/feed.xml"))
        let work = folder("Work", collapsed: true)
        var live = folder("News")
        live.feed = feed
        let after = PinTree.carrying(work.id, from: [work, live], onto: [])
        XCTAssertEqual(after.there.first?.collapsed, true)
        let again = PinTree.carrying(live.id, from: [work, live], onto: [])
        XCTAssertEqual(again.there.first?.feed, feed)
    }

    func testCarryingAMissingFolderChangesNothing() {
        let work = folder("Work"), other = folder("Other")
        let after = PinTree.carrying(UUID(), from: [work], onto: [other])
        XCTAssertEqual(after.left, [work])
        XCTAssertEqual(after.there, [other])
    }

    func testAnImportMakesNoEmptyFolder() {
        let mine = folder("Mine"), work = folder("Work"), docs = folder("Docs", in: work.id), empty = folder("Empty")
        let a = def("A", folder: docs.id)
        let kept = PinTree.withoutEmpty([mine, work, docs, empty], keeping: [mine.id], pins: [a])
        XCTAssertEqual(kept.map(\.id), [mine.id, work.id, docs.id])
    }

    // MARK: - a pin let go among the rows

    /// Work (a heading) at 0–24, its pin B at 30–62, then A at 68–100.
    private func measured(_ work: PinFolder, _ b: PinDef, _ a: PinDef) -> [(line: PinTree.Line, frame: CGRect)] {
        [(.folder(work, depth: 0), CGRect(x: 0, y: 0, width: 200, height: 24)),
         (.pin(b.id, depth: 1), CGRect(x: 0, y: 30, width: 200, height: 32)),
         (.pin(a.id, depth: 0), CGRect(x: 0, y: 68, width: 200, height: 32))]
    }

    func testLetGoOverAFoldersHeadingGoesIntoIt() {
        let work = folder("Work"), b = def("B", folder: work.id), a = def("A")
        let place = PinTree.place(y: 10, lines: measured(work, b, a), folders: [b.id: work.id, a.id: nil], carrying: a.id)
        XCTAssertEqual(place, PinTree.Place(folder: work.id))
    }

    func testLetGoOverAPinGoesBesideItInItsFolder() {
        let work = folder("Work"), b = def("B", folder: work.id), a = def("A")
        let lines = measured(work, b, a)
        let folders: [UUID: UUID?] = [b.id: work.id, a.id: nil]
        XCTAssertEqual(PinTree.place(y: 35, lines: lines, folders: folders, carrying: a.id),
                       PinTree.Place(folder: work.id, anchor: b.id, after: false))
        XCTAssertEqual(PinTree.place(y: 60, lines: lines, folders: folders, carrying: a.id),
                       PinTree.Place(folder: work.id, anchor: b.id, after: true))
    }

    func testLetGoOnItselfOrBetweenLinesMovesNothing() {
        let work = folder("Work"), b = def("B", folder: work.id), a = def("A")
        let lines = measured(work, b, a)
        let folders: [UUID: UUID?] = [b.id: work.id, a.id: nil]
        XCTAssertNil(PinTree.place(y: 80, lines: lines, folders: folders, carrying: a.id))
        XCTAssertNil(PinTree.place(y: 27, lines: lines, folders: folders, carrying: a.id))
    }

    /// The carried pin is drawn under the hand, its line measured there:
    /// carried down over A, it is found over A too, and A still takes it
    /// (#1406: it came first, and nothing moved).
    func testThePinCarriedNeverHidesTheLineUnderIt() {
        let work = folder("Work"), b = def("B", folder: work.id), a = def("A")
        var lines = measured(work, b, a)
        lines[1].frame.origin.y = 66
        let folders: [UUID: UUID?] = [b.id: work.id, a.id: nil]
        XCTAssertEqual(PinTree.place(y: 90, lines: lines, folders: folders, carrying: b.id),
                       PinTree.Place(folder: nil, anchor: a.id, after: true))
        XCTAssertEqual(PinTree.place(y: 75, lines: lines, folders: folders, carrying: b.id),
                       PinTree.Place(folder: nil, anchor: a.id, after: false))
    }

    func testLetGoPastEitherEndGoesToTheTop() {
        let work = folder("Work"), b = def("B", folder: work.id), a = def("A")
        let lines = measured(work, b, a)
        let folders: [UUID: UUID?] = [b.id: work.id, a.id: nil]
        XCTAssertEqual(PinTree.place(y: 400, lines: lines, folders: folders, carrying: b.id), PinTree.Place(folder: nil))
        XCTAssertEqual(PinTree.place(y: -10, lines: lines, folders: folders, carrying: b.id),
                       PinTree.Place(folder: nil, before: work.id), "above the folder that comes first")
    }

    /// #2911: a pin let go on the top of a folder's heading goes above it.
    func testLetGoOnTheTopOfAHeadingGoesAboveTheFolder() {
        let work = folder("Work"), b = def("B", folder: work.id), a = def("A")
        let lines = measured(work, b, a)
        let folders: [UUID: UUID?] = [b.id: work.id, a.id: nil]
        XCTAssertEqual(PinTree.place(y: 5, lines: lines, folders: folders, carrying: a.id),
                       PinTree.Place(folder: nil, before: work.id))
        XCTAssertEqual(PinTree.place(y: 9, lines: lines, folders: folders, carrying: a.id), PinTree.Place(folder: work.id))
    }

    // MARK: - a folder carried by its heading

    /// Work at 0–30 holding Docs at 32–62 (its pin B at 64–94), then Home
    /// at 96–126, then the pin A at 128–158.
    private func carried(_ work: PinFolder, _ docs: PinFolder, _ home: PinFolder, _ b: PinDef, _ a: PinDef)
        -> [(line: PinTree.Line, frame: CGRect)] {
        [(.folder(work, depth: 0), CGRect(x: 0, y: 0, width: 200, height: 30)),
         (.folder(docs, depth: 1), CGRect(x: 0, y: 32, width: 200, height: 30)),
         (.pin(b.id, depth: 2), CGRect(x: 0, y: 64, width: 200, height: 30)),
         (.folder(home, depth: 0), CGRect(x: 0, y: 96, width: 200, height: 30)),
         (.pin(a.id, depth: 0), CGRect(x: 0, y: 128, width: 200, height: 30))]
    }

    func testAFolderLetGoOverAHeadingGoesBeforeItOrIntoIt() {
        let work = folder("Work"), docs = folder("Docs", in: work.id), home = folder("Home")
        let b = def("B", folder: docs.id), a = def("A")
        let lines = carried(work, docs, home, b, a)
        let all = [work, docs, home]
        let owners: [UUID: UUID?] = [b.id: docs.id, a.id: nil]
        // Home over Work's upper third: before it, at the top; lower: into it.
        XCTAssertEqual(PinTree.folderPlace(y: 4, lines: lines, folders: all, pinFolder: owners, carrying: home.id),
                       PinTree.FolderPlace(parent: nil, before: work.id))
        XCTAssertEqual(PinTree.folderPlace(y: 20, lines: lines, folders: all, pinFolder: owners, carrying: home.id),
                       PinTree.FolderPlace(parent: work.id))
        // Docs, nested, carried out over a pin at the top: to the top.
        XCTAssertEqual(PinTree.folderPlace(y: 140, lines: lines, folders: all, pinFolder: owners, carrying: docs.id),
                       PinTree.FolderPlace(parent: nil, pin: a.id))
        // Docs before Work: reordered at the top.
        XCTAssertEqual(PinTree.folderPlace(y: -5, lines: lines, folders: all, pinFolder: owners, carrying: docs.id),
                       PinTree.FolderPlace(parent: nil, before: work.id))
        // Home over B, in Docs: into Docs.
        XCTAssertEqual(PinTree.folderPlace(y: 70, lines: lines, folders: all, pinFolder: owners, carrying: home.id),
                       PinTree.FolderPlace(parent: docs.id, pin: b.id))
    }

    func testAFolderNeverGoesIntoItselfOrTooDeep() {
        let work = folder("Work"), docs = folder("Docs", in: work.id), home = folder("Home")
        let b = def("B", folder: docs.id), a = def("A")
        let lines = carried(work, docs, home, b, a)
        let owners: [UUID: UUID?] = [b.id: docs.id, a.id: nil]
        // Work over its own Docs, or a pin inside it: nothing.
        XCTAssertNil(PinTree.folderPlace(y: 50, lines: lines, folders: [work, docs, home], pinFolder: owners, carrying: work.id))
        XCTAssertNil(PinTree.folderPlace(y: 70, lines: lines, folders: [work, docs, home], pinFolder: owners, carrying: work.id))
        // Work let go where it was: it stays where it is drawn.
        let still = PinTree.folderPlace(y: 10, lines: lines, folders: [work, docs, home], pinFolder: owners, carrying: work.id)
        let kept = still.map { PinTree.moving(work.id, to: $0, in: [work, docs, home]) } ?? [work, docs, home]
        XCTAssertEqual(PinTree.lines(pins: [], folders: kept), PinTree.lines(pins: [], folders: [work, docs, home]))
        // Home holding four levels can't go into Docs (2 deep): 2 + 4 > 5.
        let inner = folder("Inner", in: home.id), deeper = folder("Deeper", in: inner.id)
        let deepest = folder("Deepest", in: deeper.id)
        let nested = [work, docs, home, inner, deeper, deepest]
        XCTAssertNil(PinTree.folderPlace(y: 50, lines: lines, folders: nested, pinFolder: owners, carrying: home.id))
        // Three levels fit: 2 + 3 = 5.
        XCTAssertEqual(PinTree.folderPlace(y: 50, lines: lines, folders: Array(nested.dropLast()), pinFolder: owners, carrying: home.id),
                       PinTree.FolderPlace(parent: docs.id))
        // Between lines: nothing.
        XCTAssertNil(PinTree.folderPlace(y: 31, lines: lines, folders: [work, docs, home], pinFolder: owners, carrying: home.id))
    }

    func testMovingAFolderReordersItAmongItsLevel() {
        let work = folder("Work"), docs = folder("Docs", in: work.id), home = folder("Home"), more = folder("More")
        let all = [work, docs, home, more]
        // More before Work.
        XCTAssertEqual(PinTree.moving(more.id, to: .init(parent: nil, before: work.id), in: all).map(\.name),
                       ["More", "Work", "Docs", "Home"])
        // Work after the top's folders.
        let last = PinTree.moving(work.id, to: .init(parent: nil), in: all)
        XCTAssertEqual(PinTree.lines(pins: [], folders: last).compactMap { line -> String? in
            if case .folder(let f, _) = line { return f.name }; return nil
        }, ["Home", "More", "Work", "Docs"])
        // Home into Work, after Docs.
        let into = PinTree.moving(home.id, to: .init(parent: work.id), in: all)
        XCTAssertEqual(into.first { $0.id == home.id }?.parent, work.id)
        XCTAssertEqual(PinTree.lines(pins: [], folders: into).compactMap { line -> String? in
            if case .folder(let f, _) = line { return f.name }; return nil
        }, ["Work", "Docs", "Home", "More"])
    }

    func testOrderedIDsOpenFoldedFolders() {
        let work = folder("Work", collapsed: true)
        let a = def("A"), b = def("B", folder: work.id)
        XCTAssertEqual(PinTree.orderedIDs([(a.id, a.folder), (b.id, b.folder)], folders: [work]), [b.id, a.id])
    }

    // MARK: - a folded folder's peek

    /// Its own pages only, the one looked at last first; one never looked
    /// at after them all, in the folder's order, as are two looked at at
    /// once. Times are made up: no clock is read.
    func testAPeekListsTheFoldersOwnPagesLookedAtLastFirst() {
        let work = folder("Work", collapsed: true), inner = folder("Inner", in: work.id)
        let ids = (0..<7).map { _ in UUID() }
        let t = Date(timeIntervalSinceReferenceDate: 0)
        let pins: [(id: UUID, folder: UUID?, looked: Date?)] = [
            (ids[0], work.id, t), (ids[1], work.id, nil), (ids[2], work.id, t.addingTimeInterval(60)),
            (ids[3], inner.id, t.addingTimeInterval(600)), (ids[4], nil, t.addingTimeInterval(900)),
            (ids[5], work.id, nil), (ids[6], work.id, t),
        ]
        XCTAssertEqual(PinTree.peek(work.id, pins: pins, folders: [work, inner]), [ids[2], ids[0], ids[6], ids[1], ids[5]])
        XCTAssertEqual(PinTree.peek(work.id, pins: Array(pins.reversed()), folders: [work, inner]), [ids[2], ids[6], ids[0], ids[5], ids[1]])
    }

    func testNoPeekForAnOpenLiveEmptyOrGoneFolder() {
        let open = folder("Open"), empty = folder("Empty", collapsed: true)
        var live = folder("Live", collapsed: true)
        live.feed = URL(string: "https://feed.example/rss")
        let pins: [(id: UUID, folder: UUID?, looked: Date?)] = [(UUID(), open.id, nil), (UUID(), live.id, nil)]
        let folders = [open, empty, live]
        XCTAssertEqual(PinTree.peek(open.id, pins: pins, folders: folders), [])
        XCTAssertEqual(PinTree.peek(live.id, pins: pins, folders: folders), [])
        XCTAssertEqual(PinTree.peek(empty.id, pins: pins, folders: folders), [])
        XCTAssertEqual(PinTree.peek(UUID(), pins: pins, folders: folders), [])
    }

    func testTheMenuListsFoldersSetInUnderTheirParents() {
        let work = folder("Work"), docs = folder("Docs", in: work.id), home = folder("Home")
        XCTAssertEqual(PinFolderMenu.entries([work, docs, home]).map(\.title), ["Work", "    Docs", "Home"])
    }

    // MARK: - Arc

    /// A StorableSidebar.json with one space whose pinned list is a page and
    /// a folder six deep, each level holding a page.
    private func arcFile() throws -> Data {
        var items: [[String: Any]] = []
        func tab(_ id: String, _ url: String) -> [String: Any] {
            ["id": id, "title": id, "data": ["tab": ["savedURL": url, "savedTitle": id]]]
        }
        func list(_ id: String, _ children: [String]) -> [String: Any] {
            ["id": id, "title": id, "childrenIds": children, "data": ["list": [:] as [String: Any]]]
        }
        items.append(["id": "pinned", "childrenIds": ["top", "L1"], "data": [:] as [String: Any]])
        items.append(tab("top", "https://top.example/"))
        items.append(list("L1", ["p1", "L2"]))
        items.append(tab("p1", "https://one.example/"))
        items.append(list("L2", ["p2", "L3"]))
        items.append(tab("p2", "https://two.example/"))
        items.append(list("L3", ["p3", "L4"]))
        items.append(tab("p3", "https://three.example/"))
        items.append(list("L4", ["p4", "L5"]))
        items.append(tab("p4", "https://four.example/"))
        items.append(list("L5", ["p5", "L6"]))
        items.append(tab("p5", "https://five.example/"))
        items.append(list("L6", ["p6"]))
        items.append(tab("p6", "https://six.example/"))
        let space: [String: Any] = ["id": "s", "title": "Work", "containerIDs": ["pinned", "pinned"]]
        let main: [String: Any] = ["spaces": ["s", space], "items": items, "topAppsContainerIDs": [] as [Any]]
        return try JSONSerialization.data(withJSONObject: ["sidebar": ["containers": [["global": [:] as [String: Any]], main]]])
    }

    func testArcsParserKeepsTheNesting() throws {
        let sidebar = try XCTUnwrap(Arc.parse(arcFile(), profile: nil))
        let pinned = try XCTUnwrap(sidebar.spaces.first?.pinned)
        XCTAssertEqual(pinned.count, 2)
        guard case .folder(let l1) = pinned[1], case .folder(let l2) = l1.items[1],
              case .folder(let l3) = l2.items[1], case .folder(let l4) = l3.items[1],
              case .folder(let l5) = l4.items[1], case .folder(let l6) = l5.items[1]
        else { return XCTFail("folders not nested: \(pinned)") }
        XCTAssertEqual([l1.title, l2.title, l3.title, l4.title, l5.title, l6.title], ["L1", "L2", "L3", "L4", "L5", "L6"])
        XCTAssertEqual(sidebar.pinnedCount, 7)
    }

    func testArcsFoldersComeInNestedToTheLimit() throws {
        let sidebar = try XCTUnwrap(Arc.parse(arcFile(), profile: nil))
        let filed = PinTree.fromArc(try XCTUnwrap(sidebar.spaces.first?.pinned), into: [])
        // L1 › … › L5; L6 is one too deep, its page goes into L5.
        XCTAssertEqual(filed.folders.map(\.name), ["L1", "L2", "L3", "L4", "L5"])
        let byName = Dictionary(uniqueKeysWithValues: filed.folders.map { ($0.name, $0) })
        XCTAssertNil(byName["L1"]?.parent)
        XCTAssertEqual(byName["L2"]?.parent, byName["L1"]?.id)
        XCTAssertEqual(byName["L3"]?.parent, byName["L2"]?.id)
        XCTAssertEqual(byName["L4"]?.parent, byName["L3"]?.id)
        XCTAssertEqual(byName["L5"]?.parent, byName["L4"]?.id)
        let where_ = Dictionary(uniqueKeysWithValues: filed.pages.map { ($0.item.url.host() ?? "", $0.folder) })
        XCTAssertEqual(where_["top.example"], .some(nil))
        XCTAssertEqual(where_["one.example"], byName["L1"]?.id)
        XCTAssertEqual(where_["two.example"], byName["L2"]?.id)
        XCTAssertEqual(where_["three.example"], byName["L3"]?.id)
        XCTAssertEqual(where_["four.example"], byName["L4"]?.id)
        XCTAssertEqual(where_["five.example"], byName["L5"]?.id)
        XCTAssertEqual(where_["six.example"], byName["L5"]?.id)
        XCTAssertEqual(filed.pages.map(\.item.url.absoluteString).first, "https://top.example/")
    }

    func testBringingArcInAgainFillsTheFoldersThereAre() throws {
        let sidebar = try XCTUnwrap(Arc.parse(arcFile(), profile: nil))
        let pinned = try XCTUnwrap(sidebar.spaces.first?.pinned)
        let first = PinTree.fromArc(pinned, into: [])
        let again = PinTree.fromArc(pinned, into: first.folders)
        XCTAssertEqual(again.folders, first.folders)
        XCTAssertEqual(again.pages.map(\.folder), first.pages.map(\.folder))
    }

    func testArcsFoldersInsideAFolderCountItsDepth() {
        let deep = folder("Deep"), deeper = folder("Deeper", in: deep.id)
        let third = folder("Third", in: deeper.id), fourth = folder("Fourth", in: third.id)
        let nodes: [ArcSidebar.Node] = [.folder(.init(title: "Arc", items: [
            .item(.init(title: "x", url: URL(string: "https://x.example/")!)),
            .folder(.init(title: "Inner", items: [.item(.init(title: "y", url: URL(string: "https://y.example/")!))])),
        ]))]
        let filed = PinTree.fromArc(nodes, into: [deep, deeper, third, fourth], parent: fourth.id)
        // Fourth is at depth 4: Arc's folder goes in at 5, and Inner's page into it.
        XCTAssertEqual(filed.folders.map(\.name), ["Deep", "Deeper", "Third", "Fourth", "Arc"])
        XCTAssertEqual(filed.folders.last?.parent, fourth.id)
        XCTAssertEqual(filed.pages.map(\.folder), [filed.folders.last?.id, filed.folders.last?.id])
    }
}
