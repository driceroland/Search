import AppKit
import XCTest
@testable import Search

final class SettingsTransferTests: XCTestCase {
    private func makeFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("settings-transfer-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { try FileManager.default.removeItem(at: folder) }
        return folder
    }

    func testSettingsFileRoundTrip() throws {
        let file = try makeFolder().appendingPathComponent("Search Settings.json")
        let sent = SettingsTransfer(look: "dark", sidebar: false, showsGroupColourBelowTabs: true, newTabPosition: "next",
                                    groupsCommandLinks: true, blocksAdsAndTrackers: true, usesCustomFilters: true,
                                    customFilters: "example.com##.ad",
                                    filterSubscriptions: ["https://example.com/filter.txt"])
        try sent.write(to: file)
        XCTAssertEqual(try SettingsTransfer.read(file), sent)
    }

    func testOtherJSONAndLinksAreNotSettingsFiles() throws {
        let folder = try makeFolder()
        let original = folder.appendingPathComponent("settings.json")
        try SettingsTransfer().write(to: original)
        let link = folder.appendingPathComponent("link.json")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: original)
        XCTAssertNil(try SettingsTransfer.read(link))

        try Data(#"{"metadata":{"data_type":"history"},"history":[]}"#.utf8).write(to: original)
        XCTAssertNil(try SettingsTransfer.read(original))
    }

    func testFutureOrOversizedFileIsRejected() throws {
        let file = try makeFolder().appendingPathComponent("settings.json")
        try SettingsTransfer(version: 2).write(to: file)
        XCTAssertThrowsError(try SettingsTransfer.read(file))

        let tooLong = String(repeating: " ", count: SettingsTransfer.byteLimit)
        XCTAssertThrowsError(try SettingsTransfer(customFilters: tooLong).write(to: file))
        try Data(repeating: 32, count: SettingsTransfer.byteLimit + 1).write(to: file)
        XCTAssertNil(try SettingsTransfer.read(file))
    }

    func testOtherDefaultsAreIgnored() throws {
        let file = try makeFolder().appendingPathComponent("settings.json")
        let json = """
        {
          "format": "search-settings",
          "version": 1,
          "look": "dark",
          "bench": true,
          "downloads.ask": false,
          "search.custom": "https://example.com/?q=%s"
        }
        """
        try Data(json.utf8).write(to: file)
        XCTAssertEqual(try SettingsTransfer.read(file), SettingsTransfer(look: "dark"))
    }

    func testSubscriptionsAreValidatedAndDeduplicatedBeforeImport() {
        let transfer = SettingsTransfer(filterSubscriptions: [
            "https://lists.example:443/current.txt",
            "https://LISTS.example/new.txt#fragment",
            "https://lists.example/new.txt",
            "https://user:secret@lists.example/private.txt",
            "http://lists.example/insecure.txt"
        ])
        XCTAssertEqual(transfer.newSubscriptions(excluding: ["https://lists.example/current.txt"]).map(\.absoluteString),
                       ["https://lists.example/new.txt"])
    }
}

/// A file that switches protections off says so before it is applied.
@MainActor
final class SettingsTransferTurnsOffTests: XCTestCase {
    func testProtectionsTheFileTurnsOffAreNamed() {
        TestWorld.enter()
        // Read against what is on in this test world, changing nothing.
        let prefs = Preferences()
        var expected: [String] = []
        if prefs.shielded { expected.append("Block ads and trackers") }
        if prefs.sendsPrivacySignal { expected.append("Tell sites not to sell or share your data") }
        let off = SettingsTransfer(blocksAdsAndTrackers: false, sendsPrivacySignal: false)
            .turnsOff(prefs, filters: .shared)
        XCTAssertEqual(off, expected)
        XCTAssertEqual(SettingsTransfer(blocksAdsAndTrackers: true, sendsPrivacySignal: true)
            .turnsOff(prefs, filters: .shared), [])
        XCTAssertEqual(SettingsTransfer().turnsOff(prefs, filters: .shared), [])
    }
}

@MainActor
final class SettingsTransferLayoutTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testReviewUsesTheSameValidationAsImportAndWritesNothing() throws {
        let prefs = Preferences()
        let before = SettingsTransfer.capture(prefs, filters: .shared, includeFilters: true)
        defer { before.apply(to: prefs, filters: .shared, addSubscriptions: false) }
        XCTAssertEqual(before.plan(for: prefs, filters: .shared).changes, [])
        let file = SettingsTransfer(look: "unknown", sidebar: !prefs.sidebar, roomyTabs: prefs.roomyTabs,
                                    sendsPrivacySignal: !prefs.sendsPrivacySignal,
                                    layout: .init(switches: ["glass": !prefs.glass, "agents": true],
                                                  sideWidth: -1, pinCorner: "unknown", glassClear: 2, homeTheme: "custom"))
        let plan = file.plan(for: prefs, filters: .shared)
        XCTAssertEqual(plan.changes.count, 3)
        XCTAssertTrue(plan.changes.contains { $0.hasPrefix("Glass ") })
        XCTAssertTrue(plan.changes.contains { $0.hasPrefix("Privacy signal ") })
        XCTAssertTrue(plan.changes.contains { $0.hasPrefix("Vertical tabs ") })
        XCTAssertEqual(SettingsTransfer.capture(prefs, filters: .shared, includeFilters: true), before)
        plan.apply()
        XCTAssertEqual(file.plan(for: prefs, filters: .shared).changes, [])
    }

    func testEveryPortableSwitchFitsInAScrollingReviewWithSubscriptionsOutside() throws {
        let prefs = Preferences()
        let original = SettingsTransfer.Layout.capture(prefs)
        let toggled = try XCTUnwrap(original.switches).mapValues { !$0 }
        let changes = SettingsTransfer(layout: .init(switches: toggled)).plan(for: prefs, filters: .shared).changes
        XCTAssertEqual(changes.count, toggled.count)
        XCTAssertEqual(Set(changes).count, changes.count)
        XCTAssertEqual(SettingsTransfer.Layout.capture(prefs), original)
        let optIn = NSButton(checkboxWithTitle: "Add filter subscriptions", target: nil, action: nil)
        let view = try XCTUnwrap(SettingsTransfer.review(changes, subscriptions: optIn))
        let scroll = try XCTUnwrap(view.subviews.compactMap { $0 as? NSScrollView }.first)
        let document = try XCTUnwrap(scroll.documentView)
        XCTAssertGreaterThan(document.frame.height, scroll.frame.height)
        XCTAssertFalse(scroll.frame.intersects(optIn.frame))
        XCTAssertEqual(optIn.state, .off)
        XCTAssertNil(SettingsTransfer.review([], subscriptions: nil))
    }

    func testOnlyRulesOfYoursThatGoAreWarnedAbout() {
        XCTAssertFalse(SettingsTransfer().replacesRules("a.com##.ad"))
        XCTAssertFalse(SettingsTransfer(customFilters: "b.com##.ad").replacesRules(""))
        XCTAssertFalse(SettingsTransfer(customFilters: "a.com##.ad").replacesRules("a.com##.ad"))
        XCTAssertTrue(SettingsTransfer(customFilters: "b.com##.ad").replacesRules("a.com##.ad"))
        XCTAssertTrue(SettingsTransfer(customFilters: "").replacesRules("a.com##.ad"))
    }

    func testReviewDoesNotExposeRulesOrOptInToDownloads() {
        let prefs = Preferences()
        let filters = CustomFilters.shared
        let rules = filters.myFilters, lists = filters.lists
        let transfer = SettingsTransfer(customFilters: rules + "\nexample.com##.private",
                                        filterSubscriptions: ["https://example.com/list.txt"])
        // Said for what it does to the rules already there, never quoted.
        XCTAssertEqual(transfer.plan(for: prefs, filters: filters).changes, [rules.isEmpty ? "Add custom rules" : "Replace custom rules"])
        XCTAssertEqual(filters.myFilters, rules)
        XCTAssertEqual(filters.lists, lists)
    }

    /// Every protection the file turns off is in the list and above it;
    /// nothing else in the file, known to Search or not, is.
    func testWhatAFileTurnsOffIsSaidAndItsOwnWordsNeverAre() throws {
        let prefs = Preferences()
        let saved = (prefs.shielded, prefs.removesClickIDs, prefs.sendsPrivacySignal)
        defer { (prefs.shielded, prefs.removesClickIDs, prefs.sendsPrivacySignal) = saved }
        (prefs.shielded, prefs.removesClickIDs, prefs.sendsPrivacySignal) = (true, true, true)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("review-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("a.json")
        try Data(#"""
        {"format":"search-settings","version":1,"blocksAdsAndTrackers":false,"removesClickIDs":false,"sendsPrivacySignal":false,
         "look":"EVIL \u202e\n","agents":true,"proxy":"EVIL","scripts":["EVIL"],"customFilters":"EVIL##.x\n",
         "filterSubscriptions":["https://EVIL.example/a","javascript:EVIL","http://EVIL.example/"],
         "layout":{"switches":{"EVIL":true,"agents":true,"developer":true},"pinSize":"EVIL","homeTheme":"EVIL"}}
        """#.utf8).write(to: file)
        let transfer = try XCTUnwrap(SettingsTransfer.read(file))
        let changes = transfer.plan(for: prefs, filters: .shared).changes
        XCTAssertEqual(changes.count, 4, "\(changes)")
        for name in ["Block ads and trackers", "Remove click trackers", "Privacy signal"] {
            XCTAssertTrue(changes.contains("\(name)   On → Off"), name)
        }
        XCTAssertEqual(transfer.turnsOff(prefs, filters: .shared).count, 3)
        XCTAssertFalse(changes.joined().contains("EVIL"))
        XCTAssertEqual(transfer.newSubscriptions(excluding: []).count, 1)
        XCTAssertTrue(prefs.shielded && prefs.removesClickIDs && prefs.sendsPrivacySignal)

        // Cut short, of the wrong kinds, or too big: no review at all.
        for bad in ["{\"format\":\"search-settings\",\"ver", "{\"format\":\"search-settings\",\"version\":1,\"sidebar\":\"yes\"}",
                    "{\"format\":\"search-settings\",\"version\":1,\"customFilters\":\"" + String(repeating: "a", count: SettingsTransfer.byteLimit) + "\"}"] {
            try Data(bad.utf8).write(to: file)
            XCTAssertNil(try? SettingsTransfer.read(file))
        }
    }

    func testLayoutSurvivesExportImportAndRelaunch() throws {
        let prefs = Preferences()
        let original = SettingsTransfer.Layout.capture(prefs)
        defer { original.apply(to: prefs) }
        prefs.sideWidth = 278
        prefs.addressPlace = .page
        prefs.pinCorner = .round
        prefs.glassGrain = 0.75
        prefs.homeTheme = .gradient
        prefs.homeTuning.gradientA = "#112233"
        prefs.floatingNewTab = true
        prefs.bookmarksIconsOnly = true
        let sent = SettingsTransfer.capture(prefs, filters: .shared, includeFilters: false)
        XCTAssertNil(sent.usesCustomFilters)
        XCTAssertNil(sent.customFilters)
        XCTAssertNil(sent.filterSubscriptions)
        let full = SettingsTransfer.capture(prefs, filters: .shared, includeFilters: true)
        XCTAssertEqual(full.customFilters, CustomFilters.shared.myFilters)
        XCTAssertEqual(full.filterSubscriptions, CustomFilters.shared.lists)
        let file = TestWorld.home.appendingPathComponent("settings-layout.json")
        try sent.write(to: file)
        prefs.sideWidth = 150
        prefs.addressPlace = .side
        prefs.pinCorner = .sharp
        prefs.glassGrain = 0
        prefs.homeTheme = .off
        prefs.homeTuning.gradientA = "#FFFFFF"
        prefs.floatingNewTab = false
        prefs.bookmarksIconsOnly = false
        let received = try XCTUnwrap(SettingsTransfer.read(file))
        XCTAssertEqual(sent, received)
        // Apply just the layout, leaving the test world's filters untouched.
        SettingsTransfer(layout: received.layout).apply(to: prefs, filters: .shared, addSubscriptions: false)
        let restored = Preferences()
        XCTAssertEqual(restored.sideWidth, 278)
        XCTAssertEqual(restored.addressPlace, .page)
        XCTAssertEqual(restored.pinCorner, .round)
        XCTAssertEqual(restored.glassGrain, 0.75)
        XCTAssertEqual(restored.homeTheme, .gradient)
        XCTAssertEqual(restored.homeTuning.gradientA, "#112233")
        XCTAssertTrue(restored.floatingNewTab)
        XCTAssertTrue(restored.bookmarksIconsOnly)
    }

    func testLegacyAndUnsupportedChoicesLeaveLayoutAlone() throws {
        let prefs = Preferences()
        let original = SettingsTransfer.Layout.capture(prefs)
        let legacy = try JSONDecoder().decode(SettingsTransfer.self, from: Data(#"{"format":"search-settings","version":1}"#.utf8))
        legacy.apply(to: prefs, filters: .shared, addSubscriptions: false)
        XCTAssertEqual(SettingsTransfer.Layout.capture(prefs), original)
        let before = prefs.bench
        var invalid = HomeTuning()
        invalid.angle = -1
        SettingsTransfer.Layout(switches: ["bench": !before], sideWidth: -10, sidePanelWidth: 100000,
                                pinCorner: "unknown", addressPlace: "unknown", glassGrain: 2,
                                homeTheme: "custom", homeTuning: invalid).apply(to: prefs)
        XCTAssertEqual(prefs.bench, before)
        XCTAssertEqual(SettingsTransfer.Layout.capture(prefs), original)
    }

    /// Whatever a file from someone else names, only looks move: nothing
    /// that lets a program in, keeps or fills a secret, or guards a page.
    func testAFileCanTurnOnNothingSensitive() throws {
        let prefs = Preferences()
        let known = try XCTUnwrap(SettingsTransfer.Layout.capture(prefs).switches)
        let sensitive = ["bench", "agents", "scriptsSetAddress", "developerLocal", "savesPasswords", "savesCards", "shielded",
                         "removesClickIDs", "sendsPrivacySignal", "keepsPanelSite", "sleepsTabs"]
        for name in sensitive { XCTAssertNil(known[name], name) }
        let before = (prefs.bench, prefs.agents, prefs.savesPasswords, prefs.shielded)
        let names = sensitive.map { "\"\($0)\":true,\"\($0).off\":false" }.joined(separator: ",")
        let file = try JSONDecoder().decode(SettingsTransfer.self, from: Data(
            "{\"format\":\"search-settings\",\"version\":1,\"bench\":true,\"agents\":true,\"layout\":{\"agents\":true,\"switches\":{\(names)}}}".utf8))
        file.apply(to: prefs, filters: .shared, addSubscriptions: false)
        XCTAssertTrue(before == (prefs.bench, prefs.agents, prefs.savesPasswords, prefs.shielded))
        // A switch that isn't a yes or no refuses the whole file.
        XCTAssertThrowsError(try JSONDecoder().decode(SettingsTransfer.self, from: Data(
            #"{"format":"search-settings","version":1,"layout":{"switches":{"cards":"yes"}}}"#.utf8)))
    }

    func testTemporaryFoldAndLocalImageStayOnThisMac() {
        let prefs = Preferences()
        let original = SettingsTransfer.Layout.capture(prefs)
        let theme = prefs.homeTheme
        defer {
            original.apply(to: prefs)
            prefs.homeTheme = theme
        }
        prefs.homeTheme = .custom
        prefs.turnIconsByFold()
        let layout = SettingsTransfer.Layout.capture(prefs)
        XCTAssertEqual(layout.sideIcons, original.sideIcons)
        XCTAssertNil(layout.homeTheme)
    }

    func testSettingsSearchFindsBothActions() {
        for query in ["export settings", "import settings", "restore"] {
            XCTAssertTrue(SettingsIndex.find(query).contains { $0.id == "general.settingsFile" })
        }
    }
}
