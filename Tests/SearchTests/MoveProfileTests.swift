import AppKit
import XCTest
@testable import Search

/// A space, or tabs, moved to another profile (MoveProfile.swift): what goes,
/// what stays, and what the files say at every step. No page is loaded, so
/// no WebKit store is made; Tests/move_profile.py has the cookies.
@MainActor
final class MoveProfileTests: XCTestCase {
    private var browsers: [Browser] = []
    private var other: Profile!
    private var spacesBefore: [Space] = []
    private var restore: (() -> Void)?

    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    override func setUp() async throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let prefs = Shared.prefs
        let was = (prefs.usesSpaces, prefs.usesTabGroups, prefs.spaceRoutes, prefs.mirrorsTabs)
        restore = { (prefs.usesSpaces, prefs.usesTabGroups, prefs.spaceRoutes, prefs.mirrorsTabs) = was }
        prefs.usesSpaces = true
        prefs.usesTabGroups = true
        prefs.mirrorsTabs = false
        spacesBefore = Spaces.read()
        other = Profiles.shared.add(named: "Job")
    }

    override func tearDown() async throws {
        for browser in browsers { Browsers.discard(browser) }
        browsers = []
        Profiles.shared.delete(other.id)
        Profiles.shared.rehome(Profile.personalID, to: Space.firstID)
        for space in Spaces.read() where !spacesBefore.contains(where: { $0.id == space.id }) { Pins.forget(space.id) }
        Spaces.write(spacesBefore)
        restore?()
    }

    private func entry(_ path: String, group: UUID? = nil, pin: PinDef? = nil) -> Session.Entry {
        Session.Entry(url: "https://\(path).example/", title: path, pin: pin?.letter, home: pin?.home,
                      groupID: group, pinID: pin?.id, listed: pin?.listed)
    }

    private func pin(_ letter: String, folder: UUID? = nil) -> PinDef {
        PinDef(id: UUID(), letter: letter, home: "https://\(letter.lowercased()).example/", title: letter,
               listed: folder == nil ? nil : true, folder: folder, titled: true)
    }

    /// A space of Personal with two pins, one in a folder, a group of two and
    /// a loose tab, in its files.
    private func filled(_ name: String = "Work", shares: Bool? = true) -> Space {
        let space = Space(id: UUID(), name: name, colour: 3, icon: "book", sharesSignIns: shares)
        Spaces.write(Spaces.read() + [space])
        let folder = PinFolder(id: UUID(), name: "Papers", parent: nil, collapsed: false)
        PinFolders.set(space.id, [folder], from: nil)
        let pins = [pin("A"), pin("B", folder: folder.id)]
        let group = TabGroup(id: UUID(), name: "Trip", collapsed: true)
        Session.write(now: true, space: space.id, Session.Shape(
            tabs: pins.map { entry($0.letter.lowercased(), pin: $0) } + [entry("one", group: group.id), entry("two", group: group.id), entry("loose")],
            active: 4, groups: [group]))
        Pins.adopt([space.id: pins], in: [space.id], shared: [], profile: Profile.personalID)
        return space
    }

    private func window(at space: UUID) -> Browser {
        let browser = Browser(record: WindowRecord(space: space))
        Browsers.register(browser)
        browsers.append(browser)
        return browser
    }

    private func urls(_ space: UUID) -> [String] {
        Session.read(space: space).tabs.map { $0.url.replacingOccurrences(of: "https://", with: "").replacingOccurrences(of: ".example/", with: "") }
    }

    func testASpaceGoesWithAllItHolds() throws {
        let work = filled()
        let browser = window(at: Space.firstID)
        let before = (row: Session.read(space: work.id), pins: Pins.defs(work.id), folders: PinFolders.folders(work.id))
        let id = try XCTUnwrap(browser.move(space: work.id, toProfile: other.id))
        XCTAssertNotEqual(id, work.id, "a new space there: the old id is this profile's, in Sync and in WebKit")
        let made = try XCTUnwrap(Spaces.read(profile: other.id).last)
        XCTAssertEqual(made.id, id)
        XCTAssertEqual([made.name, made.icon], ["Work", "book"])
        XCTAssertEqual(made.colour, 3)
        XCTAssertFalse(Spaces.ownsStore(id))
        let row = Session.read(space: id)
        XCTAssertEqual(row.tabs.map(\.url), before.row.tabs.map(\.url))
        XCTAssertEqual(row.tabs.map(\.groupID), before.row.tabs.map(\.groupID))
        XCTAssertEqual(row.groups, before.row.groups)
        XCTAssertEqual(row.active, 4)
        XCTAssertEqual(Pins.defs(id), before.pins)
        XCTAssertEqual(PinFolders.folders(id), before.folders)
        // Nothing of it left here, and no second copy anywhere.
        XCTAssertFalse(Spaces.read(profile: Profile.personalID).contains { $0.id == work.id || $0.name == "Work" })
        XCTAssertEqual(Spaces.read().filter { $0.name == "Work" }.count, 1)
        XCTAssertTrue(Pins.defs(work.id).isEmpty)
        XCTAssertFalse(browser.spaces.contains { $0.id == work.id })
    }

    func testTheWindowOnItGoesToTheNextAndNothingOfItsRowStays() throws {
        let work = filled()
        let browser = window(at: work.id)
        XCTAssertEqual(browser.spaceID, work.id)
        let live = browser.tabs
        let typed = browser.newTab()
        typed.restore(url: try XCTUnwrap(URL(string: "https://fresh.example/")), title: "fresh")
        let secret = Tab(shy: true)
        browser.join([secret])
        let id = try XCTUnwrap(browser.move(space: work.id, toProfile: other.id))
        XCTAssertNotEqual(browser.spaceID, work.id)
        XCTAssertNil(browser.parked[work.id])
        XCTAssertTrue(urls(id).contains("fresh"), "a tab not yet in the file goes too")
        XCTAssertFalse(browser.tabs.contains { tab in live.contains { $0 === tab } })
        XCTAssertTrue(browser.tabs.contains { $0 === secret }, "a private tab stays in this profile")
        XCTAssertEqual(Session.read(space: id).tabs.count, live.count + 1)
    }

    func testTheOtherWindowsTabsGoToo() throws {
        let work = filled()
        let first = window(at: Space.firstID)
        let second = window(at: work.id)
        XCTAssertFalse(second.usesFiles)
        let tab = second.newTab()
        tab.restore(url: try XCTUnwrap(URL(string: "https://elsewhere.example/")), title: "elsewhere")
        let id = try XCTUnwrap(first.move(space: work.id, toProfile: other.id))
        XCTAssertTrue(urls(id).contains("elsewhere"))
        XCTAssertEqual(urls(id).filter { $0 == "a" }.count, 1, "the pins once")
        XCTAssertNotEqual(second.spaceID, work.id)
    }

    func testTheLastSpaceStays() {
        let home = other.home
        let browser = window(at: home)
        XCTAssertEqual(browser.profileID, other.id)
        XCTAssertFalse(browser.canMoveToProfile(home))
        XCTAssertNil(browser.move(space: home, toProfile: Profile.personalID))
        XCTAssertEqual(Spaces.read(profile: other.id).map(\.id), [home])
    }

    func testTheHomeMovesAndTheNextKeepsItsSignIns() throws {
        // A space from before the choice has sign-ins of its own.
        let old = Space(id: UUID(), name: "Old", colour: 0, profile: other.id)
        Spaces.write(Spaces.read() + [old])
        XCTAssertTrue(Spaces.ownsStore(old.id))
        XCTAssertFalse(Spaces.ownsStore(other.home))
        let browser = window(at: other.home)
        let id = try XCTUnwrap(browser.move(space: other.home, toProfile: Profile.personalID))
        XCTAssertEqual(Profiles.shared.profile(other.id).home, old.id)
        XCTAssertTrue(Spaces.ownsStore(old.id))
        XCTAssertEqual(Spaces.profile(of: id), Profile.personalID)
        XCTAssertFalse(Spaces.ownsStore(id), "signed in with its profile there as it was here")
    }

    func testTheFirstSpaceCanGo() throws {
        let work = filled()
        let browser = window(at: Space.firstID)
        let id = try XCTUnwrap(browser.move(space: Space.firstID, toProfile: other.id))
        XCTAssertNotEqual(id, Space.firstID)
        XCTAssertFalse(Spaces.read().contains { $0.id == Space.firstID })
        XCTAssertEqual(Profiles.shared.profile(Profile.personalID).home, work.id)
    }

    func testSignInsOfItsOwnStartAnew() throws {
        let alone = filled("Alone", shares: false)
        let browser = window(at: Space.firstID)
        let id = try XCTUnwrap(browser.move(space: alone.id, toProfile: other.id))
        XCTAssertTrue(Spaces.ownsStore(id), "still apart from the others")
        XCTAssertTrue((Store.settings.stringArray(forKey: "spaces.erasing") ?? []).contains(alone.id.uuidString),
                      "what it kept alone is erased")
    }

    func testRulesForItsSitesFollow() throws {
        let work = filled()
        Shared.prefs.spaceRoutes = [SpaceRoute(site: "notion.so", space: work.id)]
        let id = try XCTUnwrap(window(at: Space.firstID).move(space: work.id, toProfile: other.id))
        XCTAssertEqual(Shared.prefs.spaceRoutes, [SpaceRoute(site: "notion.so", space: id)])
    }

    func testTabsGoIntoAProfileWithNoWindow() throws {
        let work = filled()
        let browser = window(at: work.id)
        let moving = browser.tabs.filter { $0.pin != nil || $0.title == "loose" }
        XCTAssertEqual(moving.count, 3)
        Session.write(now: true, space: other.home, Session.Shape(tabs: [entry("there")], active: 0))
        XCTAssertTrue(browser.move(moving, toSpace: other.home, ofProfile: other.id))
        XCTAssertEqual(urls(other.home), ["a", "b", "there", "loose"])
        XCTAssertEqual(Session.read(space: other.home).active, 2, "the page in front there stays in front")
        XCTAssertEqual(Pins.defs(other.home).map(\.letter), ["A", "B"])
        XCTAssertEqual(Pins.defs(other.home).compactMap(\.folder), [], "the folder stays behind")
        XCTAssertTrue(Pins.defs(work.id).isEmpty)
        XCTAssertEqual(browser.tabs.map(\.title), ["one", "two"])
        XCTAssertEqual(urls(work.id), ["one", "two"])
    }

    func testAGroupGoesAsItIsIntoAnOpenWindowAsNewTabs() throws {
        let work = filled()
        let browser = window(at: work.id)
        let there = window(at: other.home)
        let group = try XCTUnwrap(browser.tabGroups.first)
        let moving = browser.tabs.filter { $0.groupID == group.id }
        XCTAssertTrue(browser.move(moving, group: group, toSpace: other.home, ofProfile: other.id))
        let arrived = there.tabs.filter { $0.groupID == group.id }
        XCTAssertEqual(arrived.map(\.title), ["one", "two"])
        XCTAssertEqual(there.tabGroups.map(\.name), ["Trip"])
        XCTAssertFalse(arrived.contains { tab in moving.contains { $0 === tab } }, "made anew, never handed over")
        XCTAssertTrue(arrived.allSatisfy { $0.built == nil })
        XCTAssertTrue(browser.tabGroups.isEmpty)
        XCTAssertEqual(urls(other.home), ["one", "two"])
    }

    func testPrivateTabsAndSharedPinsNeverGo() throws {
        let browser = window(at: Space.firstID)
        let secret = Tab(shy: true)
        secret.restore(url: try XCTUnwrap(URL(string: "https://secret.example/")), title: "secret")
        browser.join([secret])
        XCTAssertFalse(browser.canLeaveProfile(secret))
        XCTAssertFalse(browser.move([secret], toSpace: other.home, ofProfile: other.id))
        XCTAssertTrue(browser.tabs.contains { $0 === secret })
        XCTAssertFalse(urls(other.home).contains("secret"))
    }

    func testEveryPinOfEverySpaceStaysOutOfTheRowThatLeaves() {
        let own = pin("A"), shared = pin("S")
        let row = Session.Shape(tabs: [entry("s", pin: shared), entry("a", pin: own), entry("one"), entry("two")],
                                active: 3, splits: [Session.Split(tabs: [2, 3], sizes: [0.5, 0.5], focused: 3)])
        let left = row.leaving(pins: [own.id])
        XCTAssertEqual(left.tabs.map(\.title), ["a", "one", "two"])
        XCTAssertEqual(left.active, 2)
        XCTAssertEqual(left.splits.first?.tabs, [1, 2])
        XCTAssertEqual(left.splits.first?.focused, 2)
    }

    func testWhatIsSaid() {
        let shared = Browser.spaceMoveDetail(profile: "Job", own: false, unsaved: false, iCloud: false, folder: false)
        XCTAssertTrue(shared.contains("sign in again"))
        XCTAssertTrue(shared.contains("History and bookmarks stay here"))
        XCTAssertTrue(Browser.spaceMoveDetail(profile: "Job", own: true, unsaved: false, iCloud: false, folder: false).contains("erased"))
        XCTAssertTrue(Browser.spaceMoveDetail(profile: "Job", own: false, unsaved: false, iCloud: true, folder: false).contains("iPhone"))
    }

    /// Another Mac on the same folder: the space goes from the one profile's
    /// list and comes in the other's, whichever it reads first.
    func testSyncSeesOneSpaceWhicheverListComesFirst() throws {
        let work = filled()
        let browser = window(at: Space.firstID)
        let pins = Pins.defs(work.id)
        let id = try XCTUnwrap(browser.move(space: work.id, toProfile: other.id))
        let from = Sync.items(of: Profile.personalID, base: [:])
        let to = Sync.items(of: other.id, base: [:])
        XCTAssertFalse(from.keys.contains { $0.contains(work.id.uuidString) || $0.contains(id.uuidString) })
        XCTAssertTrue(to.keys.contains { $0.contains(id.uuidString) })
        for first in [true, false] {
            // That Mac as it was: the space still in Personal, none there.
            Spaces.write(Spaces.read().filter { $0.id != id } + [work])
            Pins.forget(id)
            Pins.adopt([work.id: pins], in: [work.id], shared: [], profile: Profile.personalID)
            if first { Sync.apply(to, to: other); Sync.apply(from, to: .personal) } else { Sync.apply(from, to: .personal); Sync.apply(to, to: other) }
            XCTAssertEqual(Spaces.read().filter { $0.name == "Work" }.map(\.id), [id])
            XCTAssertEqual(Pins.defs(id).map(\.id), pins.map(\.id))
        }
    }
}
