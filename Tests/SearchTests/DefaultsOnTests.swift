import AppKit
import XCTest
@testable import Search

/// The switches on for everyone who never touched them (Drice, 25 Nov 2026):
/// on with no line in the settings, off with a line saying off, and the
/// reads outside Preferences agreeing. Most have no switch since 27 Nov
/// 2026 (Retired): their line is still read, as a choice made before.
@MainActor
final class DefaultsOnTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    static let keys = ["privacy.httpsFirst", "tabs.undoReopens", "video.keys", "tabs.popupWindows", "tabs.frontBeside",
                       "tabs.swipeBackCloses", "reader.follows", "pages.capture", "sites.styles",
                       "home.grid", Motion.lightKey, "float.minimize", "pins.folders", "commandbar",
                       "sidebar.player", "tabs.pinCounts", "tabs.newAfterLast", "menu.goToSelection"]
    /// Still off unless turned on.
    /// "wheel.smooth" was on from 25 Nov 2026 until 27 Nov: off again, it
    /// cost about four times the CPU per notch.
    static let offKeys = ["fold.loadingLine", "search.suggest", "pages.bounce", "passwords.fill.prove", "tabs.lazy", "links.little.tabs", "tabs.closeAfterApp", "float.scrolled", "wheel.smooth"]

    private func read(_ prefs: Preferences) -> [String: Bool] {
        ["privacy.httpsFirst": prefs.triesHTTPSFirst && HTTPSFirst.on,
         "tabs.undoReopens": prefs.undoReopensTab,
         "video.keys": prefs.videoKeys && VideoKeys.on,
         "tabs.popupWindows": prefs.popupWindows,
         "tabs.frontBeside": prefs.frontLinksBeside,
         "tabs.swipeBackCloses": prefs.swipeBackCloses,
         "reader.follows": prefs.readerFollowsLook,
         "pages.capture": prefs.capturesPages,
         "sites.styles": prefs.sitesStyles && SiteStyles.shared.on,
         "home.grid": prefs.homeGrid,
         Motion.lightKey: prefs.lightMotion,
         "float.minimize": prefs.floatMinimizes && Float.minimizes,
         "pins.folders": prefs.pinFolders,
         "commandbar": prefs.commandBar,
         "sidebar.player": prefs.showsPlayer,
         "tabs.pinCounts": prefs.showsPinCounts,
         "tabs.newAfterLast": prefs.newTabAfterLast,
         "menu.goToSelection": prefs.goToSelection]
    }

    func testOnWithNoLineOffWithALineSayingOff() {
        let store = Store.settings
        let all = Self.keys + Self.offKeys
        let saved = Dictionary(uniqueKeysWithValues: all.map { ($0, store.object(forKey: $0)) })
        let savedLowPower = Motion.testLowPower
        defer {
            for (key, value) in saved {
                if let value { store.set(value, forKey: key) } else { store.removeObject(forKey: key) }
            }
            Motion.testLowPower = savedLowPower
            _ = Preferences()
        }

        all.forEach(store.removeObject(forKey:))
        let fresh = Preferences()
        XCTAssertEqual(read(fresh), Dictionary(uniqueKeysWithValues: Self.keys.map { ($0, true) }))
        XCTAssertFalse(fresh.engineSuggests)
        XCTAssertFalse(fresh.bounces)
        XCTAssertFalse(fresh.asksBeforeFilling)
        XCTAssertFalse(fresh.lazyTabs)
        XCTAssertFalse(fresh.showsLoadingLine, "the loading line is off unless turned on")
        XCTAssertFalse(fresh.linksFindTabs)
        XCTAssertFalse(fresh.closesLeftoverTabs, "a tab stays after its link opens an app unless turned on")
        XCTAssertFalse(fresh.wheelGlides || WheelGlide.on, "smooth wheel off unless turned on")
        XCTAssertNil(store.object(forKey: "wheel.smooth"), "nothing written for the default")
        // Read where they are used, outside Preferences, the same way.
        Motion.testLowPower = true
        XCTAssertTrue(Motion.savingPower, "Save power in Low Power Mode, on")
        store.set("dark", forKey: "reader.look")
        XCTAssertEqual(Reader.look, .dark, "reading mode follows the look chosen")
        store.removeObject(forKey: "reader.look")
        // Nothing is written for a default.
        XCTAssertTrue(Self.keys.allSatisfy { store.object(forKey: $0) == nil })

        Self.keys.forEach { store.set(false, forKey: $0) }
        let off = Preferences()
        XCTAssertEqual(read(off), Dictionary(uniqueKeysWithValues: Self.keys.map { ($0, false) }))
        XCTAssertFalse(Motion.savingPower, "turned off, it stays off")
        XCTAssertEqual(Reader.look, .light, "turned off, the article is light")

        // Turned on by hand (while it was on for everyone, or since): it stays on.
        store.set(true, forKey: "wheel.smooth")
        let chosen = Preferences()
        XCTAssertTrue(chosen.wheelGlides && WheelGlide.on, "smooth wheel turned on stays on")
    }

    /// Settings cut in half (27 Nov 2026): the switches it took out are
    /// built in. Seen with lines not read (Retired.honoured off), whatever an
    /// earlier build left: what someone who never touched them gets. Since
    /// 28 Nov 2026 a line is read for everyone (testEarlierChoicesStand).
    static let retiredOn = ["tabs.undoReopens", "video.keys", "tabs.popupWindows", "tabs.frontBeside", "tabs.swipeBackCloses",
                            "reader.follows", "pages.capture", "sites.styles", "home.grid", Motion.lightKey, "float.minimize",
                            "pins.folders", "commandbar", "sidebar.player", "tabs.pinCounts", "tabs.newAfterLast",
                            "meet.pip", "pins.preview", "swipe.history", UpdateNotice.key, "pins.home", "pins.peek",
                            // Off until 27 Nov 2026, on for everyone since.
                            "newtab.recent"]
    static let retiredOff = ["tabs.reading", "tabs.give", "reader.twins", "field.hidesPage", "tabs.clickAddressOnly"]

    /// Back in Settings since 24 Dec 2026: off for a new Search, a line left
    /// from before its switch went away stands, and it is no longer listed
    /// among the earlier choices.
    func testBounceIsASwitchAgain() {
        let store = Store.settings
        let saved = store.object(forKey: "pages.bounce")
        defer {
            if let saved { store.set(saved, forKey: "pages.bounce") } else { store.removeObject(forKey: "pages.bounce") }
            _ = Preferences()
        }
        store.removeObject(forKey: "pages.bounce")
        let prefs = Preferences()
        XCTAssertFalse(prefs.bounces || Swipe.bounces)
        prefs.bounces = true
        XCTAssertTrue(Swipe.bounces, "at once")
        XCTAssertEqual(store.object(forKey: "pages.bounce") as? Bool, true)
        let again = Preferences()
        XCTAssertTrue(again.bounces && Swipe.bounces, "after a relaunch, or a line from before")
        XCTAssertFalse(Retired.earlier().contains { $0.key == "pages.bounce" })
    }

    func testRetiredSwitchesAreFixedWhateverTheLineSays() {
        let store = Store.settings
        let all = Self.retiredOn + Self.retiredOff
        let saved = Dictionary(uniqueKeysWithValues: all.map { ($0, store.object(forKey: $0)) })
        let savedLowPower = Motion.testLowPower
        defer {
            Retired.honoured = true
            for (key, value) in saved {
                if let value { store.set(value, forKey: key) } else { store.removeObject(forKey: key) }
            }
            Motion.testLowPower = savedLowPower
            _ = Preferences()
        }
        Retired.honoured = false
        func check(_ prefs: Preferences, _ said: String) {
            XCTAssertTrue(prefs.undoReopensTab && prefs.videoKeys && VideoKeys.on && prefs.popupWindows
                          && prefs.frontLinksBeside && prefs.swipeBackCloses && prefs.readerFollowsLook, said)
            XCTAssertTrue(prefs.capturesPages && prefs.sitesStyles && SiteStyles.shared.on && prefs.homeGrid, said)
            XCTAssertTrue(prefs.lightMotion && prefs.floatMinimizes && Float.minimizes && prefs.pinFolders, said)
            XCTAssertTrue(prefs.commandBar && prefs.showsPlayer && prefs.showsPinCounts && prefs.newTabAfterLast, said)
            XCTAssertTrue(prefs.meetPiP && MeetPiP.on && prefs.pinPreviews && prefs.holdsHistory && PageView.holdsHistory, said)
            XCTAssertTrue(prefs.showsUpdateReady && prefs.pinsKeepSite && prefs.pinsGoHome && prefs.pinsPeek, said)
            XCTAssertTrue(prefs.recentInNewTab, said)
            XCTAssertFalse(prefs.showsReading || prefs.tabsGive || prefs.readsTwins || prefs.fieldHidesPage
                           || prefs.tabClickAddressOnly, said)
            Motion.testLowPower = true
            XCTAssertTrue(Motion.savingPower, said)
            store.set("dark", forKey: "reader.look")
            XCTAssertEqual(Reader.look, .dark, said)
            store.removeObject(forKey: "reader.look")
        }

        all.forEach(store.removeObject(forKey:))
        check(Preferences(), "no line")
        XCTAssertTrue(Retired.earlier().isEmpty, "no group while lines aren't read")
        XCTAssertTrue(all.allSatisfy { store.object(forKey: $0) == nil }, "nothing written for a fixed switch")

        // A line the other way, not read here: left where it is.
        Self.retiredOn.forEach { store.set(false, forKey: $0) }
        Self.retiredOff.forEach { store.set(true, forKey: $0) }
        let prefs = Preferences()
        check(prefs, "an old line the other way")
        prefs.reread()
        check(prefs, "read again from the file")
        XCTAssertTrue(Self.retiredOn.allSatisfy { store.object(forKey: $0) as? Bool == false }, "old lines left alone")
        XCTAssertTrue(Self.retiredOff.allSatisfy { store.object(forKey: $0) as? Bool == true }, "old lines left alone")
    }

    func testInlinePredictionsFollowTheMacUntilChosen() {
        let store = Store.settings
        let saved = store.object(forKey: "inlinePredictions")
        let kept = UserDefaults.standard.object(forKey: Preferences.inlinePredictionsKey)
        defer {
            if let saved { store.set(saved, forKey: "inlinePredictions") } else { store.removeObject(forKey: "inlinePredictions") }
            if let kept { UserDefaults.standard.set(kept, forKey: Preferences.inlinePredictionsKey) }
            else { UserDefaults.standard.removeObject(forKey: Preferences.inlinePredictionsKey) }
        }
        store.removeObject(forKey: "inlinePredictions")
        // An earlier build's false, written with no choice made, goes.
        UserDefaults.standard.set(false, forKey: Preferences.inlinePredictionsKey)
        let fresh = Preferences()
        XCTAssertEqual(fresh.inlinePredictions, Preferences.macPredicts)
        XCTAssertNil(UserDefaults.standard.persistentDomain(forName: Bundle.main.bundleIdentifier ?? "")?[Preferences.inlinePredictionsKey])
        XCTAssertNil(store.object(forKey: "inlinePredictions"))

        store.set(false, forKey: "inlinePredictions")
        let chosen = Preferences()
        XCTAssertFalse(chosen.inlinePredictions)
        XCTAssertEqual(UserDefaults.standard.object(forKey: Preferences.inlinePredictionsKey) as? Bool, false)
    }

    /// Every retired switch has its row in Your earlier choices, under the
    /// value built in for it, and a property it sets.
    func testEveryRetiredSwitchIsListed() {
        let lines = Set(Retired.switches.flatMap { $0.key == "pins.keep" ? ["pins.home", "pins.peek"] : [$0.key] })
        XCTAssertEqual(lines, Set(Self.retiredOn + Self.retiredOff))
        XCTAssertEqual(Set(Retired.switches.filter { !$0.builtIn }.map(\.key)), Set(Self.retiredOff))
        XCTAssertEqual(Retired.switches.count, Set(Retired.switches.map(\.key)).count, "one row each")
        let prefs = Preferences()
        for item in Retired.switches {
            prefs.setRetired(item.key, !item.builtIn)
            XCTAssertEqual(prefs.retired(item.key), !item.builtIn, item.key)
            prefs.setRetired(item.key, item.builtIn)
            XCTAssertEqual(prefs.retired(item.key), item.builtIn, item.key)
        }
    }

    /// 28 Nov 2026 (Drice's "Show counts on pins", off long before, came
    /// back on with the cut): a line someone left on a retired switch is
    /// their choice and stands; no line is what is built in; Your earlier
    /// choices lists only the switches set the other way, and putting one
    /// back to what is built in takes its line away.
    func testEarlierChoicesStand() {
        let store = Store.settings
        let all = Self.retiredOn + Self.retiredOff
        let saved = Dictionary(uniqueKeysWithValues: all.map { ($0, store.object(forKey: $0)) })
        let savedLowPower = Motion.testLowPower
        defer {
            Retired.honoured = true
            for (key, value) in saved {
                if let value { store.set(value, forKey: key) } else { store.removeObject(forKey: key) }
            }
            Motion.testLowPower = savedLowPower
            _ = Preferences()
        }
        Retired.honoured = true
        all.forEach(store.removeObject(forKey:))
        let fresh = Preferences()
        XCTAssertTrue(fresh.showsPinCounts && fresh.undoReopensTab && fresh.pinsKeepSite && fresh.meetPiP && MeetPiP.on)
        XCTAssertFalse(fresh.showsReading || fresh.tabsGive)
        XCTAssertTrue(Retired.earlier().isEmpty, "never touched: no group")
        XCTAssertTrue(all.allSatisfy { store.object(forKey: $0) == nil }, "nothing written")

        // Lines saying what is built in: nothing to list.
        Self.retiredOn.forEach { store.set(true, forKey: $0) }
        Self.retiredOff.forEach { store.set(false, forKey: $0) }
        XCTAssertTrue(Retired.earlier().isEmpty, "a line that agrees is no earlier choice")

        // The case Drice met, alone.
        all.forEach(store.removeObject(forKey:))
        store.set(false, forKey: "tabs.pinCounts")
        store.set(true, forKey: "tabs.give")
        var prefs = Preferences()
        XCTAssertFalse(prefs.showsPinCounts, "pin counts turned off stay off")
        XCTAssertTrue(prefs.tabsGive, "tabs that give, turned on, stay on")
        XCTAssertTrue(prefs.undoReopensTab, "the rest as built in")
        XCTAssertEqual(Retired.earlier().map(\.key), ["tabs.pinCounts", "tabs.give"])
        XCTAssertEqual(Retired.earlier().first?.title, "Show counts on pins")
        prefs.reread()
        XCTAssertFalse(prefs.showsPinCounts, "read again, still off")

        // Turned back on from the group: built in again, the line gone.
        prefs.setRetired("tabs.pinCounts", true)
        XCTAssertTrue(prefs.showsPinCounts)
        XCTAssertNil(store.object(forKey: "tabs.pinCounts"))
        XCTAssertEqual(Retired.earlier().map(\.key), ["tabs.give"])
        // Flipped the other way again from the group: a choice once more.
        prefs.setRetired("tabs.pinCounts", false)
        XCTAssertEqual(store.object(forKey: "tabs.pinCounts") as? Bool, false)

        // Every switch set the other way: each followed, each listed.
        Self.retiredOn.forEach { store.set(false, forKey: $0) }
        Self.retiredOff.forEach { store.set(true, forKey: $0) }
        prefs = Preferences()
        XCTAssertFalse(prefs.undoReopensTab || prefs.videoKeys || VideoKeys.on || prefs.popupWindows
                       || prefs.frontLinksBeside || prefs.swipeBackCloses || prefs.readerFollowsLook)
        XCTAssertFalse(prefs.capturesPages || prefs.sitesStyles || SiteStyles.shared.on || prefs.homeGrid)
        XCTAssertFalse(prefs.lightMotion || prefs.floatMinimizes || Float.minimizes || prefs.pinFolders)
        XCTAssertFalse(prefs.commandBar || prefs.showsPlayer || prefs.showsPinCounts || prefs.newTabAfterLast)
        XCTAssertFalse(prefs.meetPiP || MeetPiP.on || prefs.pinPreviews || prefs.holdsHistory || PageView.holdsHistory)
        XCTAssertFalse(prefs.showsUpdateReady || prefs.pinsKeepSite || prefs.recentInNewTab)
        XCTAssertTrue(prefs.showsReading && prefs.tabsGive && prefs.readsTwins && prefs.fieldHidesPage
                      && prefs.tabClickAddressOnly)
        Motion.testLowPower = true
        XCTAssertFalse(Motion.savingPower, "Low Power motion turned off stays off")
        store.set("dark", forKey: "reader.look")
        XCTAssertEqual(Reader.look, .light, "reading mode that didn't follow the look still doesn't")
        store.removeObject(forKey: "reader.look")
        XCTAssertEqual(Set(Retired.earlier().map(\.key)), Set(Retired.switches.map(\.key)))

        // Pins keep their site: one of its two lines turned off is off.
        all.forEach(store.removeObject(forKey:))
        store.set(false, forKey: "pins.home")
        XCTAssertFalse(Preferences().pinsKeepSite)
        XCTAssertEqual(Retired.earlier().map(\.key), ["pins.keep"])
        store.set(true, forKey: "pins.peek")
        XCTAssertTrue(Preferences().pinsKeepSite, "either on is on")
        XCTAssertTrue(Retired.earlier().isEmpty)
    }

    /// Another Mac's line on a retired switch is never taken outside a test
    /// world: a Mac that never had it keeps what is built in, and a choice
    /// made here isn't overwritten.
    func testRetiredLinesDontComeFromAnotherMac() {
        let store = Store.settings
        let saved = ["pins.home", "pins.peek"].map { ($0, store.object(forKey: $0)) }
        defer {
            Retired.synced = Store.testing
            for (key, value) in saved {
                if let value { store.set(value, forKey: key) } else { store.removeObject(forKey: key) }
            }
            _ = Preferences()
        }
        XCTAssertTrue(Retired.honoured, "lines are read outside tests too")
        store.removeObject(forKey: "pins.home")
        store.removeObject(forKey: "pins.peek")
        let prefs = Preferences()
        Retired.synced = false
        SyncSettings.apply(["set:pins.home": "false"], to: prefs)
        XCTAssertTrue(prefs.pinsGoHome, "another Mac's off isn't taken")
        XCTAssertNil(store.object(forKey: "pins.home"), "and nothing is written")
        store.set(false, forKey: "pins.home")
        let chose = Preferences()
        SyncSettings.apply(["set:pins.home": "true"], to: chose)
        XCTAssertFalse(chose.pinsGoHome, "a choice made here stands")
        XCTAssertEqual(store.object(forKey: "pins.home") as? Bool, false)
    }

    func testWheelGlideSpringIsMonotonicConservesDistanceAndClampsFrameDrops() {
        var spring = WheelGlide.Spring()
        spring.add(CGVector(dx: 0, dy: -WheelGlide.line))
        var deltas: [CGFloat] = []
        var settled = false
        for _ in 0..<120 {
            let result = spring.step(dt: 1.0 / 120)
            deltas.append(result.delta.dy)
            if result.settled {
                settled = true
                break
            }
        }
        XCTAssertTrue(settled, "Single notch settles cleanly")
        XCTAssertEqual(deltas.reduce(0, +), -WheelGlide.line, "Exact pixel distance conserved")
        XCTAssertTrue(deltas.allSatisfy { $0 <= 0 }, "No overshoot or reverse step")
        // Smooth ramp-in: first 120 Hz frame does not spike higher than the peak frame.
        let peak = deltas.map { abs($0) }.max() ?? 0
        XCTAssertLessThan(abs(deltas.first ?? 0), peak, "Spring ramps in smoothly instead of spiking on frame 1")

        // A heavy-page main-thread stall (e.g. 150 ms) is clamped to maxFrame so it cannot jump.
        var stalled = WheelGlide.Spring()
        stalled.add(CGVector(dx: 0, dy: -WheelGlide.line * 3))
        let firstJump = stalled.step(dt: 0.15)
        XCTAssertFalse(firstJump.settled)
        XCTAssertLessThan(abs(firstJump.delta.dy), WheelGlide.line, "Frame-drop clamp prevents huge jumps on stalled frames")

        // Chaining notches mid-glide conserves total distance; reversing direction drops leftover momentum.
        var chained = WheelGlide.Spring()
        chained.add(CGVector(dx: 0, dy: -WheelGlide.line))
        for _ in 0..<6 { _ = chained.step(dt: 1.0 / 120) }
        chained.add(CGVector(dx: 0, dy: -WheelGlide.line))
        var total = chained.done.dy
        for _ in 0..<160 {
            let r = chained.step(dt: 1.0 / 120)
            total += r.delta.dy
            if r.settled { break }
        }
        XCTAssertEqual(total, -WheelGlide.line * 2, "Chained notches conserve full distance")

        var reversed = WheelGlide.Spring()
        reversed.add(CGVector(dx: 0, dy: -WheelGlide.line * 2))
        for _ in 0..<4 { _ = reversed.step(dt: 1.0 / 120) }
        let atTurn = reversed.moved.dy
        reversed.add(CGVector(dx: 0, dy: WheelGlide.line))
        XCTAssertEqual(reversed.velocity.dy, 0, "Reversing scroll direction resets momentum immediately")
        XCTAssertEqual(reversed.target.dy, atTurn + WheelGlide.line, accuracy: 0.001)
    }
}
