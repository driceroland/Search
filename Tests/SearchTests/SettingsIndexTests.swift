import XCTest
@testable import Search

/// Settings' rows (SettingsIndex): merged controls write the keys the two
/// switches did, new defaults reach only keys never touched, and an
/// explicit off on a switch that left Settings stays off.
@MainActor
final class SettingsIndexTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    private let touched = ["sidebar", "sidebar.position", "tabs.sleep", SleepPace.key, "float.leave", "float.away",
                           "pins.home", "pins.peek", "links.peek", "links.peekClick", "pages.120", "pages.120.mode",
                           "swipe.history", "tabs.address", "links.show", "float.flicks", "spaces", "pins.list",
                           "newtab.floating", "search.shift", "search.shiftCustom", "tabs.swipeBackCloses",
                           "tabs.memory", "tabs.pullRequestStatus", "fold.loadingLine", "pins.colours", "pins.sameTab",
                           "passwords.save", "passwords.fill", "passwords.generate",
                           "passwords.apple", "passwords.apple.keep", "passwords.messages", "passwords.apple.save", "window.glass", "layout.cards", "markdown.local",
                           "tabs.closeGroupedTabs", "tabs.copySelectedAddresses", "tabs.groupColourBelow", "find.center",
                           "float.style", YouTubePiPSkip.key, "tabs.keepAwakeRing", "links.peek.mission", "sidebar.liveReflow",
                           "tabs.closeAfterApp", "sidebar.expandPlayers"]

    private func fresh(_ body: () -> Void) {
        let saved = touched.map { ($0, Store.settings.object(forKey: $0)) }
        defer { for (key, value) in saved { Store.settings.set(value, forKey: key) } }
        touched.forEach(Store.settings.removeObject(forKey:))
        body()
    }

    func testIdsAreUniqueAndEveryGroupIsReal() {
        XCTAssertEqual(Set(SettingsIndex.items.map(\.id)).count, SettingsIndex.items.count)
        for item in SettingsIndex.items {
            XCTAssertNotNil(SettingsIndex.group(item.group), item.id)
            XCTAssertLessThanOrEqual(item.detail.count, 90, item.id)
            if let parent = item.parent { XCTAssertNotNil(SettingsIndex.item(parent), item.id) }
        }
    }

    func testMarkdownPreviewsDefaultOnAndRespectSavedChoices() {
        fresh {
            let prefs = Preferences()
            XCTAssertTrue(prefs.localMarkdown)
            XCTAssertNil(Store.settings.object(forKey: "markdown.local"))
            XCTAssertTrue(SettingsIndex.find("markdown").contains { $0.id == "markdown.local" })
            prefs.localMarkdown = false
            XCTAssertFalse(Preferences().localMarkdown)
            prefs.localMarkdown = true
            XCTAssertTrue(Preferences().localMarkdown)
        }
    }

    func testMessageCodesDefaultOffAndRememberAnExplicitChoice() {
        fresh {
            let prefs = Preferences()
            XCTAssertFalse(prefs.offersMessageCodes)
            XCTAssertNil(Store.settings.object(forKey: "passwords.messages"))
            for term in ["SMS", "iMessage", "OTP"] {
                XCTAssertTrue(SettingsIndex.find(term).contains { $0.id == "passwords.messages" }, term)
            }
            prefs.offersMessageCodes = true
            XCTAssertTrue(Preferences().offersMessageCodes)
            prefs.offersMessageCodes = false
            XCTAssertFalse(Preferences().offersMessageCodes)
        }
    }

    func testClosingGroupedTabsIsFindableAndOptIn() throws {
        let key = "tabs.closeGroupedTabs"
        let row = try XCTUnwrap(SettingsIndex.item(key))
        XCTAssertEqual(row.group, "closing")
        XCTAssertTrue(row.advanced)
        XCTAssertEqual(row.within, "tabs.closeShortcut")
        for words in ["cmd w", "tab groups", "put away", "gray tab"] {
            XCTAssertTrue(SettingsIndex.find(words).contains { $0.id == key }, words)
        }
        fresh {
            let prefs = Preferences()
            XCTAssertFalse(prefs.closesGroupedTabs)
            XCTAssertNil(Store.settings.object(forKey: key))
            prefs.closesGroupedTabs = true
            XCTAssertTrue(Preferences().closesGroupedTabs)
            prefs.closesGroupedTabs = false
            XCTAssertFalse(Preferences().closesGroupedTabs)
        }
    }

    func testFolderColorIsFindableWithEitherSpelling() {
        for query in ["folder color", "folder colour"] {
            XCTAssertTrue(SettingsIndex.find(query).contains { $0.id == "pins.folders" }, query)
        }
    }

    func testHorizontalPinFoldersIsASettingLineForTopTabs() throws {
        let row = try XCTUnwrap(SettingsIndex.item("pins.folders"))
        let line = try XCTUnwrap(SettingsIndex.item("tabs.horizontalPinFolders"))
        XCTAssertEqual(line.within, row.id)
        XCTAssertFalse(row.findOnly)
        XCTAssertFalse(line.findOnly)
        XCTAssertTrue(SettingsIndex.advanced(of: .spaces).contains { $0.id == row.id })
        XCTAssertFalse(SettingsIndex.drawn.contains { $0.id == line.id })
        XCTAssertTrue(SettingsIndex.find("horizontal tab bar").contains { $0.id == line.id })

        let prefs = Shared.prefs
        let sidebar = prefs.sidebar
        defer { prefs.sidebar = sidebar }
        prefs.sidebar = false
        XCTAssertTrue(SettingsIndex.applies(row, prefs))
        XCTAssertTrue(SettingsIndex.applies(line, prefs))
        XCTAssertEqual(SettingsIndex.drawnOnce([row, line], prefs).map(\.id), [row.id])
        prefs.sidebar = true
        XCTAssertTrue(SettingsIndex.applies(row, prefs), "Sidebar keeps the existing peek controls")
        XCTAssertFalse(SettingsIndex.applies(line, prefs))
    }

    func testGroupColourBelowTheLastTabIsOptIn() {
        let key = "tabs.groupColourBelow"
        for query in ["group colour", "group color", "bottom inset"] {
            XCTAssertTrue(SettingsIndex.find(query).contains {
                $0.id == key && $0.page == .tabs && $0.advanced && $0.within == "tabs.marks"
            }, query)
        }
        fresh {
            let prefs = Preferences()
            XCTAssertFalse(prefs.showsGroupColourBelowTabs)
            XCTAssertNil(Store.settings.object(forKey: key))
            prefs.showsGroupColourBelowTabs = true
            XCTAssertTrue(Preferences().showsGroupColourBelowTabs)
            prefs.showsGroupColourBelowTabs = false
            XCTAssertFalse(Preferences().showsGroupColourBelowTabs)
        }
    }

    func testExpandPlayerIsOptInAndWithinTheColumn() throws {
        let key = "sidebar.expandPlayers"
        let row = try XCTUnwrap(SettingsIndex.item(key))
        XCTAssertEqual(row.within, "window.column")
        XCTAssertEqual(row.group, "window")
        XCTAssertTrue(row.advanced)
        XCTAssertFalse(row.findOnly)
        for query in ["expand player", "seek", "volume"] {
            XCTAssertTrue(SettingsIndex.find(query).contains { $0.id == key }, query)
        }
        fresh {
            let prefs = Preferences()
            XCTAssertFalse(prefs.expandPlayers)
            XCTAssertNil(Store.settings.object(forKey: key))
            prefs.expandPlayers = true
            XCTAssertTrue(Preferences().expandPlayers)
            prefs.expandPlayers = false
            XCTAssertFalse(Preferences().expandPlayers)
        }
    }

    func testCopySelectedTabAddressesIsFindableAndOptIn() {
        let key = "tabs.copySelectedAddresses"
        XCTAssertTrue(SettingsIndex.find("copy multiple tabs").contains { $0.id == key && $0.page == .tabs })
        fresh {
            let prefs = Preferences()
            XCTAssertFalse(prefs.copiesSelectedTabAddresses)
            XCTAssertNil(Store.settings.object(forKey: key))
            prefs.copiesSelectedTabAddresses = true
            XCTAssertTrue(Preferences().copiesSelectedTabAddresses)
        }
    }

    func testYouTubeSkipAdIsFindableAndOptIn() throws {
        let key = YouTubePiPSkip.key
        let row = try XCTUnwrap(SettingsIndex.lines(of: "float.style").first { $0.id == key })
        XCTAssertTrue(SettingsIndex.find("youtube skip ad").contains { $0.id == key && $0.page == .browsing })
        fresh {
            let prefs = Preferences()
            XCTAssertTrue(SettingsIndex.applies(row, prefs))
            XCTAssertFalse(prefs.floatYouTubeSkipAd)
            XCTAssertTrue(SettingsIndex.apply(key, true, to: prefs))
            XCTAssertTrue(Preferences().floatYouTubeSkipAd)
            XCTAssertTrue(SettingsIndex.apply(key, false, to: prefs))
            XCTAssertFalse(Preferences().floatYouTubeSkipAd)
            Store.settings.set(FloatStyle.system.rawValue, forKey: "float.style")
            XCTAssertFalse(SettingsIndex.applies(row, Preferences()))
        }
    }

    /// Plain words on the rows (idea 1411): the jargon is out of the titles and
    /// details, and the old words still find the rows.
    func testPlainWordsAndTheOldOnesStillFind() {
        let jargon = ["socket", "CSS", "keychain", "cross-site", "Global Privacy Control", "http://", "Liquid Glass that"]
        for item in SettingsIndex.items {
            for word in jargon {
                XCTAssertFalse((item.title + " " + item.detail).localizedCaseInsensitiveContains(word), "\(item.id): \(word)")
            }
        }
        for (words, id) in [("cross-site", "sites.keep"), ("itp", "sites.keep"), ("gclid", "privacy.clickIDs"),
                            ("global privacy control", "privacy.gpc"), ("socket", "bench"), ("css", "sites.styles"),
                            ("keychain", "passwords.open"), ("https", "privacy.httpsFirst")] {
            // A row for a feature this Mac's WebKit lacks isn't listed at all.
            guard SettingsIndex.item(id) != nil else { continue }
            XCTAssertTrue(SettingsIndex.find(words).contains { $0.id == id }, words)
        }
    }

    func testFullURLSettingIsFindableByAddressAndProtocol() {
        let row = SettingsIndex.item("address.shown")
        XCTAssertEqual(row?.title, "Always show the address bar")
        XCTAssertEqual(row?.group, "window")
        for word in ["full URL", "address bar", "HTTPS", "protocol"] {
            XCTAssertTrue(SettingsIndex.find(word).contains { $0.id == "address.shown" }, word)
        }
    }

    func testMissionControlForPeeksIsFindableAndOptIn() throws {
        let key = "links.peek.mission"
        let row = try XCTUnwrap(SettingsIndex.item(key))
        XCTAssertEqual(row.group, "mouse")
        XCTAssertTrue(row.advanced)
        XCTAssertEqual(row.within, "peek.split")
        for words in ["mission control", "every peek", "grid", "overview"] {
            XCTAssertTrue(SettingsIndex.find(words).contains { $0.id == key }, words)
        }
        fresh {
            let prefs = Preferences()
            XCTAssertFalse(prefs.peekMissionControl)
            XCTAssertNil(Store.settings.object(forKey: key))
            prefs.peekMissionControl = true
            XCTAssertTrue(Preferences().peekMissionControl)
            prefs.peekMissionControl = false
            XCTAssertFalse(Preferences().peekMissionControl)
        }
    }

    /// The leftover tab a link opened closes once the app has the link: a
    /// row of Closing and switching, off unless turned on, findable by the
    /// apps it is for.
    func testCloseAfterAppIsFindableAndOptIn() throws {
        let key = "tabs.closeAfterApp"
        let row = try XCTUnwrap(SettingsIndex.item(key))
        XCTAssertEqual(row.group, "closing")
        XCTAssertEqual(row.page, .tabs)
        XCTAssertEqual(row.within, "tabs.closeGoesBack")
        XCTAssertFalse(row.advanced)
        XCTAssertEqual(row.keys, [key])
        for words in ["zoom", "teams", "meeting", "open in app", "leftover"] {
            XCTAssertTrue(SettingsIndex.find(words).contains { $0.id == key }, words)
        }
        fresh {
            let prefs = Preferences()
            XCTAssertFalse(prefs.closesLeftoverTabs, "off with nothing written")
            XCTAssertNil(Store.settings.object(forKey: key))
            XCTAssertTrue(SettingsIndex.applies(row, prefs))
            prefs.closesLeftoverTabs = true
            XCTAssertTrue(Preferences().closesLeftoverTabs, "turned on, it stays on")
            prefs.closesLeftoverTabs = false
            XCTAssertFalse(Preferences().closesLeftoverTabs)
        }
    }

    func testCenterFindMatchesSetting() {
        let row = SettingsIndex.item("find.center")
        XCTAssertEqual(row?.group, "pages")
        XCTAssertEqual(row?.advanced, true)
        XCTAssertEqual(row?.keys, ["find.center"])
        XCTAssertTrue(SettingsIndex.find("cmd f").contains { $0.id == "find.center" })
        fresh {
            let prefs = Preferences()
            XCTAssertFalse(prefs.findCenters)
            prefs.findCenters = true
            XCTAssertTrue(Preferences().findCenters)
            prefs.findCenters = false
            XCTAssertFalse(Preferences().findCenters)
        }
    }

    func testExternalLinkDestinationIsFindableWithOrWithoutSpaces() throws {
        let row = try XCTUnwrap(SettingsIndex.item(Preferences.littleKey))
        XCTAssertEqual(row.page, .browsing)
        XCTAssertEqual(row.group, "links")
        XCTAssertFalse(row.advanced)
        XCTAssertEqual(row.keys, [Preferences.littleKey])
        for words in ["external links", "small window", "browser tab", "last-used space"] {
            XCTAssertTrue(SettingsIndex.find(words).contains { $0.id == row.id }, words)
        }
        fresh {
            let prefs = Preferences()
            prefs.usesSpaces = false
            XCTAssertTrue(SettingsIndex.applies(row, prefs))
            prefs.usesSpaces = true
            XCTAssertTrue(SettingsIndex.applies(row, prefs))
        }
    }

    func testOldSectionNames() {
        XCTAssertEqual(SettingsPanel.Page.named("shortcuts"), .keyboard)
        XCTAssertEqual(SettingsPanel.Page.named("downloads"), .general)
        XCTAssertEqual(SettingsPanel.Page.named("profiles"), .spaces)
        XCTAssertEqual(SettingsPanel.Page.named("privacy"), .privacy)
        XCTAssertEqual(SettingsPanel.Page.named("sign-ins"), .signIns)
        XCTAssertEqual(SettingsPanel.Page.named("signins"), .signIns)
        XCTAssertEqual(SettingsPanel.Page.named("sign ins"), .signIns)
        // Reached from a line in the Spaces row, not a rail row of its own.
        XCTAssertEqual(SettingsIndex.item("signins.manage")?.page, .spaces)
        XCTAssertEqual(SettingsIndex.item("signins.manage")?.within, "spaces")
        XCTAssertTrue(SettingsIndex.find("shared sign-ins").contains { $0.id == "signins.manage" })
        XCTAssertFalse(SettingsPanel.Page.blocks.flatMap { $0 }.contains(.signIns))
        XCTAssertEqual(SettingsPanel.Page.signIns.railPage, .spaces)
    }

    func testDefaultsForUntouchedKeys() {
        fresh {
            let prefs = Preferences()
            XCTAssertTrue(prefs.pinsKeepSite)
            XCTAssertEqual(prefs.fastPages, .never)
            XCTAssertTrue(prefs.holdsHistory)
            XCTAssertTrue(prefs.showsAddress)
            XCTAssertEqual(prefs.sleepChoice, .normal)
            XCTAssertEqual(prefs.floatOwn, .tabs)
            XCTAssertEqual(prefs.peekChoice, .shift)
            // Nothing written just for reading them.
            for key in ["pins.home", "pins.peek", "pages.120.mode", "swipe.history", "tabs.address"] {
                XCTAssertNil(Store.settings.object(forKey: key), key)
            }
        }
    }

    /// The loading line (27 Nov 2026): off, however 1.0.21 or 1.0.22 left
    /// things; only a switch turned on by hand counts.
    func testLoadingLineOffUnlessTurnedOn() {
        fresh {
            XCTAssertFalse(Preferences().showsLoadingLine)
            XCTAssertNil(Store.settings.object(forKey: "fold.loadingLine"), "nothing written for the default")
            Store.settings.set(false, forKey: "fold.loadingLine")
            XCTAssertFalse(Preferences().showsLoadingLine)
            Store.settings.set(true, forKey: "fold.loadingLine")
            XCTAssertTrue(Preferences().showsLoadingLine, "turned on by hand, it stays on")
        }
    }

    func testSameTabAcrossSpacesIsOffByDefaultAndFindable() {
        fresh {
            let prefs = Preferences()
            let key = "pins.sameTab"
            XCTAssertFalse(prefs.pinsSameTab)
            XCTAssertNil(Store.settings.object(forKey: key))
            let row = SettingsIndex.item(key)
            XCTAssertEqual(row?.keys, [key])
            // A line of More for spaces, under Advanced, beside the other
            // switches that only apply with Spaces on.
            XCTAssertEqual(row?.within, "spaces.extras")
            XCTAssertEqual(row?.advanced, true)
            XCTAssertEqual(row?.group, "spaces")
            XCTAssertEqual(row?.page, .spaces)
            XCTAssertTrue(SettingsIndex.find("shared pins video").contains { $0.id == key })
            if let row {
                prefs.usesSpaces = false
                XCTAssertFalse(SettingsIndex.applies(row, prefs))
                prefs.usesSpaces = true
                XCTAssertTrue(SettingsIndex.applies(row, prefs))
            }
            XCTAssertTrue(SettingsIndex.apply(key, true, to: prefs))
            XCTAssertTrue(Preferences().pinsSameTab)
        }
    }

    /// Dark layer: none until asked for, inside the Glass row with spaces on
    /// or off, and kept.
    func testDarkLayerSitsInTheGlassRow() {
        fresh {
            let prefs = Preferences()
            guard let row = SettingsIndex.item("window.glass.dark") else { return XCTFail("no row") }
            XCTAssertEqual(prefs.glassDark, 0)
            XCTAssertEqual(row.within, "window.glass")
            prefs.glass = false
            XCTAssertFalse(SettingsIndex.applies(row, prefs))
            XCTAssertEqual(SettingsIndex.needs(row, prefs), "Only with Glass on, in Appearance › Window")
            prefs.glass = true
            for spaces in [true, false] {
                prefs.usesSpaces = spaces
                XCTAssertTrue(SettingsIndex.applies(row, prefs))
            }
            prefs.glassDark = 0.5
            XCTAssertEqual(Preferences().glassDark, 0.5)
        }
    }

    /// Grain and Transparency found with Glass off said to look in the
    /// space's Colour…, which has no Glass section then: they name Glass.
    func testGlassLinesDimmedSayWhatTheyNeed() {
        fresh {
            let prefs = Preferences()
            for key in ["window.glass.grain", "window.glass.clear"] {
                guard let row = SettingsIndex.item(key) else { return XCTFail(key) }
                XCTAssertTrue(SettingsIndex.find("grain").contains { $0.id == "window.glass.grain" })
                prefs.glass = false
                prefs.usesSpaces = true
                XCTAssertFalse(SettingsIndex.applies(row, prefs))
                XCTAssertEqual(SettingsIndex.needs(row, prefs), "Only with Glass on, in Appearance › Window")
                prefs.usesSpaces = false
                XCTAssertFalse(SettingsIndex.applies(row, prefs))
                XCTAssertEqual(SettingsIndex.needs(row, prefs), "Only with Glass on, in Appearance › Window")
                prefs.glass = true
                prefs.usesSpaces = true
                XCTAssertFalse(SettingsIndex.applies(row, prefs))
                XCTAssertEqual(SettingsIndex.needs(row, prefs), "With spaces on, in the space's menu › Colour…")
                prefs.usesSpaces = false
                XCTAssertTrue(SettingsIndex.applies(row, prefs))
            }
        }
    }

    func testFullScreenCardSearchNamesBothRequirements() throws {
        let row = try XCTUnwrap(SettingsIndex.find("full screen").first { $0.id == "layout.cardsFullScreen" })
        fresh {
            let prefs = Preferences()
            prefs.sidebar = true
            prefs.cards = false
            XCTAssertFalse(SettingsIndex.applies(row, prefs))
            XCTAssertEqual(SettingsIndex.needs(row, prefs), "Only with the tabs down a side and The page as a card on")
            prefs.cards = true
            XCTAssertTrue(SettingsIndex.applies(row, prefs))
            prefs.sidebar = false
            XCTAssertFalse(SettingsIndex.applies(row, prefs))
        }
    }

    func testInWindowFullScreenIsFindableAndOffByDefault() {
        let key = InWindowFullScreen.key
        let saved = Store.settings.object(forKey: key)
        defer {
            Store.settings.set(saved, forKey: key)
            InWindowFullScreen.updatePages()
        }
        Store.settings.removeObject(forKey: key)
        let prefs = Preferences()
        XCTAssertFalse(prefs.fullScreenInWindow)
        let row = SettingsIndex.find("in-window fullscreen").first { $0.id == key }
        XCTAssertEqual(row?.within, "fullscreen.extras")
        XCTAssertEqual(row?.advanced, true)
        XCTAssertTrue(SettingsIndex.apply(key, true, to: prefs))
        XCTAssertTrue(Preferences().fullScreenInWindow)
        XCTAssertTrue(SettingsIndex.apply(key, false, to: prefs))
        XCTAssertFalse(Preferences().fullScreenInWindow)
    }

    func testKeepBrowsingOnSeparateDesktopHidesWithInWindowFullScreen() {
        let prefs = Preferences()
        let row = SettingsIndex.item("fullscreen.keepsWindow")
        XCTAssertNotNil(row)
        prefs.fullScreenInWindow = false
        if InWindowFullScreen.available {
            XCTAssertTrue(SettingsIndex.applies(row!, prefs))
            prefs.fullScreenInWindow = true
            XCTAssertFalse(SettingsIndex.applies(row!, prefs))
        }
    }

    func testStrongPasswordSuggestionsRequireAppleSavingAndFilling() throws {
        let item = try XCTUnwrap(SettingsIndex.item("passwords.generate"))
        fresh {
            let prefs = Preferences()
            XCTAssertFalse(prefs.generatesPasswords)
            prefs.applePasswords = true
            prefs.fillsPasswords = true
            prefs.savesPasswords = true
            XCTAssertFalse(SettingsIndex.applies(item, prefs))
            prefs.savesToApplePasswords = true
            if #available(macOS 15.4, *) { XCTAssertTrue(SettingsIndex.applies(item, prefs)) }
            prefs.generatesPasswords = true
            XCTAssertTrue(Preferences().generatesPasswords)
            prefs.fillsPasswords = false
            XCTAssertFalse(SettingsIndex.applies(item, prefs))
        }
    }

    func testStrongPasswordHintNamesTheMissingSettingInEitherTabLayout() throws {
        let item = try XCTUnwrap(SettingsIndex.find("Suggest strong passwords").first { $0.id == "passwords.generate" })
        XCTAssertTrue(SettingsIndex.needs(item).contains("Apple Passwords"))
        let requirements: [(ReferenceWritableKeyPath<Preferences, Bool>, String)] = [
            (\.applePasswords, "passwords.apple"),
            (\.savesPasswords, "passwords.save"),
            (\.fillsPasswords, "passwords.fill"),
            (\.savesToApplePasswords, "passwords.apple.save")
        ]
        fresh {
            let prefs = Preferences()
            for (key, _) in requirements { prefs[keyPath: key] = true }
            guard #available(macOS 15.4, *) else {
                XCTAssertFalse(SettingsIndex.applies(item, prefs))
                XCTAssertTrue(SettingsIndex.needs(item, prefs).contains("macOS 15.4"))
                return
            }
            for sidebar in [false, true] {
                prefs.sidebar = sidebar
                for (key, id) in requirements {
                    prefs[keyPath: key] = false
                    XCTAssertFalse(SettingsIndex.applies(item, prefs), id)
                    XCTAssertEqual(SettingsIndex.needs(item, prefs), "Turn on \(SettingsIndex.item(id)?.title ?? id)")
                    prefs[keyPath: key] = true
                }
                XCTAssertTrue(SettingsIndex.applies(item, prefs))
            }
        }
    }

    func testApplePasswordsDetailNamesTheFillInSignInsSetting() throws {
        let apple = try XCTUnwrap(SettingsIndex.item("passwords.apple"))
        let fill = try XCTUnwrap(SettingsIndex.item("passwords.fill"))
        XCTAssertTrue(apple.detail.contains(fill.title), "the row should name the setting that controls suggestions")
    }

    func testApplePasswordSavingIsAnOptInUnderPasswords() throws {
        let id = "passwords.apple.save"
        let row = try XCTUnwrap(SettingsIndex.item(id))
        fresh {
            let prefs = Preferences()
            XCTAssertFalse(prefs.savesToApplePasswords)
            XCTAssertFalse(SettingsIndex.applies(row, prefs))
            prefs.applePasswords = true
            if #available(macOS 15.4, *) { XCTAssertTrue(SettingsIndex.applies(row, prefs)) }
            prefs.savesToApplePasswords = true
            XCTAssertTrue(Preferences().savesToApplePasswords)
            XCTAssertEqual(row.page, .passwords)
            XCTAssertEqual(row.within, "passwords.apple")
            XCTAssertTrue(SettingsIndex.find("save apple passwords").contains { $0.id == id })
        }
    }

    /// Stay connected after Search quits (#1515): No unless chosen, with
    /// nothing written for it, so an idle Search starts no second process;
    /// a row under Apple Passwords' switch, there while it is on.
    func testStayConnectedAfterQuitIsOffUnlessChosen() {
        fresh {
            let key = "passwords.apple.keep"
            XCTAssertFalse(Preferences().appleStaysConnected)
            XCTAssertNil(Store.settings.object(forKey: key), "nothing written for the default")
            let prefs = Preferences()
            prefs.appleStaysConnected = true
            XCTAssertTrue(Preferences().appleStaysConnected, "turned on, it stands")

            let row = SettingsIndex.item(key)
            XCTAssertEqual(row?.keys, [key])
            XCTAssertEqual(row?.within, "passwords.apple", "a line under Apple Passwords' switch")
            XCTAssertEqual(row?.page, .passwords)
            if let row {
                prefs.applePasswords = false
                XCTAssertFalse(SettingsIndex.applies(row, prefs))
                prefs.applePasswords = true
                XCTAssertTrue(SettingsIndex.applies(row, prefs))
            }
            XCTAssertTrue(SettingsIndex.find("apple passwords code").contains { $0.id == key })
        }
    }

    /// A tab's memory on hover (idea 441): off, and nothing written until
    /// the switch is turned on; then it stays on.
    func testTabMemoryOffUnlessTurnedOn() {
        fresh {
            XCTAssertFalse(Preferences().showsTabMemory)
            XCTAssertNil(Store.settings.object(forKey: "tabs.memory"), "nothing written for the default")
            Store.settings.set(false, forKey: "tabs.memory")
            XCTAssertFalse(Preferences().showsTabMemory)
            Store.settings.set(true, forKey: "tabs.memory")
            XCTAssertTrue(Preferences().showsTabMemory, "turned on by hand, it stays on")
            // Found by the words a person would type.
            for word in ["tab memory", "memory on hover", "ram"] {
                XCTAssertTrue(SettingsIndex.find(word).contains { $0.id == "tabs.memory" }, word)
            }
        }
    }

    func testPullRequestStatusIsOptInAndFindable() {
        fresh {
            let key = "tabs.pullRequestStatus"
            let prefs = Preferences()
            XCTAssertFalse(prefs.showsPullRequestStatus)
            XCTAssertNil(Store.settings.object(forKey: key))
            XCTAssertTrue(SettingsIndex.find("GitHub PR").contains { $0.id == key })
            XCTAssertTrue(SettingsIndex.apply(key, true, to: prefs))
            XCTAssertTrue(Preferences().showsPullRequestStatus)
        }
    }

    /// Pinned squares in colour: off by default with nothing written until
    /// turned on, and found by the words a person would type.
    func testPinColoursOffUnlessTurnedOn() {
        fresh {
            XCTAssertFalse(Preferences().pinColours)
            XCTAssertNil(Store.settings.object(forKey: "pins.colours"), "nothing written for the default")
            Store.settings.set(true, forKey: "pins.colours")
            XCTAssertTrue(Preferences().pinColours, "turned on by hand, it stays on")
            for word in ["arc", "border", "ring", "dim"] {
                XCTAssertTrue(SettingsIndex.find(word).contains { $0.id == "pins.colours" }, word)
            }
        }
    }

    /// Ring kept-awake tabs: off by default with nothing written until
    /// turned on, a line under Tab titles and indicators in Tabs ›
    /// Advanced, and found by the words a person would type.
    func testKeepAwakeRingIsOptInAndFindable() throws {
        let key = "tabs.keepAwakeRing"
        let row = try XCTUnwrap(SettingsIndex.item(key))
        XCTAssertEqual(row.keys, [key])
        XCTAssertEqual(row.group, "tabbar")
        XCTAssertEqual(row.page, .tabs)
        XCTAssertTrue(row.advanced)
        XCTAssertEqual(row.within, "tabs.marks")
        for words in ["ring", "kept awake", "icon colours", "keep this site awake"] {
            XCTAssertTrue(SettingsIndex.find(words).contains { $0.id == key }, words)
        }
        fresh {
            let prefs = Preferences()
            XCTAssertFalse(prefs.ringsKeptAwakeTabs)
            XCTAssertNil(Store.settings.object(forKey: key), "nothing written for the default")
            prefs.ringsKeptAwakeTabs = true
            XCTAssertTrue(Preferences().ringsKeptAwakeTabs, "turned on by hand, it stays on")
            prefs.ringsKeptAwakeTabs = false
            XCTAssertFalse(Preferences().ringsKeptAwakeTabs)
        }
    }

    func testExplicitChoicesStand() {
        fresh {
            Store.settings.set(false, forKey: "pages.120")
            Store.settings.set(false, forKey: "swipe.history")
            Store.settings.set(false, forKey: "tabs.address")
            Store.settings.set(false, forKey: "links.show")
            Store.settings.set(false, forKey: "float.flicks")
            Store.settings.set(false, forKey: "pins.home")
            let prefs = Preferences()
            XCTAssertEqual(prefs.fastPages, .never)
            XCTAssertFalse(prefs.holdsHistory)
            XCTAssertFalse(prefs.showsAddress)
            XCTAssertFalse(prefs.showsLinks)
            XCTAssertFalse(prefs.floatFlicks)
            XCTAssertFalse(prefs.pinsKeepSite, "one off, the other never set: off")
            Store.settings.set(true, forKey: "pins.peek")
            XCTAssertTrue(Preferences().pinsKeepSite, "either on: on")
            Store.settings.set(true, forKey: "pages.120")
            XCTAssertEqual(Preferences().fastPages, .always)
        }
    }

    func testMergedControlsWriteTheOldKeys() {
        fresh {
            let prefs = Preferences()
            prefs.tabsLayout = .right
            XCTAssertEqual(Store.settings.object(forKey: "sidebar") as? Bool, true)
            XCTAssertEqual(Store.settings.string(forKey: "sidebar.position"), "right")
            prefs.tabsLayout = .top
            XCTAssertEqual(Store.settings.object(forKey: "sidebar") as? Bool, false)
            prefs.sleepChoice = .never
            XCTAssertEqual(Store.settings.object(forKey: "tabs.sleep") as? Bool, false)
            prefs.sleepChoice = .sooner
            XCTAssertEqual(Store.settings.object(forKey: "tabs.sleep") as? Bool, true)
            XCTAssertEqual(Store.settings.string(forKey: SleepPace.key), "sooner")
            prefs.floatOwn = .tabsOrApps
            XCTAssertEqual(Store.settings.object(forKey: "float.leave") as? Bool, true)
            XCTAssertEqual(Store.settings.object(forKey: "float.away") as? Bool, true)
            prefs.floatOwn = .never
            XCTAssertEqual(Store.settings.object(forKey: "float.leave") as? Bool, false)
            XCTAssertEqual(Store.settings.object(forKey: "float.away") as? Bool, false)
            prefs.pinsKeepSite = false
            XCTAssertEqual(Store.settings.object(forKey: "pins.home") as? Bool, false)
            XCTAssertEqual(Store.settings.object(forKey: "pins.peek") as? Bool, false)
            prefs.peekChoice = .off
            XCTAssertEqual(Store.settings.object(forKey: "links.peek") as? Bool, false)
            prefs.peekChoice = .optionCommand
            XCTAssertEqual(Store.settings.object(forKey: "links.peek") as? Bool, true)
            XCTAssertEqual(Store.settings.string(forKey: "links.peekClick"), "optionCommand")
        }
    }

    func testSetUpLikeArcAndUndo() {
        fresh {
            let prefs = Preferences()
            prefs.pinsKeepSite = false
            // On by default since a35ea540: written off so Set Up has it
            // to turn on, and Undo to put back.
            prefs.swipeBackCloses = false
            let before = prefs.arcSnapshot
            let layout = prefs.tabsLayout
            XCTAssertFalse(prefs.looksLikeArc)
            // The five from 1.0.7, closing tabs after 12 hours and swipe
            // back closing a link's tab; float and peek are on already.
            XCTAssertEqual(prefs.setUpLikeArc().count, 7)
            XCTAssertTrue(prefs.looksLikeArc)
            prefs.restore(before)
            XCTAssertEqual(prefs.tabsLayout, layout)
            XCTAssertFalse(prefs.usesSpaces || prefs.listsPins || prefs.pinsKeepSite || prefs.floatingNewTab)
            XCTAssertEqual(prefs.tabLife, .never)
            XCTAssertFalse(prefs.swipeBackCloses)
        }
    }

    /// Shift-Return's engine (#848): off until picked, kept when picked,
    /// and Off takes the key away again rather than writing an empty one.
    func testShiftEngineOffUntilPicked() {
        fresh {
            XCTAssertNil(Preferences().shiftEngine)
            XCTAssertNil(Store.settings.object(forKey: "search.shift"), "nothing written just for reading it")
            let prefs = Preferences()
            prefs.shiftEngine = .google
            XCTAssertEqual(Store.settings.string(forKey: "search.shift"), "google")
            XCTAssertEqual(Preferences().shiftEngine, .google)
            prefs.shiftEngine = .custom
            prefs.shiftCustom = "https://example.com/?q=%s"
            let again = Preferences()
            XCTAssertEqual(again.shiftEngine, .custom)
            XCTAssertEqual(again.shiftCustom, "https://example.com/?q=%s")
            prefs.shiftEngine = nil
            XCTAssertNil(Store.settings.object(forKey: "search.shift"))
            XCTAssertNil(Preferences().shiftEngine)
            Store.settings.set("not-an-engine", forKey: "search.shift")
            XCTAssertNil(Preferences().shiftEngine, "an unknown name reads as off")
        }
    }

    func testProfileExtensionsShareTheProfilesRowWithoutReplacingNewProfile() throws {
        let row = try XCTUnwrap(SettingsIndex.item("profiles"))
        let toggle = try XCTUnwrap(SettingsIndex.item("profiles.extensions"))
        XCTAssertEqual(row.kind, .action)
        XCTAssertTrue(SettingsIndex.drawn.contains { $0.id == row.id })
        XCTAssertEqual(toggle.within, row.id)
        XCTAssertTrue(SettingsIndex.find("Separate extensions").contains { $0.id == toggle.id })
        XCTAssertTrue(SettingsIndex.applies(row, Preferences()))
    }

    func testProfileExtensionsFollowTheProfileCountAndKeepTheChoice() throws {
        guard #available(macOS 15.4, *) else { return }
        let profiles = Profiles.shared
        let prefs = Shared.prefs
        let before = prefs.profileExtensions
        defer { prefs.profileExtensions = before }
        let toggle = try XCTUnwrap(SettingsIndex.item("profiles.extensions"))
        let row = try XCTUnwrap(SettingsIndex.item("profiles"))
        let work = profiles.add(named: "Work")
        prefs.profileExtensions = true
        XCTAssertTrue(SettingsIndex.applies(toggle, prefs))
        profiles.delete(work.id)

        XCTAssertFalse(SettingsIndex.applies(toggle, prefs))
        XCTAssertTrue(SettingsIndex.applies(row, prefs))
        let hits = SettingsIndex.drawnOnce([row, toggle], prefs)
        XCTAssertTrue(hits.contains { $0.id == toggle.id })
        XCTAssertTrue(prefs.profileExtensions)

        let other = profiles.add(named: "Other")
        defer { profiles.delete(other.id) }
        XCTAssertTrue(SettingsIndex.applies(toggle, prefs))
        XCTAssertTrue(prefs.profileExtensions)
        XCTAssertFalse(SettingsIndex.drawnOnce([row, toggle], prefs).contains { $0.id == toggle.id })
    }

    /// Settings cut in half (Drice, 27 Nov 2026): 163 rows before. At most
    /// half of them on the pages, and about 110 with every page's Advanced
    /// open. A budget: a row added past it takes one out.
    func testHalfAsLong() {
        // Every row written down: macOS 27, or a Mac with Apple
        // Intelligence, offers a few this one may not.
        let drawn = SettingsIndex.written.filter { !$0.findOnly && $0.within == nil }
        let shown = drawn.filter { !$0.advanced }
        XCTAssertLessThanOrEqual(shown.count, 163 / 2, "rows on the pages")
        XCTAssertLessThanOrEqual(drawn.count, 112, "rows with Advanced open")
        // Each page's Advanced holds what it says.
        for page in SettingsPanel.Page.allCases {
            XCTAssertTrue(SettingsIndex.advanced(of: page).allSatisfy { $0.advanced && $0.page == page && $0.within == nil })
            for group in SettingsIndex.groups(of: page) {
                XCTAssertTrue(SettingsIndex.items(in: group.id).allSatisfy { !$0.advanced && $0.within == nil })
            }
        }
    }

    /// A line found with its row is drawn once, under that row; found
    /// alone, it is a row of the results.
    func testALineFoundWithItsRowIsDrawnOnce() {
        let prefs = Shared.prefs
        let before = prefs.roomyTabs
        let beforeSide = prefs.sidebar
        defer {
            prefs.roomyTabs = before
            prefs.sidebar = beforeSide
        }
        // The column's New tab row only counts with the tabs down a side.
        prefs.sidebar = true
        let both = SettingsIndex.drawnOnce(SettingsIndex.find("new tab"), prefs)
        XCTAssertTrue(both.contains { $0.id == "tabs.newPlace" })
        XCTAssertFalse(both.contains { $0.within == "tabs.newPlace" }, both.map(\.id).description)
        let closing = SettingsIndex.drawnOnce(SettingsIndex.find("⌘W"), Shared.prefs)
        XCTAssertTrue(closing.contains { $0.id == "tabs.closeShortcut" })
        XCTAssertFalse(closing.contains { $0.within == "tabs.closeShortcut" }, closing.map(\.id).description)
        let alone = SettingsIndex.drawnOnce(SettingsIndex.find("incognito"), Shared.prefs)
        XCTAssertTrue(alone.contains { $0.id == "tabs.privateWindow" })
        // A line its row leaves out, as things are set, is still found.
        prefs.roomyTabs = false
        let dimmed = SettingsIndex.drawnOnce(SettingsIndex.find("bigger pinned"), prefs)
        XCTAssertTrue(dimmed.contains { $0.id == "sidebar.roomy" })
        XCTAssertTrue(dimmed.contains { $0.id == "sidebar.roomy.squares" }, dimmed.map(\.id).description)
    }

    /// A line of a row that holds several: its row is real, drawn, wide, on
    /// the same page and as advanced; and the find field still finds the line.
    func testLinesSitInARealRow() {
        let lined = SettingsIndex.items.filter { $0.within != nil }
        XCTAssertFalse(lined.isEmpty)
        for line in lined {
            let row = SettingsIndex.item(line.within!)
            XCTAssertNotNil(row, line.id)
            // A row of lines alone is wide; one with a switch of its own
            // keeps it on the right, its lines under it (idea 1484).
            if row?.hasOwnControl == false { XCTAssertEqual(row?.kind, .wide, line.id) }
            XCTAssertEqual(row?.page, line.page, line.id)
            XCTAssertEqual(row?.advanced, line.advanced, line.id)
            XCTAssertNil(row?.within, line.id)
            XCTAssertFalse(line.findOnly, line.id)
            // By the words of its title (a key's symbol alone isn't a word).
            let words = line.title.split(separator: " ").filter { $0.allSatisfy { $0.isLetter || $0 == "'" } }.joined(separator: " ")
            XCTAssertTrue(SettingsIndex.find(words).contains { $0.id == line.id }, line.id)
        }
        // Every row of lines has some.
        for row in SettingsIndex.drawn where row.keys.isEmpty && row.kind == .wide && row.advanced {
            XCTAssertFalse(SettingsIndex.lines(of: row.id).isEmpty, row.id)
        }
    }

    /// A line that only counts with a switch on sits right under that
    /// switch, not in a row further down or under Advanced (#2938).
    func testLinesSitUnderTheSwitchTheyNeed() {
        for (line, row) in ["newtab.arc": "newtab.floating", "pins.slash": "pins.list", "pins.listedTiles": "pins.list",
                            "window.glass.style": "window.glass", "window.glass.clear": "window.glass",
                            "window.glass.grain": "window.glass"] {
            XCTAssertEqual(SettingsIndex.item(line)?.within, row, line)
            XCTAssertEqual(SettingsIndex.item(row)?.advanced, false, row)
        }
    }

    /// The switches taken out are gone from the pages but the find field
    /// still says they are always there, or finds them in their menu.
    func testRetiredSwitchesAreFoundAsAlwaysOn() {
        for id in ["sidebar.player", "tabs.undoReopens", "meet.pip", "video.keys", "pins.keep", "commandbar",
                   "updates.notice", "newtab.recent"] {
            let item = SettingsIndex.item(id)
            XCTAssertEqual(item?.kind, .note, id)
            XCTAssertEqual(item?.findOnly, true, id)
            XCTAssertTrue(SettingsIndex.find(item?.title ?? "").contains { $0.id == id }, id)
        }
        for id in ["tabs.reading", "tabs.give", "reader.twins", "field.hidesPage", "tabs.clickAddressOnly"] {
            XCTAssertNil(SettingsIndex.item(id), id)
        }
        XCTAssertTrue(SettingsIndex.find("export spaces").contains { $0.id == "general.exportSpaces" })
    }

    /// Home background: Off, Solid colour, Gradient and Image. A wall or the
    /// stickers left by an earlier build reads as Off, and its line stays.
    func testRetiredHomeThemesReadAsOff() {
        XCTAssertEqual(HomeTheme.Family.allCases.map(\.title), ["Off", "Solid colour", "Gradient", "Image"])
        for name in ["openRoad", "monsoonForest", "stickers"] {
            XCTAssertEqual(HomeTheme.stored(name), .off, name)
        }
        XCTAssertEqual(HomeTheme.stored("gradient"), .gradient)
        XCTAssertNil(HomeTheme.stored("not-a-theme"))
        let keys = ["home.theme", "home.shuffle", "home.tuning"]
        let saved = keys.map { ($0, Store.settings.object(forKey: $0)) }
        defer { for (key, value) in saved { Store.settings.set(value, forKey: key) } }
        Store.settings.set("stickers", forKey: "home.theme")
        Store.settings.set(true, forKey: "home.shuffle")
        Store.settings.set(#"{"pack":"ocean","intensity":0.5}"#, forKey: "home.tuning")
        let prefs = Preferences()
        XCTAssertEqual(prefs.homeTheme, .off)
        XCTAssertFalse(HomeBackground.behind(prefs))
        prefs.reread()
        XCTAssertEqual(prefs.homeTheme, .off)
        XCTAssertEqual(Store.settings.string(forKey: "home.theme"), "stickers", "the line is left as it was")
        XCTAssertEqual(Store.settings.object(forKey: "home.shuffle") as? Bool, true)
        XCTAssertEqual(prefs.homeTuning.pack, .ocean, "the pack is still read, so it is written back with the rest")
    }

    func testFindByWords() {
        XCTAssertTrue(SettingsIndex.find("vertical tabs").contains { $0.id == "tabs.layout" })
        XCTAssertTrue(SettingsIndex.find("pip").contains { $0.id == "float.own" })
        XCTAssertTrue(SettingsIndex.find("autoplay").contains { $0.id == "media.click" })
        XCTAssertTrue(SettingsIndex.find("spelling").contains { $0.id == "autocorrect" })
        XCTAssertTrue(SettingsIndex.find("split").contains { $0.id == "note.split" })
        XCTAssertTrue(SettingsIndex.find("shift enter").contains { $0.id == "search.shift" })
        // Under Advanced, or a line of a row of several, still found.
        XCTAssertTrue(SettingsIndex.find("middle button").contains { $0.id == "autoscroll" })
        XCTAssertTrue(SettingsIndex.find("liquid glass").contains { $0.id == "tabs.liquid" })
        XCTAssertTrue(SettingsIndex.find("glass on pinned").contains { $0.id == "tabs.liquid.pins" })
        XCTAssertTrue(SettingsIndex.lines(of: "tabs.liquid").contains { $0.id == "tabs.liquid.pins" })
        XCTAssertTrue(SettingsIndex.find("double click rename").contains { $0.id == "tabs.clickRenames" })
        XCTAssertTrue(SettingsIndex.find("backspace").contains { $0.id == "keys.backspaceBack" })
        XCTAssertTrue(SettingsIndex.find("bounce").contains { $0.id == "pages.bounce" && $0.advanced && $0.within == "mouse.habits" })
        XCTAssertTrue(SettingsIndex.find("elastic").contains { $0.id == "pages.bounce" })
        XCTAssertTrue(SettingsIndex.find("smooth scrolling").contains { $0.id == "wheel.smooth" && $0.advanced && $0.within == "mouse.habits" })
        XCTAssertTrue(SettingsIndex.find("site tiles").contains { $0.id == "home.tiles" })
        // The loading line: a visible switch on Appearance, found by its words.
        for word in ["loading", "progress", "line", "loading line"] {
            XCTAssertTrue(SettingsIndex.find(word).contains { $0.id == "fold.loadingLine" }, word)
        }
        let line = SettingsIndex.items.first { $0.id == "fold.loadingLine" }
        XCTAssertEqual(line?.page, .appearance)
        XCTAssertEqual(line?.advanced, false, "not buried in Advanced")
        XCTAssertTrue(SettingsIndex.find("advanced").isEmpty == false)
        XCTAssertTrue(SettingsIndex.find("").isEmpty)
        XCTAssertTrue(SettingsIndex.find("zzzz nothing").isEmpty)
    }

    func testFloatingColumnInEdgeToEdgeModeIsOffByDefaultFindableAndDrivesColumnFloats() {
        let keys = ["sidebar", "layout.cards", "sidebar.floating"]
        let saved = keys.map { ($0, Store.settings.object(forKey: $0)) }
        defer {
            for (key, value) in saved { Store.settings.set(value, forKey: key) }
        }
        keys.forEach(Store.settings.removeObject(forKey:))

        let prefs = Preferences()
        XCTAssertFalse(prefs.floatingColumn)
        XCTAssertNil(Store.settings.object(forKey: "sidebar.floating"))

        let row = SettingsIndex.item("sidebar.floating")
        XCTAssertEqual(row?.within, "window.column")
        XCTAssertEqual(row?.advanced, true)
        XCTAssertEqual(row?.page, .appearance)
        XCTAssertTrue(SettingsIndex.find("floating island").contains { $0.id == "sidebar.floating" })

        if let row {
            prefs.sidebar = true
            prefs.cards = true
            XCTAssertFalse(SettingsIndex.applies(row, prefs), "Only applies in Edge to edge mode")
            prefs.cards = false
            XCTAssertTrue(SettingsIndex.applies(row, prefs))
            prefs.sidebar = false
            XCTAssertFalse(SettingsIndex.applies(row, prefs))
            prefs.sidebar = true
        }

        let browser = Browser(record: WindowRecord())
        defer { browser.closeAll() }
        browser.prefs.sidebar = true
        browser.prefs.cards = false
        browser.folded = true
        XCTAssertFalse(browser.columnFloats, "Off by default in Edge to edge mode")

        XCTAssertTrue(SettingsIndex.apply("sidebar.floating", true, to: browser.prefs))
        XCTAssertTrue(browser.prefs.floatingColumn)
        XCTAssertTrue(Preferences().floatingColumn)
        XCTAssertTrue(browser.columnFloats, "Folded sidebar floats as a rounded card in Edge to edge mode when enabled")
    }

    func testRememberedDownloadFolderIsScopedAndTemporary() throws {
        let keys = ["downloads.ask", "downloads.rememberFolder"]
        let saved = keys.map { ($0, Store.settings.object(forKey: $0)) }
        defer { for (key, value) in saved { Store.settings.set(value, forKey: key) } }
        keys.forEach(Store.settings.removeObject(forKey:))
        let prefs = Preferences()
        let row = try XCTUnwrap(SettingsIndex.item("downloads.rememberFolder"))
        XCTAssertFalse(SettingsIndex.applies(row, prefs))
        prefs.asksWhereToSave = true
        XCTAssertTrue(SettingsIndex.applies(row, prefs))
        XCTAssertFalse(prefs.remembersDownloadFolder)
        XCTAssertTrue(SettingsIndex.apply(row.id, true, to: prefs))
        let base = FileManager.default.temporaryDirectory
        let folder = base.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("file.pdf")
        let scope = Preferences.DownloadScope(profile: UUID(), space: UUID())
        prefs.rememberDownload(file, for: scope, defaultFolder: base)
        XCTAssertEqual(prefs.downloadPanelFolder(for: scope, defaultFolder: base), folder)
        XCTAssertEqual(prefs.downloadPanelFolder(for: nil, defaultFolder: base), base)
        let other = Preferences.DownloadScope(profile: scope.profile, space: UUID())
        XCTAssertEqual(prefs.downloadPanelFolder(for: other, defaultFolder: base), base)
        XCTAssertEqual(Preferences().downloadPanelFolder(for: scope, defaultFolder: base), base)
        prefs.remembersDownloadFolder = false
        prefs.remembersDownloadFolder = true
        XCTAssertEqual(prefs.downloadPanelFolder(for: scope, defaultFolder: base), base)
        prefs.rememberDownload(file, for: scope, defaultFolder: base)
        try FileManager.default.removeItem(at: folder)
        XCTAssertEqual(prefs.downloadPanelFolder(for: scope, defaultFolder: base), base)
    }

    func testLiveReflowIsOffByDefaultFindableAndTurnsOn() {
        fresh {
            let key = "sidebar.liveReflow"
            let prefs = Preferences()
            XCTAssertFalse(prefs.liveReflow)
            XCTAssertNil(Store.settings.object(forKey: key), "nothing written for the default")
            let row = SettingsIndex.item(key)
            XCTAssertEqual(row?.within, "window.column")
            XCTAssertEqual(row?.advanced, true)
            XCTAssertTrue(SettingsIndex.find("reflow").contains { $0.id == key })
            prefs.sidebar = false
            if let row { XCTAssertFalse(SettingsIndex.applies(row, prefs)) }
            prefs.sidebar = true
            if let row { XCTAssertTrue(SettingsIndex.applies(row, prefs)) }
            XCTAssertTrue(SettingsIndex.apply(key, true, to: prefs))
            XCTAssertTrue(prefs.liveReflow)
            XCTAssertEqual(SettingsIndex.values(prefs)[key] as? Bool, true)
            XCTAssertTrue(Preferences().liveReflow, "kept across launches")
        }
    }

    func testDownloadSpeedIsOptInAndFindable() {
        let saved = Store.settings.object(forKey: "downloads.speed")
        defer { Store.settings.set(saved, forKey: "downloads.speed") }
        Store.settings.removeObject(forKey: "downloads.speed")
        let prefs = Preferences()
        XCTAssertFalse(prefs.showsDownloadSpeed)
        XCTAssertTrue(SettingsIndex.find("download speed").contains { $0.id == "downloads.speed" })
        XCTAssertTrue(SettingsIndex.apply("downloads.speed", true, to: prefs))
        XCTAssertTrue(prefs.showsDownloadSpeed)
        XCTAssertTrue(Preferences().showsDownloadSpeed)
    }

    func testDownloadIconsAreOffByDefaultAndFindable() {
        let saved = Store.settings.object(forKey: "downloads.icons")
        defer { Store.settings.set(saved, forKey: "downloads.icons") }
        Store.settings.removeObject(forKey: "downloads.icons")

        let prefs = Preferences()
        XCTAssertFalse(prefs.downloadIcons, "a download's buttons keep their words unless asked")
        XCTAssertNil(Store.settings.object(forKey: "downloads.icons"))

        let row = SettingsIndex.item("downloads.icons")
        XCTAssertEqual(row?.page, .general)
        XCTAssertEqual(row?.advanced, true)
        XCTAssertTrue(SettingsIndex.find("show in finder icon").contains { $0.id == "downloads.icons" })
        XCTAssertTrue(SettingsIndex.find("remove x").contains { $0.id == "downloads.icons" })
        XCTAssertTrue(SettingsIndex.find("resume icon").contains { $0.id == "downloads.icons" })

        XCTAssertTrue(SettingsIndex.apply("downloads.icons", true, to: prefs))
        XCTAssertTrue(prefs.downloadIcons)
        XCTAssertTrue(Preferences().downloadIcons, "kept across launches")
    }
    /// Idea 1772: the trackpad's taps on back and forward swipes are on for
    /// everyone and can be turned off from Mouse and key habits.
    func testSwipeTapsAreOnByDefaultFindableAndTurnOff() {
        let saved = Store.settings.object(forKey: "swipe.taps")
        defer {
            Store.settings.set(saved, forKey: "swipe.taps")
            PageView.swipeTaps = Store.settings.object(forKey: "swipe.taps") as? Bool ?? true
        }
        Store.settings.removeObject(forKey: "swipe.taps")

        let prefs = Preferences()
        XCTAssertTrue(prefs.swipeTaps, "the taps stay as they were for everyone who never touched it")
        XCTAssertTrue(PageView.swipeTaps)
        XCTAssertNil(Store.settings.object(forKey: "swipe.taps"))

        let row = SettingsIndex.item("swipe.taps")
        XCTAssertEqual(row?.within, "mouse.habits")
        XCTAssertEqual(row?.advanced, true)
        for words in ["haptic", "trackpad tap", "swipe feedback", "force touch"] {
            XCTAssertTrue(SettingsIndex.find(words).contains { $0.id == "swipe.taps" }, words)
        }

        XCTAssertTrue(SettingsIndex.apply("swipe.taps", false, to: prefs))
        XCTAssertFalse(prefs.swipeTaps)
        XCTAssertFalse(PageView.swipeTaps, "the swipe reads it at once")
        XCTAssertEqual(SettingsIndex.values(prefs)["swipe.taps"] as? Bool, false)
        XCTAssertFalse(Preferences().swipeTaps, "kept across launches")
    }

    /// The order of spaces is changed from the Spaces row's list: the row
    /// is found by reorder or arrange, and the list is under it.
    func testSpacesAreFoundByReorderOrArrange() {
        for words in ["reorder", "order", "arrange"] {
            XCTAssertTrue(SettingsIndex.find(words).contains { $0.id == "spaces" }, words)
        }
    }

    func testProfilesAreFoundByDeleteRenameOrManage() {
        for words in ["delete profile", "remove profile", "rename profile", "manage profiles"] {
            XCTAssertTrue(SettingsIndex.find(words).contains { $0.id == "profiles" }, words)
        }
    }
}
