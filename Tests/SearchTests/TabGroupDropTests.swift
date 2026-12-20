import AppKit
import XCTest
@testable import Search

@MainActor
final class TabGroupDropTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testPositionalMovesAndSourceCleanup() throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let browser = Browser(record: WindowRecord())
        let grouped = browser.prefs.usesTabGroups
        let split = browser.prefs.splitView
        defer {
            browser.prefs.usesTabGroups = grouped
            browser.prefs.splitView = split
        }
        browser.prefs.usesTabGroups = true
        for number in 0..<6 {
            if number > 0 {
                browser.newTab()
            }
            browser.tabs.last?.restore(url: URL(string: "https://\(number).example/")!, title: "\(number)")
        }
        let tabs = browser.tabs
        let group = browser.addTabGroup(containing: tabs[0])
        for tab in tabs[1...2] {
            browser.move(tab, toGroup: group)
        }
        browser.move(tabs[3], toGroup: GroupDropTarget(group: group, member: tabs[0].id))
        browser.move(tabs[4], toGroup: GroupDropTarget(group: group, member: tabs[1].id))
        let source = browser.addTabGroup(containing: tabs[5])
        let active = browser.activeID
        browser.move(tabs[5], toGroup: GroupDropTarget(group: group, member: tabs[2].id, after: true))
        XCTAssertEqual(browser.tabs(in: group).map(\.id), [3, 0, 4, 1, 2, 5].map { tabs[$0].id })
        XCTAssertFalse(browser.tabGroups.contains { $0.id == source })
        XCTAssertEqual(browser.activeID, active)

        browser.move(tabs[3], toGroup: GroupDropTarget(group: group, member: tabs[5].id, after: true))
        browser.move(tabs[3], toGroup: GroupDropTarget(group: group, member: tabs[0].id))
        browser.move(tabs[4], toGroup: GroupDropTarget(group: group, member: tabs[1].id, after: true))
        let order = [3, 0, 1, 4, 2, 5].map { tabs[$0].id }
        XCTAssertEqual(browser.tabs.map(\.id), order)
        browser.move(tabs[4], toGroup: GroupDropTarget(group: group, member: tabs[4].id))
        browser.move(tabs[4], toGroup: GroupDropTarget(group: UUID()))
        browser.move(tabs[4], toGroup: GroupDropTarget(group: group, member: UUID()))
        XCTAssertEqual(browser.tabs.map(\.id), order)
        let foreign = Tab(configuration: Web.configuration())
        browser.move(foreign, toGroup: GroupDropTarget(group: group))
        tabs[4].pin = "pin"
        browser.move(tabs[4], toGroup: GroupDropTarget(group: group))
        tabs[4].pin = nil
        XCTAssertEqual(browser.tabs.map(\.id), order)
        browser.toggleTabGroup(group)
        browser.move(tabs[3], toGroup: GroupDropTarget(group: group))
        XCTAssertFalse(browser.tabGroups[0].collapsed)
        XCTAssertEqual(browser.tabs.last?.id, tabs[3].id)

        browser.prefs.splitView = true
        browser.pair(tabs[1], with: tabs[0], onLeft: false)
        browser.move(tabs[0], toGroup: GroupDropTarget(group: group))
        XCTAssertEqual(Array(browser.tabs.suffix(2)).map(\.id), [tabs[0].id, tabs[1].id])
        browser.move(tabs[1], toGroup: GroupDropTarget(group: group, member: tabs[4].id), detaching: true)
        XCTAssertEqual(browser.tabs.first?.id, tabs[1].id)
        XCTAssertEqual(browser.tabs.last?.id, tabs[0].id)
        XCTAssertNil(browser.split(for: tabs[1]))
        // Its row as saved, wherever this window keeps it: its own record,
        // or the session files when no other window holds them (as when
        // this test runs alone). A window made from it reads it back from
        // the same place.
        browser.writeSession(now: true)
        let saved = browser.readRow(browser.spaceID)
        XCTAssertFalse(saved.tabs.isEmpty, "the row was saved")
        var record = browser.record
        record.rows[browser.spaceID.uuidString] = saved
        let restored = Browser(record: record)
        XCTAssertEqual(restored.tabs.map { $0.address?.absoluteString }, saved.tabs.map { Optional($0.url) })
        XCTAssertEqual(restored.tabs.map(\.groupID), saved.tabs.map(\.groupID))
    }

    func testVisibleGeometryInBothLayouts() {
        let group = TabGroup(id: UUID(), name: "Group", collapsed: false)
        let first = UUID(), last = UUID(), source = UUID()
        // Unequal lengths and a negative origin also exercise scrolled coordinates.
        for vertical in [false, true] {
            let rect: (CGFloat, CGFloat) -> CGRect = { start, length in
                vertical ? CGRect(x: 10, y: start, width: 80, height: length)
                    : CGRect(x: start, y: 10, width: length, height: 80)
            }
            let point: (CGFloat) -> CGPoint = { position in
                vertical ? CGPoint(x: 30, y: position) : CGPoint(x: position, y: 30)
            }
            let frames = [
                group.id: GroupDropFrame(group: group.id, rect: rect(-40, 20)),
                first: GroupDropFrame(group: group.id, tab: first, rect: rect(-10, 30)),
                last: GroupDropFrame(group: group.id, tab: last, rect: rect(30, 80)),
                source: GroupDropFrame(group: group.id, tab: source, rect: rect(120, 30)),
            ]
            for (position, target) in [
                (-30.0, GroupDropTarget(group: group.id)),
                (-5.0, GroupDropTarget(group: group.id, member: first)),
                (25.0, GroupDropTarget(group: group.id, member: last)),
                (100.0, GroupDropTarget(group: group.id, member: last, after: true)),
            ] {
                XCTAssertEqual(GroupDropFrames.resolve(
                    point(position),
                    frames: frames,
                    groups: [group],
                    excluding: source,
                    vertical: vertical
                ), target)
            }
            XCTAssertNil(GroupDropFrames.resolve(
                point(140),
                frames: frames,
                groups: [group],
                excluding: source,
                vertical: vertical
            ))
            var collapsed = group
            collapsed.collapsed = true
            XCTAssertEqual(
                GroupDropFrames.resolve(
                    point(40),
                    frames: frames,
                    groups: [collapsed],
                    excluding: source,
                    vertical: vertical
                ),
                GroupDropTarget(group: group.id)
            )
        }
    }

    func testLineAndDestinationAtTheGroupBoundary() {
        let group = TabGroup(id: UUID(), name: "Work", collapsed: false)
        let member = UUID(), loose = UUID()
        let frames = [
            group.id: GroupDropFrame(group: group.id, rect: CGRect(x: 0, y: 0, width: 100, height: 24)),
            member: GroupDropFrame(
                group: group.id,
                tab: member,
                rect: CGRect(x: 0, y: 32, width: 100, height: 28)
            ),
        ]
        func resolve(_ x: CGFloat, _ y: CGFloat) -> RowPlacement? {
            RowDropLayout(
                vertical: true,
                groups: [group],
                frames: frames,
                loose: [loose: CGRect(x: 0, y: 72, width: 100, height: 28)]
            )
            .resolve(at: CGPoint(x: x, y: y), memberInset: 14)
        }
        let inside = RowPlacement(
            destination: .member(.init(group: group.id, member: member)),
            line: .init(id: member, after: false, depth: 1)
        )
        let outside = RowPlacement(destination: .loose(before: loose), line: .init(id: loose, after: false))
        XCTAssertEqual(resolve(50, 30), inside, "the whole gap above a member works")
        XCTAssertEqual(resolve(6, 40), outside, "the gutter alongside it")
        XCTAssertEqual(resolve(50, 65), outside, "the gap below the group")
        XCTAssertNil(resolve(120, 40))
    }
}
