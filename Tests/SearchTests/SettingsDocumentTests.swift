import AppKit
import CryptoKit
import XCTest
@testable import Search

extension XCTestCase {
    @MainActor
    func makeTransferFilters() throws -> CustomFilters {
        let suite = "test.transfer.\(UUID())"
        let settings = try XCTUnwrap(UserDefaults(suiteName: suite))
        let cache = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        addTeardownBlock {
            UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: cache)
        }
        return CustomFilters(settings: settings, cache: cache, store: nil,
                             shield: Shield(store: nil, settings: settings), fetch: { _ in
            XCTFail("A review must never download filters")
            throw URLError(.cancelled)
        })
    }
}

@MainActor
final class SettingsDocumentTests: XCTestCase {
    typealias Entry = SettingsDocument.Entry

    func testInventory() throws {
        TestWorld.enter()
        let indexed = Set(SettingsIndex.items.flatMap(\.keys))
        let ids = SettingsCatalog.fields.map(\.id) + ["shield.custom", "shield.myFilters", "shield.lists"]
        XCTAssertEqual(Set(ids).count, ids.count)
        XCTAssertTrue(SettingsPlan.commands.isSubset(of: Set(Command.all.map(\.id))))
        // Ordinary new switches arrive through the shared UI binding.
        // New compound settings still need an explicit validation policy.
        // A local key that accidentally becomes portable fails here too.
        let local = Set("""
        agents autocorrect bench bookmarks.fromMenu bookmarks.side cards.fill column.newTab.hidden
        commandbar contacts.fill developer.local developer.reach developer.sites devtools.primary
        devtools.webInspector downloads downloads.ask downloads.button downloads.icons downloads.open
        downloads.rememberFolder downloads.screenshots downloads.speed downloads.twice extensions.safariApps
        extensions.sites field.top float.away float.flicks float.leave float.minimize float.style
        float.youtubeSkipAd foot.bookmarks.hidden foot.extensions.hidden foot.profile.hidden
        fullscreen.inWindow glyph handoff helm.back.hidden helm.forward.hidden helm.reload.hidden home.grid
        home.theme home.theme.image home.tuning icloud.sync inlinePredictions keys.backspaceBack
        keys.singleNavigation launcher.inSearch launcher.key launcher.little launcher.on links.ask
        links.ask.last links.little links.little.tabs links.peek links.peekClick links.show mail.webmail
        markdown.local media.click media.sound meet.pip menu.goToSelection menu.otherBrowsers
        motion.downloads motion.light network.captivePortal newtab.recent notifications.ask optin.iphoneBeta
        optin.joined pageZoom pages.120 pages.capture pages.capture.copyOnly panel.sites passkeys
        passwords.apple passwords.apple.keep passwords.apple.save passwords.fill passwords.fill.prove
        passwords.generate passwords.messages passwords.save pins.crossDeletes pins.folders pins.home
        pins.numberBack pins.peek pins.preview pins.sameTab pins.shared privacy.httpsFirst
        profiles.extensions profiles.oneWindow quit.confirm reader.follows search.custom
        search.customSuggest search.engine search.keywords search.shift search.shiftCustom search.sites
        search.suggest sidebar.player sidebar.spotify sidebar.spotify.style sites.keep sites.midi
        sites.scripts sites.styles spaces spaces.gradient spaces.links spaces.links.other spaces.links.rules
        splitView start.fresh swipe.history switcher.keys sync.folder tabs.clearKeepsFront tabs.close.after
        tabs.closeGroupedTabs tabs.closeUnderField tabs.closeWindowWithPage tabs.copySelectedAddresses
        tabs.frontBeside tabs.groups tabs.keepAwake tabs.keysLeaveOutPins tabs.livePages tabs.mirror
        tabs.newAfterLast tabs.newPrivate tabs.pinCounts tabs.popupWindows tabs.privateWindow tabs.reading
        tabs.sleep.selfSaving tabs.swipeBackCloses tabs.tidy tabs.undoReopens translate.pages
        translate.target update.install update.notice video.keys whatsnew.note
        """.split(whereSeparator: \.isWhitespace).map(String.init))
        XCTAssertTrue(local.isDisjoint(with: ids))
        XCTAssertEqual(indexed.subtracting(ids).subtracting(local), [])
    }
}

extension SettingsDocumentTests {
    private func preserving(_ keys: [String], _ body: () throws -> Void) rethrows {
        TestWorld.enter()
        let saved = keys.map { ($0, Store.settings.object(forKey: $0)) }
        defer { for (key, value) in saved { Store.settings.set(value, forKey: key) } }
        try body()
    }

    func testLocalAndOtherKeysAndSignedBytes() throws {
        TestWorld.enter()
        let key = try SettingsSigner.signingKey()
        let entries = [Entry("sidebar", .toggle(false)), Entry("window.glass.clear", .number(0.75)),
                       Entry("shortcut.edit.find", .shortcut(nil)), Entry("look", .option("dark"))]
        let data = try SettingsDocument.encode(entries, using: key)
        let document = try SettingsDocument.decode(data)
        XCTAssertEqual(document.entries, entries)
        XCTAssertEqual(document.fingerprint?.count, 64)
        XCTAssertTrue(SettingsSigner.isLocal(try XCTUnwrap(document.signer)))
        let other = try SettingsDocument.decode(SettingsDocument.encode(entries, using: .init()))
        XCTAssertFalse(SettingsSigner.isLocal(try XCTUnwrap(other.signer)))
        XCTAssertNotEqual(document.fingerprint, other.fingerprint)
        for offset in [0, 16, 32, data.count / 2, data.count - 1] {
            var changed = data
            changed[offset] ^= 1
            XCTAssertThrowsError(try SettingsDocument.decode(changed))
        }
        XCTAssertThrowsError(try SettingsDocument.decode(data.dropLast()))
        XCTAssertThrowsError(try SettingsDocument.decode(data + Data([0])))
        XCTAssertThrowsError(try SettingsDocument.encode(entries + entries, using: key))
        XCTAssertThrowsError(try SettingsDocument.encode([], using: key))
        let tooLong = String(repeating: "a", count: SettingsTransfer.byteLimit)
        XCTAssertThrowsError(try SettingsDocument.encode([Entry("shield.myFilters", .rules(tooLong))], using: key))
    }

    func testKeyPersistenceAndFailure() throws {
        let vault = MemoryVault()
        let first = try SettingsSigner.loadOrCreate(in: vault)
        let second = try SettingsSigner.loadOrCreate(in: vault)
        XCTAssertEqual(first.publicKey.x963Representation, second.publicKey.x963Representation)
        vault.data = Data([1])
        XCTAssertThrowsError(try SettingsSigner.loadOrCreate(in: vault))
        XCTAssertEqual(vault.data, Data([1]))
        vault.data = nil
        vault.refuses = true
        XCTAssertThrowsError(try SettingsSigner.loadOrCreate(in: vault))
        vault.usable = false
        XCTAssertThrowsError(try SettingsSigner.loadOrCreate(in: vault))
    }

    func testFileRoutingAndLegacyRead() throws {
        TestWorld.enter()
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("Search Settings.searchconfig")
        let link = directory.appendingPathComponent("link.SEARCHCONFIG")
        let json = directory.appendingPathComponent("Old.json")
        let entries = [Entry("sidebar", .toggle(true))]
        try SettingsDocument.encode(entries, using: .init()).write(to: file)
        XCTAssertEqual(try SettingsDocument.read(file)?.entries, entries)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: file)
        XCTAssertThrowsError(try SettingsDocument.read(link))
        XCTAssertFalse(SettingsDocument.recognizes(URL(string: "https://example.org/sample.searchconfig")!))
        let old = try JSONEncoder().encode(SettingsTransfer(sidebar: true, blocksAdsAndTrackers: false))
        try old.write(to: json)
        let legacy = try XCTUnwrap(SettingsDocument.read(json))
        XCTAssertNil(legacy.signer)
        XCTAssertEqual(legacy.entries, entries + [Entry("shield", .toggle(false))])
        try old.write(to: file)
        XCTAssertThrowsError(try SettingsDocument.read(file))
        try Data(repeating: 0, count: SettingsTransfer.byteLimit + 1).write(to: file)
        XCTAssertThrowsError(try SettingsDocument.read(file))
    }

    func testSelfSignedFileCannotGrantAccessOrSilentlyWeakenProtection() throws {
        try preserving(["shield", "window.glass", "bench", "downloads.ask", "search.custom"]) {
            let prefs = Preferences()
            prefs.shielded = true
            let before = prefs.glass
            let blocked = ["bench", "downloads.ask", "search.custom", "update.install", "passwords.save",
                           "agents", "sites.scripts", "icloud.sync", "sync.folder", "tabs.reading",
                           "pins.preview", "tabs.pinCounts", "shortcut.ext:example"]
            let entries = blocked.map { Entry($0, .toggle(true)) } + [
                Entry("window.glass", .toggle(!before)), Entry("shield", .toggle(false)),
                Entry("sidebar.width", .number(-1)), Entry("look", .option("bogus")),
                Entry("window.glass.clear", .number(.infinity)), Entry("sidebar", .option("true"))
            ]
            let filters = try makeTransferFilters()
            for key in [P256.Signing.PrivateKey(), try SettingsSigner.signingKey()] {
                let doc = try SettingsDocument.decode(SettingsDocument.encode(entries, using: key))
                let plan = try SettingsPlan(doc.entries, prefs: prefs, filters: filters, shortcuts: ShortcutStore())
                XCTAssertEqual(plan.skipped, blocked.count + 4)
                XCTAssertEqual(plan.defaults, ["window.glass"])
                XCTAssertEqual(plan.rows.count, 2)
                XCTAssertEqual(prefs.glass, before)
                try plan.apply(plan.defaults.union(blocked))
                XCTAssertTrue(prefs.shielded)
                XCTAssertEqual(prefs.glass, !before)
                prefs.glass = before
            }
        }
    }

    func testCaptureReopenAndApplyOnlySelectedValues() throws {
        try preserving(["sidebar.foldIcons", "sidebar.icons", "sidebar.foldTurned", "sidebar.width",
                        "window.glass", "window.glass.clear", "shortcuts"]) {
            let prefs = Preferences(), keys = ShortcutStore(), filters = try makeTransferFilters()
            prefs.foldsToIcons = true
            prefs.iconsTurnedByFold = false
            prefs.sideIcons = false
            prefs.turnIconsByFold()
            prefs.sideWidth = 258
            prefs.glass = true
            prefs.glassClear = 0.62
            let entries = SettingsPlan.capture(prefs, filters: filters, shortcuts: keys)
            let outgoing = try SettingsPlan(entries, prefs: prefs, filters: filters, shortcuts: keys, exporting: true)
            XCTAssertEqual(outgoing.skipped, 0)
            XCTAssertEqual(outgoing.rows.count, entries.count)
            XCTAssertEqual(outgoing.selected(["sidebar.icons"]), [Entry("sidebar.icons", .toggle(false))])
            let doc = try SettingsDocument.decode(SettingsDocument.encode(outgoing.selected(outgoing.defaults), using: .init()))
            prefs.turnIconsByFold()
            prefs.sideIcons = true
            prefs.sideWidth = 222
            prefs.glass = false
            prefs.glassClear = 0.1
            let review = try SettingsPlan(doc.entries, prefs: prefs, filters: filters, shortcuts: keys)
            try review.apply(["sidebar.icons", "window.glass", "sidebar.width"])
            let reopened = Preferences()
            XCTAssertFalse(reopened.sideIcons)
            XCTAssertEqual(reopened.sideWidth, 258)
            XCTAssertTrue(reopened.glass)
            XCTAssertEqual(reopened.glassClear, 0.1)
        }
    }
}

extension SettingsDocumentTests {
    func testRulesAndSubscriptionsRequireConsentAndMerge() throws {
        TestWorld.enter()
        let prefs = Preferences(), filters = try makeTransferFilters(), keys = ShortcutStore()
        filters.save("keep.example")
        filters.add(URL(string: "https://lists.example/one")!)
        let proposed = [
            Entry("shield.myFilters", .rules("new.example")),
            Entry("shield.lists", .subscriptions(["http://lists.example/one", "https://lists.example/one",
                                                 "https://user:pass@lists.example/two", "https://lists.example/two"]))
        ]
        let outgoing = try SettingsPlan(SettingsPlan.capture(prefs, filters: filters, shortcuts: keys),
                                        prefs: prefs, filters: filters, shortcuts: keys, exporting: true)
        XCTAssertFalse(outgoing.defaults.contains(where: { $0.hasPrefix("shield.") }))
        let plan = try SettingsPlan(proposed, prefs: prefs, filters: filters, shortcuts: keys)
        XCTAssertEqual(plan.skipped, 2)
        XCTAssertTrue(plan.defaults.isEmpty)
        try plan.apply(plan.defaults)
        XCTAssertEqual(filters.lists, ["https://lists.example/one"])
        try plan.apply(["shield.lists"])
        XCTAssertEqual(filters.lists, ["https://lists.example/one", "https://lists.example/two"])
        XCTAssertEqual(filters.myFilters, "keep.example")
        XCTAssertThrowsError(try plan.apply(["shield.myFilters"]))
        let fresh = try SettingsPlan(proposed, prefs: prefs, filters: filters, shortcuts: keys)
        filters.save("changed.example")
        XCTAssertThrowsError(try fresh.apply(["shield.myFilters"]))
        XCTAssertEqual(filters.myFilters, "changed.example")
    }

    func testShortcutConflictsAndStaleReviews() throws {
        try preserving(["shortcuts", "window.glass"]) {
            Store.settings.removeObject(forKey: "shortcuts")
            let keys = ShortcutStore(), filters = try makeTransferFilters(), prefs = Preferences()
            let before = prefs.glass
            let entries = [Entry("shortcut.file.newTab", .shortcut(KeyCombo("f"))),
                           Entry("shortcut.edit.findNext", .shortcut(KeyCombo("q"))),
                           Entry("shortcut.edit.findPrevious", .shortcut(KeyCombo("w"))),
                           Entry("window.glass", .toggle(!before))]
            let plan = try SettingsPlan(entries, prefs: prefs, filters: filters, shortcuts: keys)
            XCTAssertEqual(plan.skipped, 2)
            XCTAssertEqual(plan.defaults, ["window.glass"])
            XCTAssertTrue(plan.rows.contains { $0.warning?.contains("Find on Page") == true })
            keys.clear("edit.find")
            XCTAssertThrowsError(try plan.apply(Set(plan.rows.map(\.id))))
            XCTAssertEqual(prefs.glass, before)
            let fresh = try SettingsPlan(entries, prefs: prefs, filters: filters, shortcuts: keys)
            try fresh.apply(["shortcut.file.newTab"])
            XCTAssertEqual(ShortcutStore().key(for: "file.newTab"), KeyCombo("f"))
            XCTAssertEqual(prefs.glass, before)
        }
    }

    func testActiveSyncRequiresExplicitConsent() throws {
        try preserving([Sync.folderKey, ICloudSync.onKey]) {
            let prefs = Preferences(), filters = try makeTransferFilters(), keys = ShortcutStore()
            let look = prefs.look.rawValue == "dark" ? "light" : "dark"
            let entries = [Entry("bookmarks.bar", .toggle(!prefs.bookmarksBar)), Entry("look", .option(look))]
            Store.settings.set(true, forKey: ICloudSync.onKey)
            Store.settings.removeObject(forKey: Sync.folderKey)
            let plan = try SettingsPlan(entries, prefs: prefs, filters: filters, shortcuts: keys)
            XCTAssertEqual(plan.rows.count, 2)
            XCTAssertEqual(plan.defaults, ["bookmarks.bar"])
            Store.settings.set("/example", forKey: Sync.folderKey)
            XCTAssertThrowsError(try plan.apply(plan.defaults))
            XCTAssertTrue(try SettingsPlan(entries, prefs: prefs, filters: filters, shortcuts: keys).defaults.isEmpty)
        }
    }
}

extension SettingsDocumentTests {
    func testBrowserAsksBeforeImportAndAppliesOnlyReviewedDefaults() throws {
        try preserving(["window.glass", "shield"]) {
            _ = NSApplication.shared
            let browser = Browser(record: nil)
            let prefs = browser.prefs
            let original = (prefs.glass, prefs.shielded)
            defer { prefs.glass = original.0; prefs.shielded = original.1 }
            prefs.shielded = true
            let file = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString).appendingPathExtension(SettingsDocument.suffix)
            defer { try? FileManager.default.removeItem(at: file) }
            let data = try SettingsDocument.encode([Entry("window.glass", .toggle(!original.0)),
                                                    Entry("shield", .toggle(false))], using: .init())
            try data.write(to: file)
            for answer in ["Cancel", "Import"] {
                let timer = Timer(timeInterval: 0.1, repeats: false) { _ in
                    MainActor.assumeIsolated {
                        func buttons(_ view: NSView) -> [NSButton] {
                            if let button = view as? NSButton { return [button] }
                            return view.subviews.flatMap(buttons)
                        }
                        guard let window = NSApp.modalWindow, let view = window.contentView,
                              let button = buttons(view).first(where: { $0.title == answer && $0.isEnabled }) else {
                            XCTFail("Missing review action")
                            NSApp.stopModal(withCode: .abort)
                            return
                        }
                        XCTAssertNotEqual(window.defaultButtonCell?.title, "Import")
                        XCTAssertEqual(prefs.glass, original.0)
                        button.performClick(nil)
                    }
                }
                RunLoop.main.add(timer, forMode: .modalPanel)
                XCTAssertTrue(browser.takeSettingsFile(file))
                XCTAssertFalse(timer.isValid)
                timer.invalidate()
                XCTAssertEqual(prefs.glass, answer == "Import" ? !original.0 : original.0)
                XCTAssertTrue(prefs.shielded)
            }
        }
    }
}

extension SettingsDocumentTests {
    func testNewSwitchUsesItsSettingsBindingWithoutACatalogueEntry() throws {
        TestWorld.enter()
        func row(_ key: String, group: String = "tablook") -> SettingsItem {
            SettingsItem(id: key, group: group, icon: "star", title: "Example", detail: "",
                         keys: [key], toggle: { \.tabClickRenames })
        }
        let field = try XCTUnwrap(SettingsCatalog.automatic(row("tabs.futureDisplayOption")))
        let prefs = Preferences()
        XCTAssertEqual(field.id, "tabs.futureDisplayOption")
        XCTAssertEqual(field.read(prefs), .toggle(prefs.tabClickRenames))
        XCTAssertFalse(field.accepts(.option("true")))
        for group in ["passwords", "downloads", "developer", "permissions", "updates", "devices", "anywhere"] {
            XCTAssertNil(SettingsCatalog.automatic(row("example.future", group: group)), group)
        }
        for key in ["search.custom", "agents", "bench", "passwords.future", "tabs.sleep.selfSaving",
                    "sites.future", "tabs.reading", "sync.folder", "pins.crossDeletes", "downloads.future"] {
            XCTAssertNil(SettingsCatalog.automatic(row(key)), key)
        }
        var composite = row("tabs.futureDisplayOption")
        composite.keys.append("another.setting")
        XCTAssertNil(SettingsCatalog.automatic(composite))
        // A key in a file has no authority to create that future UI control.
        let plan = try SettingsPlan([Entry(field.id, .toggle(true))], prefs: prefs,
                                    filters: makeTransferFilters(), shortcuts: ShortcutStore())
        XCTAssertTrue(plan.rows.isEmpty)
        XCTAssertEqual(plan.skipped, 1)
    }

    func testSharedSwitchesSurviveARealDocumentAndReopen() throws {
        let ids: Set<String> = ["bookmarks.iconsOnly", "tabs.clickRenames", "wheel.zoom"]
        try preserving(Array(ids)) {
            let prefs = Preferences(), keys = ShortcutStore(), filters = try makeTransferFilters()
            prefs.bookmarksIconsOnly = true
            prefs.tabClickRenames = true
            prefs.wheelZoom = false
            let outgoing = try SettingsPlan(SettingsPlan.capture(prefs, filters: filters, shortcuts: keys),
                                            prefs: prefs, filters: filters, shortcuts: keys, exporting: true)
            XCTAssertTrue(ids.isSubset(of: outgoing.defaults))
            let file = try SettingsDocument.encode(outgoing.selected(ids), using: .init())
            prefs.bookmarksIconsOnly = false
            prefs.tabClickRenames = false
            prefs.wheelZoom = true
            let incoming = try SettingsPlan(SettingsDocument.decode(file).entries, prefs: prefs,
                                            filters: filters, shortcuts: keys)
            XCTAssertEqual(incoming.defaults, ids)
            try incoming.apply(incoming.defaults)
            let reopened = Preferences()
            XCTAssertTrue(reopened.bookmarksIconsOnly)
            XCTAssertTrue(reopened.tabClickRenames)
            XCTAssertFalse(reopened.wheelZoom)
        }
    }
}
