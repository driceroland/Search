import XCTest
@testable import Search

/// Idea 1350: with Search in front, the tab paused last keeps the media keys
/// with no time limit; in the background, the ten-second hand-back stays.
@MainActor
final class MediaKeysKeeperTests: XCTestCase {
    final class FakeTab: HandsKeysBack {
        var handed = 0
        func handBack() { handed += 1 }
    }

    private func keeper(active: Bool, keepsInBackground: Bool = false) -> (MediaKeysKeeper, () -> Void) {
        var on = active
        let keeper = MediaKeysKeeper(watching: false)
        keeper.active = { on }
        keeper.keepsInBackground = { keepsInBackground }
        return (keeper, { on.toggle() })
    }

    func testInFrontThePausedTabKeepsTheKeysForGood() {
        let (keeper, _) = keeper(active: true)
        let tab = FakeTab()
        XCTAssertNil(keeper.paused(tab))
        XCTAssertFalse(keeper.handsBack(tab), "ten seconds up, Search in front: kept")
        XCTAssertTrue(keeper.keeping)
    }

    func testInTheBackgroundTheTenSecondsStillHandThemBack() {
        let (keeper, _) = keeper(active: false)
        let tab = FakeTab()
        _ = keeper.paused(tab)
        XCTAssertTrue(keeper.handsBack(tab))
        XCTAssertNil(keeper.left(), "nothing was kept")
    }

    func testGoingToTheBackgroundHandsBackTheKeptTab() {
        let (keeper, flip) = keeper(active: true)
        let tab = FakeTab()
        _ = keeper.paused(tab)
        XCTAssertFalse(keeper.handsBack(tab))
        flip()
        XCTAssertTrue(keeper.left() === tab)
        XCTAssertNil(keeper.left(), "handed back once")
        XCTAssertFalse(keeper.keeping)
    }

    func testOnlyTheTabPausedLastKeepsThem() {
        let (keeper, _) = keeper(active: true)
        let first = FakeTab(), second = FakeTab()
        _ = keeper.paused(first)
        XCTAssertNil(keeper.paused(second), "the first's ten seconds weren't up: nothing kept yet")
        XCTAssertTrue(keeper.handsBack(first), "paused before another: hands back as before")
        XCTAssertFalse(keeper.handsBack(second))
        let third = FakeTab()
        XCTAssertTrue(keeper.paused(third) === second, "a newer pause takes the keys from the one that kept them")
        XCTAssertFalse(keeper.keeping)
    }

    func testPlayingAgainEndsTheKeeping() {
        let (keeper, flip) = keeper(active: true)
        let tab = FakeTab()
        _ = keeper.paused(tab)
        XCTAssertFalse(keeper.handsBack(tab))
        keeper.played(tab)
        flip()
        XCTAssertNil(keeper.left(), "playing: nothing to hand back on leaving")
    }

    func testAPauseWhileAnotherAppIsInFrontHandsBackAfterItsTenSeconds() {
        let (keeper, flip) = keeper(active: false)
        let tab = FakeTab()
        _ = keeper.paused(tab)
        flip()
        XCTAssertFalse(keeper.handsBack(tab), "Search in front again when they ran out: kept")
    }

    func testKeepMediaKeysKeepsLastPausedTabInTheBackground() {
        var keep = true
        var active = false
        let keeper = MediaKeysKeeper(watching: false)
        keeper.active = { active }
        keeper.keepsInBackground = { keep }

        let first = FakeTab(), second = FakeTab()
        XCTAssertNil(keeper.paused(first))
        XCTAssertFalse(keeper.handsBack(first), "with keep-in-background on, ten seconds in the background still keeps the keys")
        XCTAssertTrue(keeper.keeping)
        XCTAssertNil(keeper.left(), "going to the background does not hand back while the setting is on")
        XCTAssertTrue(keeper.keeping)

        // A newer paused tab still hands back the older kept tab.
        XCTAssertTrue(keeper.paused(second) === first)
        XCTAssertFalse(keeper.handsBack(second))
        XCTAssertTrue(keeper.keeping)

        // Turning the setting off while in the background hands back the kept tab.
        keep = false
        keeper.settingChanged()
        XCTAssertEqual(second.handed, 1)
        XCTAssertFalse(keeper.keeping)

        // Turning it off while Search is active waits until Search leaves.
        keep = true
        active = true
        _ = keeper.paused(first)
        XCTAssertFalse(keeper.handsBack(first))
        keep = false
        keeper.settingChanged()
        XCTAssertEqual(first.handed, 0)
        active = false
        XCTAssertTrue(keeper.left() === first)
    }

    func testKeepMediaKeysSettingIsOffByDefaultAndFindable() {
        TestWorld.enter()
        Store.settings.removeObject(forKey: "media.keepKeys")
        defer { Store.settings.removeObject(forKey: "media.keepKeys") }

        let prefs = Preferences()
        XCTAssertFalse(prefs.keepsMediaKeys)
        XCTAssertTrue(SettingsIndex.find("media keys").contains { $0.id == "media.keepKeys" && $0.advanced && $0.within == "mouse.habits" })
        XCTAssertTrue(SettingsIndex.find("apple music").contains { $0.id == "media.keepKeys" })
        XCTAssertTrue(SettingsIndex.apply("media.keepKeys", true, to: prefs))
        XCTAssertTrue(prefs.keepsMediaKeys)
        XCTAssertEqual(SettingsIndex.values(prefs)["media.keepKeys"] as? Bool, true)
        XCTAssertTrue(SettingsIndex.apply("media.keepKeys", false, to: prefs))
        XCTAssertFalse(prefs.keepsMediaKeys)
    }
}
