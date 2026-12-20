import AppKit
import XCTest
@testable import Search

/// AppleScript's profiles (Scripting.swift, Search.sdef; idea 465): the
/// list a script reads, the profile in front, and setting it, which does
/// what File › Profile does. Called directly: no Apple event is sent, so no
/// running Search is ever spoken to.
@MainActor
final class ScriptProfilesTests: XCTestCase {
    override class func setUp() {
        super.setUp()
        TestWorld.enter()
    }

    func testProfilesListNamesIdsAndTheOneInFront() throws {
        let work = Profiles.shared.add(named: "Script Work")
        defer { Profiles.shared.delete(work.id) }
        let listed = NSApplication.shared.scriptProfiles
        XCTAssertEqual(listed.map(\.uniqueID), Profiles.shared.list.map(\.id.uuidString))
        XCTAssertEqual(listed.map(\.name), Profiles.shared.list.map(\.name))
        XCTAssertTrue(listed.contains { $0.uniqueID == work.id.uuidString && $0.name == "Script Work" })

        // The id stays through a rename; the name follows it.
        Profiles.shared.rename(work.id, to: "Script Renamed")
        let renamed = try XCTUnwrap(NSApplication.shared.scriptProfiles.first { $0.uniqueID == work.id.uuidString })
        XCTAssertEqual(renamed.name, "Script Renamed")
        // Each one is found again by its id: `profile id "…"`, once
        // Search.sdef is loaded as the app loads it.
        try Self.loadDictionary()
        let app = try XCTUnwrap(NSScriptClassDescription(for: NSApplication.self))
        XCTAssertEqual(app.key(withAppleEventCode: FourCharCode("cPrf")), "scriptCurrentProfile")
        let profile = try XCTUnwrap(NSScriptClassDescription(for: ScriptProfile.self))
        XCTAssertEqual(profile.className, "profile")
        XCTAssertEqual(profile.key(withAppleEventCode: FourCharCode("ID  ")), "uniqueID")
        let specifier = try XCTUnwrap(renamed.objectSpecifier as? NSUniqueIDSpecifier)
        XCTAssertEqual(specifier.key, "scriptProfiles")
        XCTAssertEqual(specifier.uniqueID as? String, work.id.uuidString)
        XCTAssertEqual(
            (specifier.objectsByEvaluating(withContainers: NSApplication.shared) as? ScriptProfile)?.profileID,
            work.id
        )
        // `profile "Script Renamed"` finds it; `profile "Nope"` finds
        // nothing, which a script gets as "Can't get profile".
        let byName = NSNameSpecifier(
            containerClassDescription: app,
            containerSpecifier: nil,
            key: "scriptProfiles",
            name: "Script Renamed"
        )
        XCTAssertEqual(
            (byName.objectsByEvaluating(withContainers: NSApplication.shared) as? ScriptProfile)?.profileID,
            work.id
        )
        let unknown = NSNameSpecifier(
            containerClassDescription: app,
            containerSpecifier: nil,
            key: "scriptProfiles",
            name: "Nope"
        )
        XCTAssertNil(unknown.objectsByEvaluating(withContainers: NSApplication.shared))
    }

    /// Search.sdef, read by Cocoa scripting as it reads Search.app's
    /// (build.sh puts it there). The loader for an sdef isn't public: the
    /// check is skipped where it is gone.
    private static func loadDictionary() throws {
        guard NSScriptClassDescription(for: ScriptProfile.self) == nil else {
            return
        }
        let sdef = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../Search.sdef").standardized
        let registry = NSScriptSuiteRegistry.shared()
        let load = NSSelectorFromString("_loadSuitesFromSDEFData:bundle:")
        guard registry.responds(to: load) else {
            throw XCTSkip("no sdef loader in this macOS")
        }
        registry.perform(load, with: try Data(contentsOf: sdef) as NSData, with: Bundle.main)
    }

    func testAProfileIsFoundByItselfItsIdOrItsName() {
        let work = Profiles.shared.add(named: "Script Lookup")
        defer { Profiles.shared.delete(work.id) }
        XCTAssertEqual(Scripting.profileID(for: ScriptProfile(work.id)), work.id)
        XCTAssertEqual(Scripting.profileID(for: work.id.uuidString), work.id)
        XCTAssertEqual(Scripting.profileID(for: "Script Lookup"), work.id)
        XCTAssertEqual(Scripting.profileID(for: "script lookup"), work.id)
        XCTAssertEqual(Scripting.profileID(for: "Personal"), Profile.personalID)
        // Nothing for a profile that isn't there, or isn't any more.
        XCTAssertNil(Scripting.profileID(for: "No Such Profile"))
        XCTAssertNil(Scripting.profileID(for: UUID().uuidString))
        XCTAssertNil(Scripting.profileID(for: ScriptProfile(UUID())))
        XCTAssertNil(Scripting.profileID(for: ""))
        XCTAssertNil(Scripting.profileID(for: nil))
        XCTAssertNil(Scripting.profileID(for: 3))
    }

    func testSettingTheCurrentProfileSwitchesAndAnUnknownOneChangesNothing() throws {
        let prefs = Shared.prefs
        let oneWindow = prefs.profilesInOneWindow
        defer { prefs.profilesInOneWindow = oneWindow }
        prefs.profilesInOneWindow = false
        let work = Profiles.shared.add(named: "Script Switch")
        defer { Profiles.shared.delete(work.id) }
        let previous = Front.shared.browser
        defer { Front.shared.set(previous) }
        let personal = Browser(record: WindowRecord(space: Space.firstID))
        // Its window closed and let go, not only its tabs: left open, it
        // was still on the list for every test after (SidePanelPrivacyTests
        // "a window was shown", SidePanelRetirementTests' last window).
        defer { Browsers.discard(personal) }
        Browsers.open(personal, frame: nil)
        Front.shared.set(personal)

        let app = NSApplication.shared
        XCTAssertEqual((app.scriptCurrentProfile as? ScriptProfile)?.profileID, Profile.personalID)

        app.scriptCurrentProfile = "No Such Profile"
        XCTAssertEqual(Browsers.front.map(\.profileID), Profile.personalID)

        app.scriptCurrentProfile = "Script Switch"
        let opened = try XCTUnwrap(Browsers.all.last { $0.profileID == work.id })
        defer { Browsers.discard(opened) }
        Front.shared.set(opened)
        XCTAssertEqual((app.scriptCurrentProfile as? ScriptProfile)?.profileID, work.id)

        // Back by the profile itself: Personal's window, not a new one.
        let count = Browsers.all.count
        app.scriptCurrentProfile = ScriptProfile(Profile.personalID)
        XCTAssertEqual(Browsers.all.count, count)
    }
}

private extension FourCharCode {
    init(_ code: String) {
        self = code.utf8.reduce(0) { $0 << 8 | FourCharCode($1) }
    }
}
