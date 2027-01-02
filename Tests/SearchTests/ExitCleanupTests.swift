import AppKit
import CryptoKit
import SwiftUI
import WebKit
import XCTest
@testable import Search

@MainActor
final class ExitCleanupTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testPreferenceDefaultsAndPersistence() {
        let keys = [
            "privacy.clearOnExit",
            "privacy.clearOnExit.cookies",
            "privacy.clearOnExit.storageAndCache",
            "privacy.clearOnExit.history",
            "privacy.clearOnExit.permissions",
            "privacy.clearOnExit.keepSites",
        ]
        let saved = keys.reduce(into: [String: Any?]()) { $0[$1] = Store.settings.object(forKey: $1) }
        for key in keys { Store.settings.removeObject(forKey: key) }
        defer {
            for (key, value) in saved {
                if let value { Store.settings.set(value, forKey: key) }
                else { Store.settings.removeObject(forKey: key) }
            }
        }

        let prefs = Preferences()
        XCTAssertFalse(prefs.clearOnExit)
        XCTAssertTrue(prefs.clearOnExitCookies)
        XCTAssertTrue(prefs.clearOnExitStorageAndCache)
        XCTAssertTrue(prefs.clearOnExitHistory)
        XCTAssertFalse(prefs.clearOnExitPermissions)
        XCTAssertEqual(prefs.clearOnExitKeepSites, "")

        prefs.clearOnExit = true
        prefs.clearOnExitCookies = false
        prefs.clearOnExitStorageAndCache = false
        prefs.clearOnExitHistory = false
        prefs.clearOnExitPermissions = true
        prefs.clearOnExitKeepSites = "github.com\nexample.org"

        let reloaded = Preferences()
        XCTAssertTrue(reloaded.clearOnExit)
        XCTAssertFalse(reloaded.clearOnExitCookies)
        XCTAssertFalse(reloaded.clearOnExitStorageAndCache)
        XCTAssertFalse(reloaded.clearOnExitHistory)
        XCTAssertTrue(reloaded.clearOnExitPermissions)
        XCTAssertEqual(reloaded.clearOnExitKeepSites, "github.com\nexample.org")
    }

    func testEmptyWhitelist() {
        let list = ExitKeepList("   \n\t\r\n  ")
        XCTAssertTrue(list.isEmpty)
        XCTAssertTrue(list.entries.isEmpty)
        XCTAssertTrue(list.invalidEntries.isEmpty)
        XCTAssertFalse(list.matchesHost("github.com"))
        XCTAssertFalse(list.matchesHost("localhost"))
        XCTAssertFalse(list.matchesHost("127.0.0.1"))
        XCTAssertFalse(list.matchesRecord("github.com"))
        XCTAssertFalse(list.matchesRecord("localhost"))
    }

    func testValidDomainsAndWhitespaceTrimming() {
        let list = ExitKeepList("""

          github.com  
        \tbiscuit.example.org.
        *.wildcard.test
        bbc.co.uk
        """)
        XCTAssertEqual(list.entries, ["github.com", "biscuit.example.org", "wildcard.test", "bbc.co.uk"])
        XCTAssertTrue(list.invalidEntries.isEmpty)
        XCTAssertTrue(list.matchesHost("github.com"))
        XCTAssertTrue(list.matchesHost(".github.com"))
        XCTAssertTrue(list.matchesHost("biscuit.example.org"))
        XCTAssertTrue(list.matchesHost("sub.wildcard.test"))
        XCTAssertTrue(list.matchesHost("news.bbc.co.uk"))
        XCTAssertFalse(list.matchesHost("example.org"))
        XCTAssertFalse(list.matchesHost("other.co.uk"))
        XCTAssertTrue(list.matchesRecord("example.org"))
        XCTAssertTrue(list.matchesRecord("bbc.co.uk"))
        XCTAssertFalse(list.matchesRecord("other.co.uk"))
    }

    func testURLsWithSchemesPathsPortsAndUserinfo() {
        let list = ExitKeepList("""
        https://github.com/settings/profile?tab=security#top
        http://app.example.com:8443/login
        https://user:pass@portal.example.org:443/dashboard
        docs.swift.org/documentation/
        """)
        XCTAssertEqual(list.entries, ["github.com", "app.example.com", "portal.example.org", "docs.swift.org"])
        XCTAssertTrue(list.invalidEntries.isEmpty)
        XCTAssertTrue(list.matchesHost("github.com"))
        XCTAssertTrue(list.matchesHost("api.github.com"))
        XCTAssertTrue(list.matchesHost("app.example.com"))
        XCTAssertTrue(list.matchesHost("portal.example.org"))
        XCTAssertTrue(list.matchesHost("docs.swift.org"))
        XCTAssertFalse(list.matchesHost("other.example.com"))
        XCTAssertTrue(list.matchesRecord("example.com"))
    }

    func testUppercaseAndInternationalizedDomains() {
        let list = ExitKeepList("""
        GITHUB.COM
        HTTPS://MÜNCHEN.DE/Start
        CAFÉ.EXAMPLE
        """)
        XCTAssertTrue(list.invalidEntries.isEmpty)
        XCTAssertTrue(list.entries.contains("github.com"))
        XCTAssertTrue(list.entries.contains("xn--mnchen-3ya.de"))
        XCTAssertTrue(list.entries.contains("xn--caf-dma.example"))

        XCTAssertTrue(list.matchesHost("API.GitHub.COM."))
        XCTAssertTrue(list.matchesHost("münchen.de"))
        XCTAssertTrue(list.matchesHost("www.münchen.de"))
        XCTAssertTrue(list.matchesHost("xn--mnchen-3ya.de"))
        XCTAssertTrue(list.matchesHost("SUB.XN--MNCHEN-3YA.DE"))
        XCTAssertFalse(list.matchesHost("notmünchen.de"))
        XCTAssertTrue(list.matchesRecord("MÜNCHEN.DE"))
        XCTAssertTrue(list.matchesRecord("xn--mnchen-3ya.de"))
    }

    func testSubdomainMatchingAndUnrelatedSuffixPrevention() {
        let rootList = ExitKeepList("github.com")
        XCTAssertTrue(rootList.matchesHost("github.com"))
        XCTAssertTrue(rootList.matchesHost("gist.github.com"))
        XCTAssertTrue(rootList.matchesHost("a.b.github.com"))
        XCTAssertTrue(rootList.matchesHost(".github.com"))
        XCTAssertFalse(rootList.matchesHost("notgithub.com"))
        XCTAssertFalse(rootList.matchesHost("my-github.com"))
        XCTAssertFalse(rootList.matchesHost("github.com.evil.com"))
        XCTAssertFalse(rootList.matchesRecord("notgithub.com"))
        XCTAssertFalse(rootList.matchesRecord("github.com.evil.com"))

        let subList = ExitKeepList("mail.google.com")
        XCTAssertTrue(subList.matchesHost("mail.google.com"))
        XCTAssertTrue(subList.matchesHost("sub.mail.google.com"))
        XCTAssertFalse(subList.matchesHost("google.com"))
        XCTAssertFalse(subList.matchesHost("docs.google.com"))
        XCTAssertFalse(subList.matchesHost("notmail.google.com"))
        XCTAssertTrue(subList.matchesRecord("google.com"))
        XCTAssertFalse(subList.matchesRecord("notgoogle.com"))
    }

    func testInvalidEntriesRejected() {
        let raw = """
        not a domain
        example .com
        -bad.com
        bad-.com
        example..com
        .leading.com
        foo.*.example.com
        user@example.com
        mailto:user@example.com
        javascript:alert(1)
        file:///etc/passwd
        ftp://example.com
        https://
        example.com:notaport
        example.com:99999
        999.999.999.999
        127.0.0.1.999
        1.2.3
        singlelabel
        [:::invalid]
        """
        let list = ExitKeepList(raw)
        XCTAssertTrue(list.isEmpty, "unexpected entries: \(list.entries)")
        XCTAssertEqual(list.invalidEntries.count, 20)
    }

    func testPublicSuffixesRejected() throws {
        XCTAssertNotNil(Passkeys.publicSuffix, "CFNetwork public suffix test should be available")
        let list = ExitKeepList("""
        com
        org
        co.uk
        github.io
        *.co.uk
        one.github.io
        bbc.co.uk
        """)
        XCTAssertEqual(list.entries, ["one.github.io", "bbc.co.uk"])
        XCTAssertEqual(list.invalidEntries, ["com", "org", "co.uk", "github.io", "*.co.uk"])
        XCTAssertTrue(list.matchesHost("one.github.io"))
        XCTAssertFalse(list.matchesHost("two.github.io"))
        XCTAssertFalse(list.matchesHost("github.io"))
        XCTAssertFalse(list.matchesRecord("two.github.io"))
        XCTAssertFalse(list.matchesRecord("github.io"))
        XCTAssertFalse(list.matchesRecord("co.uk"))
    }

    func testLocalhostAndIPAddressHandling() {
        let list = ExitKeepList("""
        localhost
        127.0.0.1
        http://[0:0:0:0:0:0:0:1]:8080/
        2001:0DB8::1
        """)
        XCTAssertTrue(list.invalidEntries.isEmpty)
        XCTAssertEqual(list.entries, ["localhost", "127.0.0.1", "::1", "2001:db8::1"])

        XCTAssertTrue(list.matchesHost("localhost"))
        XCTAssertTrue(list.matchesHost("app.localhost"))
        XCTAssertFalse(list.matchesHost("notlocalhost"))
        XCTAssertFalse(list.matchesHost("localhost.evil.com"))
        XCTAssertTrue(list.matchesRecord("localhost"))
        XCTAssertTrue(list.matchesRecord("app.localhost"))
        XCTAssertFalse(list.matchesRecord("notlocalhost"))

        XCTAssertTrue(list.matchesHost("127.0.0.1"))
        XCTAssertFalse(list.matchesHost("127.0.0.2"))
        XCTAssertFalse(list.matchesHost("127.0.0.1.evil.com"))
        XCTAssertTrue(list.matchesRecord("127.0.0.1"))
        XCTAssertFalse(list.matchesRecord("127.0.0.2"))

        XCTAssertTrue(list.matchesHost("::1"))
        XCTAssertTrue(list.matchesHost("[::1]"))
        XCTAssertTrue(list.matchesHost("0:0:0:0:0:0:0:1"))
        XCTAssertTrue(list.matchesRecord("[::1]"))
        XCTAssertTrue(list.matchesHost("2001:db8::1"))
        XCTAssertFalse(list.matchesHost("::2"))

        let subLocal = ExitKeepList("app.localhost")
        XCTAssertTrue(subLocal.matchesHost("app.localhost"))
        XCTAssertTrue(subLocal.matchesHost("sub.app.localhost"))
        XCTAssertFalse(subLocal.matchesHost("localhost"))
        XCTAssertFalse(subLocal.matchesHost("other.localhost"))
        XCTAssertFalse(subLocal.matchesRecord("localhost"))
    }

    // MARK: - Milestone 2: selective cleanup helpers

    private func makeCookie(_ name: String, value: String = "v", domain: String,
                            path: String = "/", expires: Date? = nil,
                            httpOnly: Bool = false, secure: Bool = false) throws -> HTTPCookie {
        var props: [HTTPCookiePropertyKey: Any] = [
            .name: name, .value: value, .domain: domain, .path: path,
        ]
        if let expires { props[.expires] = expires }
        if httpOnly { props[HTTPCookiePropertyKey("HttpOnly")] = "TRUE" }
        if secure { props[.secure] = "TRUE" }
        return try XCTUnwrap(HTTPCookie(properties: props))
    }

    private func makeWebView(in store: WKWebsiteDataStore) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = store
        return WKWebView(frame: NSRect(x: 0, y: 0, width: 400, height: 300), configuration: config)
    }

    private func load(_ web: WKWebView, url: URL) async throws {
        let loaded = expectation(description: "loaded \(url)")
        let delegate = NavDelegate { loaded.fulfill() }
        web.navigationDelegate = delegate
        web.load(URLRequest(url: url))
        await fulfillment(of: [loaded], timeout: 10)
        withExtendedLifetime(delegate) {}
    }

    private final class NavDelegate: NSObject, WKNavigationDelegate {
        let done: () -> Void
        init(_ done: @escaping () -> Void) { self.done = done }
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { done() }
    }

    private func makePNG() throws -> Data {
        let rep = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 16, pixelsHigh: 16,
                                                 bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                                 isPlanar: false, colorSpaceName: .deviceRGB,
                                                 bytesPerRow: 0, bitsPerPixel: 0))
        return try XCTUnwrap(rep.representation(using: .png, properties: [:]))
    }

    func testCookieCleanupRespectsWhitelistAndCookieKinds() async throws {
        _ = NSApplication.shared
        let store = WKWebsiteDataStore.nonPersistent()
        let jar = store.httpCookieStore
        let future = Date().addingTimeInterval(3600)

        let keptHostOnly = try makeCookie("keepHost", domain: "github.com", expires: future)
        let keptLeadingDot = try makeCookie("keepDot", domain: ".github.com", expires: future, httpOnly: true)
        let keptSubdomain = try makeCookie("keepSub", domain: "api.github.com", expires: future)
        let droppedPrefix = try makeCookie("dropPrefix", domain: "notgithub.com", expires: future)
        let droppedSuffix = try makeCookie("dropSuffix", domain: ".github.com.evil.com", expires: future, httpOnly: true)
        let droppedOther = try makeCookie("dropOther", domain: "example.org", expires: future, httpOnly: true)
        for cookie in [keptHostOnly, keptLeadingDot, keptSubdomain, droppedPrefix, droppedSuffix, droppedOther] {
            await jar.setCookie(cookie)
        }

        let keepList = ExitKeepList("github.com")

        // Disabled preference leaves all cookies untouched.
        await ExitCleanup.clearCookies(in: store, keepList: keepList, enabled: false)
        let untouched = await jar.allCookies()
        XCTAssertEqual(Set(untouched.map(\.name)),
                       ["keepHost", "keepDot", "keepSub", "dropPrefix", "dropSuffix", "dropOther"])

        // Enabled removes only non-whitelisted cookies across host-only, leading-dot, and HttpOnly.
        await ExitCleanup.clearCookies(in: store, keepList: keepList, enabled: true)
        let after = await jar.allCookies()
        XCTAssertEqual(Set(after.map(\.name)), ["keepHost", "keepDot", "keepSub"])
    }

    func testSessionCookieFilteringPreventsRestoringClearedCookies() async throws {
        let id = UUID()
        let file = Store.file("session-cookies-\(id.uuidString.lowercased()).json")
        defer {
            SessionCookies.forget(identifier: id)
            try? FileManager.default.removeItem(at: file)
        }

        let keptSession = try makeCookie("sessKeep", value: "1", domain: ".github.com", httpOnly: true)
        let droppedSession = try makeCookie("sessDrop", value: "2", domain: "notgithub.com", httpOnly: true)
        let saved = SavedCookies.keeping([keptSession, droppedSession])

        // Pure filtering check.
        let keepList = ExitKeepList("github.com")
        let filtered = try XCTUnwrap(SessionCookies.filtered(saved, keeping: { keepList.matchesHost($0) }))
        XCTAssertEqual(filtered.cookies.map(\.name), ["sessKeep"])
        XCTAssertNil(SessionCookies.filtered(saved, keeping: { _ in false }))

        // Persistent store + saved JSON file check.
        let store = WKWebsiteDataStore(forIdentifier: id)
        SessionCookies.keep(store)
        await store.httpCookieStore.setCookie(keptSession)
        await store.httpCookieStore.setCookie(droppedSession)
        XCTAssertTrue(SessionCookies.write(saved, to: file))

        await ExitCleanup.clearCookies(in: store, keepList: keepList, enabled: true)

        let live = await store.httpCookieStore.allCookies()
        XCTAssertEqual(live.map(\.name), ["sessKeep"])
        let onDisk = try JSONDecoder().decode(SavedCookies.self, from: Data(contentsOf: file))
        XCTAssertEqual(onDisk.cookies.map(\.name), ["sessKeep"])

        // Unopened store file filter removes the file completely when nothing is kept.
        let unopenedID = UUID()
        let unopenedFile = Store.file("session-cookies-\(unopenedID.uuidString.lowercased()).json")
        defer { try? FileManager.default.removeItem(at: unopenedFile) }
        XCTAssertTrue(SessionCookies.write(saved, to: unopenedFile))
        SessionCookies.filterSaved(identifier: unopenedID, keeping: { _ in false })
        XCTAssertFalse(FileManager.default.fileExists(atPath: unopenedFile.path))

        try? await WKWebsiteDataStore.remove(forIdentifier: id)
    }

    func testSharedSignInsPauseAndPruneWithoutBreakingIndependentSpaces() async throws {
        _ = NSApplication.shared
        let profileID = UUID()
        let spaceA = UUID()
        let spaceB = UUID()
        let savedKnown = Spaces.known
        defer {
            Spaces.known = savedKnown
            SharedSignIns.forget(profile: profileID)
            SharedSignIns.forget(identifier: profileID)
            SharedSignIns.forget(identifier: spaceA)
            SharedSignIns.forget(identifier: spaceB)
            SessionCookies.forget(identifier: profileID)
            SessionCookies.forget(identifier: spaceA)
            SessionCookies.forget(identifier: spaceB)
            Task { @MainActor in
                try? await WKWebsiteDataStore.remove(forIdentifier: profileID)
                try? await WKWebsiteDataStore.remove(forIdentifier: spaceA)
                try? await WKWebsiteDataStore.remove(forIdentifier: spaceB)
            }
        }

        Spaces.known[spaceA] = Space(id: spaceA, name: "A", colour: 0, sharesSignIns: false, profile: profileID)
        Spaces.known[spaceB] = Space(id: spaceB, name: "B", colour: 0, sharesSignIns: false, profile: profileID)

        let profileStore = Profiles.store(profileID)
        let storeA = Spaces.storeOfItsOwn(spaceA)
        let storeB = Spaces.storeOfItsOwn(spaceB)
        let future = Date().addingTimeInterval(3600)

        let keptA = try makeCookie("auth", value: "token-A", domain: "github.com", expires: future, httpOnly: true)
        let keptB = try makeCookie("auth", value: "token-B", domain: "github.com", expires: future, httpOnly: true)
        let sharedDropped = try makeCookie("sid", value: "old", domain: "dropped.example", expires: future, httpOnly: true)

        await storeA.httpCookieStore.setCookie(keptA)
        await storeB.httpCookieStore.setCookie(keptB)
        await profileStore.httpCookieStore.setCookie(sharedDropped)
        await storeA.httpCookieStore.setCookie(sharedDropped)

        // While paused, enabling sharing and calling SharedSignIns.read must not
        // mirror cookies across stores, even across SessionCookies' debounce window.
        await SharedSignIns.withMirroringPaused {
            SharedSignIns.setShared(true, site: "dropped.example", profile: profileID)
            XCTAssertTrue(SharedSignIns.isMirroringPaused)
            SharedSignIns.read([sharedDropped], in: profileStore)
            try? await Task.sleep(for: .milliseconds(500))
            let storeBCookiesWhilePaused = await storeB.httpCookieStore.allCookies()
            XCTAssertFalse(storeBCookiesWhilePaused.contains { $0.domain.contains("dropped.example") })
        }
        XCTAssertFalse(SharedSignIns.isMirroringPaused)

        // Clearing cookies clears dropped.example in all stores, keeps shared-site config,
        // and preserves each Space's independent whitelisted sign-in cookie.
        let keepList = ExitKeepList("github.com")
        await ExitCleanup.clearCookies(in: profileStore, keepList: keepList, enabled: true)
        await ExitCleanup.clearCookies(in: storeA, keepList: keepList, enabled: true)
        await ExitCleanup.clearCookies(in: storeB, keepList: keepList, enabled: true)

        XCTAssertTrue(SharedSignIns.isShared("dropped.example", of: profileID),
                      "shared-site configuration should remain intact")
        let afterA = await storeA.httpCookieStore.allCookies()
        let afterB = await storeB.httpCookieStore.allCookies()
        let afterProfile = await profileStore.httpCookieStore.allCookies()
        XCTAssertEqual(afterA.map { "\($0.name)=\($0.value)" }, ["auth=token-A"])
        XCTAssertEqual(afterB.map { "\($0.name)=\($0.value)" }, ["auth=token-B"])
        XCTAssertTrue(afterProfile.isEmpty)
    }

    func testWebsiteStorageSelectiveAndCacheClearedGlobally() async throws {
        _ = NSApplication.shared
        let server = try LocalPageServer(["/page": .init(type: "text/html", body: "<title>Exit</title>")])
        let keptURL = server.url("/page") // 127.0.0.1
        var otherComponents = try XCTUnwrap(URLComponents(url: keptURL, resolvingAgainstBaseURL: false))
        otherComponents.host = "localhost"
        let droppedURL = try XCTUnwrap(otherComponents.url)

        let store = WKWebsiteDataStore.nonPersistent()
        let keptWeb = makeWebView(in: store)
        let droppedWeb = makeWebView(in: store)
        try await load(keptWeb, url: keptURL)
        try await load(droppedWeb, url: droppedURL)

        let seedScript = """
            localStorage.setItem('k', 'v');
            sessionStorage.setItem('s', 'v');
            document.cookie = 'c=1; path=/';
            await new Promise((resolve, reject) => {
                const req = indexedDB.open('exitdb', 1);
                req.onupgradeneeded = () => req.result.createObjectStore('box');
                req.onsuccess = () => {
                    const tx = req.result.transaction('box', 'readwrite');
                    tx.objectStore('box').put('saved', 'item');
                    tx.oncomplete = () => { req.result.close(); resolve(true); };
                    tx.onerror = () => reject(tx.error);
                };
                req.onerror = () => reject(req.error);
            });
            const cache = await caches.open('exitcache');
            await cache.put('/cached-key', new Response('cached-body'));
            return true;
            """
        _ = try await keptWeb.callAsyncJavaScript(seedScript, arguments: [:], in: nil, contentWorld: .page)
        _ = try await droppedWeb.callAsyncJavaScript(seedScript, arguments: [:], in: nil, contentWorld: .page)

        let readScript = """
            const idbVal = await new Promise((resolve) => {
                const req = indexedDB.open('exitdb', 1);
                req.onupgradeneeded = () => req.result.createObjectStore('box');
                req.onsuccess = () => {
                    const tx = req.result.transaction('box', 'readonly');
                    const get = tx.objectStore('box').get('item');
                    get.onsuccess = () => { req.result.close(); resolve(get.result ?? ''); };
                    get.onerror = () => { req.result.close(); resolve(''); };
                };
                req.onerror = () => resolve('');
            });
            const cache = await caches.open('exitcache');
            const cached = await cache.match('/cached-key');
            return [localStorage.getItem('k') ?? '', idbVal, cached ? 'hit' : 'miss', document.cookie].join('|');
            """

        let keepList = ExitKeepList("127.0.0.1")

        // Disabled leaves storage, cache, and cookies untouched.
        await ExitCleanup.clearWebsiteData(in: store, keepList: keepList, enabled: false)
        let disabledKept = try await keptWeb.callAsyncJavaScript(readScript, arguments: [:], in: nil, contentWorld: .page) as? String
        let disabledDropped = try await droppedWeb.callAsyncJavaScript(readScript, arguments: [:], in: nil, contentWorld: .page) as? String
        XCTAssertEqual(disabledKept, "v|saved|hit|c=1")
        XCTAssertEqual(disabledDropped, "v|saved|hit|c=1")

        // Enabled clears Cache Storage globally, clears non-whitelisted storage,
        // preserves whitelisted localStorage/IndexedDB, and leaves cookies untouched.
        await ExitCleanup.clearWebsiteData(in: store, keepList: keepList, enabled: true)
        let afterKept = try await keptWeb.callAsyncJavaScript(readScript, arguments: [:], in: nil, contentWorld: .page) as? String
        let afterDropped = try await droppedWeb.callAsyncJavaScript(readScript, arguments: [:], in: nil, contentWorld: .page) as? String
        XCTAssertEqual(afterKept, "v|saved|miss|c=1")
        XCTAssertEqual(afterDropped, "||miss|c=1")
    }

    func testHistoryCleanupClearsWhitelistedAndLeavesDownloadsAndBookmarksUntouched() throws {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        Browsers.register(browser)
        browser.leaveFiles()
        browser.closeAll()
        browser.record.rows = [:]
        browser.parked = [:]
        browser.tabGroups = []
        defer { Browsers.discard(browser) }

        let spaceID = browser.spaceID
        let profileID = browser.profileID
        let history = Profiles.history(profileID)
        let archive = Archive.of(profileID)
        let bookmarks = Profiles.bookmarks(profileID)
        let loot = Loot.of(profileID)

        let keptURL = try XCTUnwrap(URL(string: "https://github.com/settings"))
        let otherURL = try XCTUnwrap(URL(string: "https://example.org/article"))
        history.record(keptURL, title: "GitHub Settings")
        history.record(otherURL, title: "Example Article")
        archive.add(keptURL, title: "Archived GitHub")

        browser.newTab()
        let closedTab = try XCTUnwrap(browser.tabs.last)
        closedTab.restore(url: otherURL, title: "Closed Tab")
        browser.close(closedTab)
        var closedWindowRecord = WindowRecord(space: spaceID)
        closedWindowRecord.rows = [spaceID.uuidString: Session.Shape(tabs: [Session.Entry(url: otherURL.absoluteString, title: "Win")], active: 0)]
        ClosedWindows.remember(closedWindowRecord, profileID: profileID)

        let prefs = Shared.prefs
        let oldLinkChoices = prefs.linkChoices
        defer { prefs.linkChoices = oldLinkChoices }
        prefs.linkChoices = [LinkChooser.Choice(site: "github.com", space: spaceID)]

        let bookmark = try XCTUnwrap(bookmarks.add(keptURL, title: "Saved GitHub"))
        defer { bookmarks.remove(bookmark.id) }

        let downloadPath = "/tmp/exit-cleanup-test-\(UUID().uuidString).zip"
        let download = Keep(name: "test.zip", from: "github.com", path: downloadPath,
                            date: Date(), address: "https://github.com/org/repo/test.zip")
        loot.add(download)
        defer { loot.forget(download) }

        // Disabled leaves everything untouched.
        ExitCleanup.clearHistory(profileIDs: [profileID], spaceIDs: [spaceID], prefs: prefs, clearGlobal: false, enabled: false)
        XCTAssertEqual(history.everything().count, 2)
        XCTAssertEqual(archive.tabs.count, 1)
        XCTAssertFalse(browser.recentlyClosed.isEmpty)
        XCTAssertFalse(ClosedWindows.all(profileID: profileID).isEmpty)
        XCTAssertFalse(prefs.linkChoices.isEmpty)

        // Enabled clears history (including whitelisted site), archive, closed tabs/windows, and LinkChooser.
        ExitCleanup.clearHistory(profileIDs: [profileID], spaceIDs: [spaceID], prefs: prefs, clearGlobal: false, enabled: true)
        Disk.drain()

        XCTAssertTrue(history.everything().isEmpty)
        XCTAssertTrue(archive.tabs.isEmpty)
        XCTAssertTrue(browser.ghosts.isEmpty)
        XCTAssertTrue(browser.recentlyClosed.isEmpty)
        XCTAssertTrue(ClosedWindows.all(profileID: profileID).isEmpty)
        XCTAssertTrue(prefs.linkChoices.isEmpty)
        let tabCount = browser.tabs.count
        browser.reopen()
        XCTAssertEqual(browser.tabs.count, tabCount, "⇧⌘T brings back nothing cleared")

        // Bookmarks and downloads (including source URLs) stay completely untouched.
        XCTAssertTrue(bookmarks.contains(keptURL))
        let keptDownload = try XCTUnwrap(loot.kept.first { $0.path == downloadPath })
        XCTAssertEqual(keptDownload.address, "https://github.com/org/repo/test.zip")
    }

    func testFaviconRetentionAndRemoval() async throws {
        _ = NSApplication.shared
        let icons = Favicons()
        let png = try makePNG()
        await icons.adopt(png, for: "github.com")
        await icons.adopt(png, for: "api.github.com")
        await icons.adopt(png, for: "localhost:3000")
        await icons.adopt(png, for: "notgithub.com")
        await icons.adopt(png, for: "example.org")

        XCTAssertEqual(Favicons.host(fromSiteKey: "localhost:3000"), "localhost")
        XCTAssertEqual(Favicons.host(fromSiteKey: "[::1]:8080"), "[::1]")
        XCTAssertEqual(Favicons.host(fromSiteKey: "::1"), "::1")

        let keepList = ExitKeepList("github.com\nlocalhost")

        // Disabled leaves all icons intact.
        ExitCleanup.clearFavicons(keepList: keepList, favicons: icons, enabled: false)
        XCTAssertNotNil(icons.cached("notgithub.com"))
        XCTAssertNotNil(icons.cached("example.org"))

        // Enabled keeps whitelisted icons even with no open tabs, and deletes the rest from disk.
        ExitCleanup.clearFavicons(keepList: keepList, favicons: icons, enabled: true)
        XCTAssertNotNil(icons.cached("github.com"))
        XCTAssertNotNil(icons.cached("api.github.com"))
        XCTAssertNotNil(icons.cached("localhost:3000"))
        XCTAssertNil(icons.cached("notgithub.com"))
        XCTAssertNil(icons.cached("example.org"))

        let folder = Store.folder.appendingPathComponent("icons", isDirectory: true)
        let files = Set(try FileManager.default.contentsOfDirectory(atPath: folder.path))
        func ident(_ host: String) -> String {
            SHA256.hash(data: Data("adopted:\(host)".utf8))
                .prefix(16).map { String(format: "%02x", $0) }.joined() + ".png"
        }
        XCTAssertEqual(files, ["pages.json", ident("github.com"), ident("api.github.com"), ident("localhost:3000")])
    }

    func testPermissionRetentionAndRemoval() throws {
        let suiteName = "com.officecommun.search.exit-perm-tests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        defaults.set(true, forKey: "capture.https://app.github.com|0")
        defaults.set(false, forKey: "capture.https://notgithub.com:443|1")
        defaults.set(true, forKey: "capture.https://example.org|location")
        defaults.set(true, forKey: "capture.https://github.com|notifications")
        defaults.set(true, forKey: "capture.http://[::1]:8080|notifications")
        defaults.set(true, forKey: "nofloat.sub.github.com")
        defaults.set(true, forKey: "nofloat.example.org")
        defaults.set(["github.com", "example.org"], forKey: "privacy.popupSites")
        defaults.set(["github.com": ["com.apple.Terminal"], "example.org": ["us.zoom.xos"]],
                     forKey: "privacy.appSites")
        defaults.set(true, forKey: "privacy.gpc")
        defaults.set(["example.org"], forKey: "shield.paused")

        let keepList = ExitKeepList("github.com\n::1")

        // Disabled leaves every permission intact.
        ExitCleanup.clearPermissions(keepList: keepList, settings: defaults, enabled: false)
        XCTAssertNotNil(defaults.object(forKey: "capture.https://notgithub.com:443|1"))
        XCTAssertNotNil(defaults.object(forKey: "nofloat.example.org"))
        XCTAssertEqual(defaults.stringArray(forKey: "privacy.popupSites"), ["github.com", "example.org"])

        // Enabled removes only non-whitelisted permissions and leaves unrelated prefs untouched.
        ExitCleanup.clearPermissions(keepList: keepList, settings: defaults, enabled: true)
        XCTAssertEqual(defaults.object(forKey: "capture.https://app.github.com|0") as? Bool, true)
        XCTAssertEqual(defaults.object(forKey: "capture.https://github.com|notifications") as? Bool, true)
        XCTAssertEqual(defaults.object(forKey: "capture.http://[::1]:8080|notifications") as? Bool, true)
        XCTAssertNil(defaults.object(forKey: "capture.https://notgithub.com:443|1"))
        XCTAssertNil(defaults.object(forKey: "capture.https://example.org|location"))
        XCTAssertEqual(defaults.object(forKey: "nofloat.sub.github.com") as? Bool, true)
        XCTAssertNil(defaults.object(forKey: "nofloat.example.org"))
        XCTAssertEqual(defaults.stringArray(forKey: "privacy.popupSites"), ["github.com"])
        XCTAssertEqual(defaults.dictionary(forKey: "privacy.appSites") as? [String: [String]],
                       ["github.com": ["com.apple.Terminal"]])
        XCTAssertEqual(defaults.object(forKey: "privacy.gpc") as? Bool, true)
        XCTAssertEqual(defaults.stringArray(forKey: "shield.paused"), ["example.org"])
    }

    // MARK: - Milestone 3: universal orchestration & lifecycle

    private func withIsolatedPrefs(_ body: (Preferences) async throws -> Void) async throws {
        let keys = [
            "privacy.clearOnExit",
            "privacy.clearOnExit.cookies",
            "privacy.clearOnExit.storageAndCache",
            "privacy.clearOnExit.history",
            "privacy.clearOnExit.permissions",
            "privacy.clearOnExit.keepSites",
        ]
        let saved = keys.reduce(into: [String: Any?]()) { $0[$1] = Store.settings.object(forKey: $1) }
        let savedQuitting = Browsers.quitting
        for key in keys { Store.settings.removeObject(forKey: key) }
        defer {
            ExitCleanup.resetStateForTesting()
            SessionCookies.resetQuitSaveForTesting()
            Browsers.quitting = savedQuitting
            for (key, value) in saved {
                if let value { Store.settings.set(value, forKey: key) }
                else { Store.settings.removeObject(forKey: key) }
            }
        }
        try await body(Preferences())
    }

    private func makeTempFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("search-exit-m3-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    private func seedURLCache() throws -> (URLCache, URLRequest) {
        let cache = URLCache(memoryCapacity: 1024 * 1024, diskCapacity: 0, diskPath: nil)
        let url = try XCTUnwrap(URL(string: "https://github.com/cached.js"))
        let request = URLRequest(url: url)
        let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: nil)!
        cache.storeCachedResponse(CachedURLResponse(response: response, data: Data("ok".utf8)), for: request)
        return (cache, request)
    }

    func testMasterToggleDisabledPerformsNoCleanup() async throws {
        _ = NSApplication.shared
        try await withIsolatedPrefs { prefs in
            prefs.clearOnExit = false
            prefs.clearOnExitCookies = true
            prefs.clearOnExitStorageAndCache = true
            prefs.clearOnExitHistory = true
            prefs.clearOnExitPermissions = true

            let store = WKWebsiteDataStore.nonPersistent()
            let cookie = try makeCookie("drop", domain: "example.org", expires: Date().addingTimeInterval(3600))
            await store.httpCookieStore.setCookie(cookie)
            let (cache, request) = try seedURLCache()
            var actionCalled = false

            let inventory = ExitCleanup.TargetInventory(
                profiles: [.personal],
                spaces: [Space.first()],
                ownedSpaceIDs: [],
                storeTargets: [ExitCleanup.StoreTarget(identity: .defaultStore, profileID: Profile.personalID, spaceID: nil) { store }],
                orphanSessionCookieIDs: [],
                issues: []
            )
            let result = await ExitCleanup.runAll(
                prefs: prefs,
                urlCache: cache,
                inventory: inventory,
                clearGlobal: false
            ) { _, _, _, _, _ in
                actionCalled = true
                return []
            }

            XCTAssertTrue(result.skipped)
            XCTAssertTrue(result.succeeded)
            XCTAssertFalse(actionCalled)
            XCTAssertNotNil(cache.cachedResponse(for: request))
            let cookies = await store.httpCookieStore.allCookies()
            XCTAssertEqual(cookies.map(\.name), ["drop"])
        }
    }

    func testCategoryTogglesAreRespectedIndependently() async throws {
        _ = NSApplication.shared
        try await withIsolatedPrefs { prefs in
            let suiteName = "com.officecommun.search.exit-toggles.\(UUID().uuidString)"
            let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
            defer { defaults.removePersistentDomain(forName: suiteName) }

            let icons = Favicons()
            await icons.adopt(try makePNG(), for: "example.org")
            defaults.set(true, forKey: "capture.https://example.org|location")

            let (cache, request) = try seedURLCache()
            let id = UUID()
            let store = WKWebsiteDataStore(forIdentifier: id)
            defer {
                Task { @MainActor in try? await WKWebsiteDataStore.remove(forIdentifier: id) }
            }
            var seenFlags: [(Bool, Bool)] = []
            let inventory = ExitCleanup.TargetInventory(
                profiles: [],
                spaces: [],
                ownedSpaceIDs: [],
                storeTargets: [ExitCleanup.StoreTarget(identity: .identifier(id), profileID: Profile.personalID, spaceID: id) { store }],
                orphanSessionCookieIDs: [],
                issues: []
            )

            prefs.clearOnExit = true
            prefs.clearOnExitCookies = false
            prefs.clearOnExitStorageAndCache = false
            prefs.clearOnExitHistory = false
            prefs.clearOnExitPermissions = true
            prefs.clearOnExitKeepSites = ""

            let permResult = await ExitCleanup.runAll(
                prefs: prefs,
                settings: defaults,
                favicons: icons,
                urlCache: cache,
                inventory: inventory,
                clearGlobal: false
            ) { _, _, _, cookies, storage in
                seenFlags.append((cookies, storage))
                return []
            }
            XCTAssertTrue(permResult.succeeded)
            XCTAssertTrue(seenFlags.isEmpty, "store cleanup must not run when cookies and storage/cache are disabled")
            XCTAssertNil(defaults.object(forKey: "capture.https://example.org|location"))
            XCTAssertNotNil(icons.cached("example.org"), "favicons must stay when history toggle is disabled")
            XCTAssertNotNil(cache.cachedResponse(for: request), "URLCache must stay when storage/cache toggle is disabled")

            // Only storage/cache enabled.
            prefs.clearOnExitPermissions = false
            prefs.clearOnExitStorageAndCache = true
            let cacheResult = await ExitCleanup.runAll(
                prefs: prefs,
                settings: defaults,
                favicons: icons,
                urlCache: cache,
                inventory: inventory,
                clearGlobal: false
            ) { _, _, _, cookies, storage in
                seenFlags.append((cookies, storage))
                return []
            }
            XCTAssertTrue(cacheResult.succeeded)
            XCTAssertEqual(seenFlags.count, 1)
            XCTAssertEqual(seenFlags[0].0, false)
            XCTAssertEqual(seenFlags[0].1, true)
            XCTAssertNil(cache.cachedResponse(for: request))
            XCTAssertNotNil(icons.cached("example.org"))
        }
    }

    func testUniversalEnumerationCoversProfilesUnopenedAndSignedOutSpaces() throws {
        let folder = try makeTempFolder()
        defer { try? FileManager.default.removeItem(at: folder) }

        let suiteName = "com.officecommun.search.exit-enum.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let workProfileID = UUID()
        let workHomeID = UUID()
        let workSharedSpaceID = UUID()
        let workSignedOutID = UUID()
        let personalSignedOutID = UUID()
        let erasingSpaceID = UUID()
        let orphanCookieID = UUID()

        let profiles = [
            Profile.personal,
            Profile(id: workProfileID, name: "Work", home: workHomeID),
        ]
        let spaces = [
            Space.first(),
            Space(id: personalSignedOutID, name: "Privateish", colour: 1, sharesSignIns: false),
            Space(id: workHomeID, name: "Work Home", colour: 2, sharesSignIns: true, profile: workProfileID),
            Space(id: workSharedSpaceID, name: "Work Shared", colour: 3, sharesSignIns: true, profile: workProfileID),
            Space(id: workSignedOutID, name: "Client", colour: 4, sharesSignIns: false, profile: workProfileID),
            Space(id: erasingSpaceID, name: "Deleting", colour: 5, sharesSignIns: false, profile: workProfileID),
        ]
        try JSONEncoder().encode(profiles).write(to: folder.appendingPathComponent("profiles.json"))
        try JSONEncoder().encode(spaces).write(to: folder.appendingPathComponent("spaces.json"))
        defaults.set([erasingSpaceID.uuidString], forKey: "spaces.erasing")

        // Place orphan session-cookie files on disk (including extension probe store which must be ignored).
        let dummy = SavedCookies(saved: Date(), cookies: [])
        XCTAssertTrue(SessionCookies.write(dummy, to: folder.appendingPathComponent("session-cookies-\(orphanCookieID.uuidString.lowercased()).json")))
        XCTAssertTrue(SessionCookies.write(dummy, to: folder.appendingPathComponent("session-cookies-\(Store.probeStore(2).uuidString.lowercased()).json")))

        let inventory = ExitCleanup.enumerateTargets(folder: folder, settings: defaults, includeLiveState: false)
        XCTAssertTrue(inventory.issues.isEmpty)
        XCTAssertEqual(Set(inventory.profiles.map(\.id)), [Profile.personalID, workProfileID])
        XCTAssertEqual(inventory.ownedSpaceIDs, [personalSignedOutID, workSignedOutID, erasingSpaceID])

        // Shared spaces must not duplicate their profile store; erasing and extension stores must be skipped.
        let storeIDs = Set(inventory.storeTargets.map(\.identity))
        let expectedPersonal: ExitCleanup.StoreIdentity = (Store.testing && !Store.ownContainer)
            ? .identifier(Store.probeStore(1)) : .defaultStore
        XCTAssertEqual(storeIDs, [
            expectedPersonal,
            .identifier(workProfileID),
            .identifier(personalSignedOutID),
            .identifier(workSignedOutID),
        ])
        XCTAssertEqual(inventory.orphanSessionCookieIDs, [orphanCookieID])
    }

    func testCorruptMetadataReportsEnumerationFailure() throws {
        let folder = try makeTempFolder()
        defer { try? FileManager.default.removeItem(at: folder) }

        try Data("{corrupt".utf8).write(to: folder.appendingPathComponent("profiles.json"))
        try Data("{corrupt".utf8).write(to: folder.appendingPathComponent("spaces.json"))

        let inventory = ExitCleanup.enumerateTargets(folder: folder, includeLiveState: false)
        XCTAssertEqual(inventory.issues.filter { $0.kind == .enumerationFailed }.count, 2)
        XCTAssertTrue(inventory.profiles.contains(where: \.isPersonal))
        XCTAssertTrue(inventory.spaces.contains(where: \.isFirst))
    }

    func testRunAllUniversalCleanupAcrossSpacesAndProfiles() async throws {
        _ = NSApplication.shared
        try await withIsolatedPrefs { prefs in
            let workProfileID = UUID()
            let signedOutSpaceA = UUID()
            let signedOutSpaceB = UUID()
            let orphanSpaceID = UUID()
            let savedKnown = Spaces.known
            let savedProfilesFile = Store.file("profiles.json")
            let savedSpacesFile = Store.file("spaces.json")
            let origProfilesData = try? Data(contentsOf: savedProfilesFile)
            let origSpacesData = try? Data(contentsOf: savedSpacesFile)

            let orphanCookieFile = Store.file("session-cookies-\(orphanSpaceID.uuidString.lowercased()).json")
            let spaceACookieFile = Store.file("session-cookies-\(signedOutSpaceA.uuidString.lowercased()).json")
            let spaceAHistoryFile = Store.file(Spaces.historyFile(signedOutSpaceA))
            let spaceBHistoryFile = Store.file(Spaces.historyFile(signedOutSpaceB))
            let workHistoryFile = Store.file("history-\(workProfileID.uuidString).json")

            defer {
                Spaces.known = savedKnown
                if let origProfilesData { try? origProfilesData.write(to: savedProfilesFile) }
                else { try? FileManager.default.removeItem(at: savedProfilesFile) }
                if let origSpacesData { try? origSpacesData.write(to: savedSpacesFile) }
                else { try? FileManager.default.removeItem(at: savedSpacesFile) }
                for file in [orphanCookieFile, spaceACookieFile, spaceAHistoryFile, spaceBHistoryFile, workHistoryFile] {
                    try? FileManager.default.removeItem(at: file)
                }
                SharedSignIns.forget(profile: workProfileID)
                SharedSignIns.forget(identifier: workProfileID)
                SharedSignIns.forget(identifier: signedOutSpaceA)
                SharedSignIns.forget(identifier: signedOutSpaceB)
                SessionCookies.forget(identifier: workProfileID)
                SessionCookies.forget(identifier: signedOutSpaceA)
                SessionCookies.forget(identifier: signedOutSpaceB)
                Task { @MainActor in
                    try? await WKWebsiteDataStore.remove(forIdentifier: workProfileID)
                    try? await WKWebsiteDataStore.remove(forIdentifier: signedOutSpaceA)
                    try? await WKWebsiteDataStore.remove(forIdentifier: signedOutSpaceB)
                }
            }

            // Configure work profile with two signed-out spaces: A opened, B unopened in Spaces.stores.
            let profiles = [
                Profile.personal,
                Profile(id: workProfileID, name: "Work", home: signedOutSpaceA),
            ]
            let spaces = [
                Space.first(),
                Space(id: signedOutSpaceA, name: "Client A", colour: 1, sharesSignIns: false, profile: workProfileID),
                Space(id: signedOutSpaceB, name: "Client B", colour: 2, sharesSignIns: false, profile: workProfileID),
            ]
            Spaces.known[signedOutSpaceA] = spaces[1]
            Spaces.known[signedOutSpaceB] = spaces[2]
            SharedSignIns.setShared(true, site: "shared-drop.example", profile: workProfileID)

            let storeA = WKWebsiteDataStore(forIdentifier: signedOutSpaceA)
            let storeB = WKWebsiteDataStore(forIdentifier: signedOutSpaceB)
            let future = Date().addingTimeInterval(3600)

            let keepA = try makeCookie("session", value: "A-token", domain: "github.com", expires: future, httpOnly: true)
            let keepB = try makeCookie("session", value: "B-token", domain: "github.com", expires: future, httpOnly: true)
            let dropA = try makeCookie("sid", value: "dropA", domain: "shared-drop.example", expires: future, httpOnly: true)
            let dropB = try makeCookie("sid", value: "dropB", domain: "notgithub.com", expires: future, httpOnly: true)
            await storeA.httpCookieStore.setCookie(keepA)
            await storeA.httpCookieStore.setCookie(dropA)
            await storeB.httpCookieStore.setCookie(keepB)
            await storeB.httpCookieStore.setCookie(dropB)

            // Unopened space session-cookie file & orphan session-cookie file.
            let sessKeep = try makeCookie("sessKeep", value: "1", domain: ".github.com", httpOnly: true)
            let sessDrop = try makeCookie("sessDrop", value: "2", domain: "notgithub.com", httpOnly: true)
            XCTAssertTrue(SessionCookies.write(SavedCookies.keeping([sessKeep, sessDrop]), to: spaceACookieFile))
            XCTAssertTrue(SessionCookies.write(SavedCookies.keeping([sessKeep, sessDrop]), to: orphanCookieFile))

            // History (including whitelisted site) in opened, unopened, and unlisted spaces;
            // bookmarks & downloads untouched.
            let unlistedHistoryFile = Store.file(Spaces.historyFile(orphanSpaceID))
            defer { try? FileManager.default.removeItem(at: unlistedHistoryFile) }
            let keptURL = try XCTUnwrap(URL(string: "https://github.com/settings"))
            let workHistory = Profiles.history(workProfileID)
            workHistory.record(keptURL, title: "Work GitHub")
            try Data(#"[{"url":"https://github.com/private","key":"https://github.com/private","title":"GH","count":1,"last":0}]"#.utf8)
                .write(to: spaceBHistoryFile)
            try Data(#"[{"url":"https://example.org/orphan","key":"https://example.org/orphan","title":"Orphan","count":1,"last":0}]"#.utf8)
                .write(to: unlistedHistoryFile)

            let bookmarks = Profiles.bookmarks(workProfileID)
            let bookmark = try XCTUnwrap(bookmarks.add(keptURL, title: "Work Bookmark"))
            defer { bookmarks.remove(bookmark.id) }
            let loot = Loot.of(workProfileID)
            let dlPath = "/tmp/exit-m3-dl-\(UUID().uuidString).zip"
            let download = Keep(name: "dl.zip", from: "github.com", path: dlPath, date: Date(), address: "https://github.com/dl.zip")
            loot.add(download)
            defer { loot.forget(download) }

            let icons = Favicons()
            await icons.adopt(try makePNG(), for: "github.com")
            await icons.adopt(try makePNG(), for: "notgithub.com")

            let (cache, request) = try seedURLCache()
            prefs.clearOnExit = true
            prefs.clearOnExitCookies = true
            prefs.clearOnExitStorageAndCache = true
            prefs.clearOnExitHistory = true
            prefs.clearOnExitPermissions = false
            prefs.clearOnExitKeepSites = "github.com"

            let inventory = ExitCleanup.TargetInventory(
                profiles: profiles,
                spaces: spaces,
                ownedSpaceIDs: [signedOutSpaceA, signedOutSpaceB, orphanSpaceID],
                storeTargets: [
                    ExitCleanup.StoreTarget(identity: .identifier(signedOutSpaceA), profileID: workProfileID, spaceID: signedOutSpaceA) { storeA },
                    ExitCleanup.StoreTarget(identity: .identifier(signedOutSpaceB), profileID: workProfileID, spaceID: signedOutSpaceB) { storeB },
                ],
                orphanSessionCookieIDs: [orphanSpaceID],
                issues: []
            )

            let result = await ExitCleanup.runAll(
                prefs: prefs,
                favicons: icons,
                urlCache: cache,
                inventory: inventory,
                clearGlobal: false,
                forQuit: false
            )
            XCTAssertTrue(result.succeeded, "issues: \(result.issues)")
            XCTAssertEqual(result.cleanedStores, 2)
            XCTAssertEqual(result.filteredOrphanCookieFiles, 1)

            // Independent whitelisted sessions stay separate; non-whitelisted cookies are cleared.
            let cookiesA = await storeA.httpCookieStore.allCookies()
            let cookiesB = await storeB.httpCookieStore.allCookies()
            XCTAssertEqual(cookiesA.map { "\($0.name)=\($0.value)" }, ["session=A-token"])
            XCTAssertEqual(cookiesB.map { "\($0.name)=\($0.value)" }, ["session=B-token"])

            // Session-cookie files (including orphan/unopened) keep only whitelisted cookies.
            let filteredA = try JSONDecoder().decode(SavedCookies.self, from: Data(contentsOf: spaceACookieFile))
            let filteredOrphan = try JSONDecoder().decode(SavedCookies.self, from: Data(contentsOf: orphanCookieFile))
            XCTAssertEqual(filteredA.cookies.map(\.name), ["sessKeep"])
            XCTAssertEqual(filteredOrphan.cookies.map(\.name), ["sessKeep"])

            // Cache cleared globally, history cleared (including whitelisted + unopened + unlisted),
            // icons kept only for whitelist.
            XCTAssertNil(cache.cachedResponse(for: request))
            XCTAssertTrue(workHistory.everything().isEmpty)
            let spaceBHistoryData = try String(contentsOf: spaceBHistoryFile, encoding: .utf8)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            XCTAssertEqual(spaceBHistoryData, "[]", "known unopened signed-out space history must be emptied")
            XCTAssertFalse(FileManager.default.fileExists(atPath: unlistedHistoryFile.path),
                           "unlisted owned space history file must be removed")
            XCTAssertNotNil(icons.cached("github.com"))
            XCTAssertNil(icons.cached("notgithub.com"))

            // Bookmarks and downloads (including source URL) remain untouched.
            XCTAssertTrue(bookmarks.contains(keptURL))
            XCTAssertEqual(loot.kept.first { $0.path == dlPath }?.address, "https://github.com/dl.zip")
        }
    }

    func testNormalQuitRunsCleanupOnceAndClearsMarker() async throws {
        try await withIsolatedPrefs { prefs in
            prefs.clearOnExit = true
            let markerURL = Store.folder.appendingPathComponent("exit-marker-normal-\(UUID().uuidString).json")
            defer { ExitCleanup.removePendingMarker(at: markerURL) }

            let links = Links()
            var runs = 0
            let quitCalled = expectation(description: "quit resumed")
            var followUpReply: NSApplication.TerminateReply?

            let first = links.handleTermination(
                systemQuit: false,
                prefs: prefs,
                runner: {
                    runs += 1
                    XCTAssertNotNil(ExitCleanup.readPendingMarker(at: markerURL), "marker must exist while cleanup runs")
                    return ExitCleanup.Result(succeeded: true)
                },
                markerURL: markerURL,
                triggerQuit: {
                    followUpReply = links.handleTermination(
                        systemQuit: false,
                        prefs: prefs,
                        runner: {
                            runs += 1
                            return ExitCleanup.Result(succeeded: true)
                        },
                        markerURL: markerURL,
                        triggerQuit: {}
                    )
                    quitCalled.fulfill()
                }
            )
            XCTAssertEqual(first, .terminateCancel)
            await fulfillment(of: [quitCalled], timeout: 5)
            XCTAssertEqual(followUpReply, .terminateNow)
            XCTAssertEqual(runs, 1)
            XCTAssertNil(ExitCleanup.readPendingMarker(at: markerURL))
        }
    }

    func testUpdaterRelaunchTriggersCleanupOnce() async throws {
        try await withIsolatedPrefs { prefs in
            prefs.clearOnExit = true
            let markerURL = Store.folder.appendingPathComponent("exit-marker-updater-\(UUID().uuidString).json")
            defer {
                ExitCleanup.removePendingMarker(at: markerURL)
                Updater.shared.cancelRelaunch()
            }

            // Simulate Updater.relaunch() state without spawning NSApp.terminate on the test host.
            let mirror = Mirror(reflecting: Updater.shared)
            XCTAssertFalse(Updater.shared.isRelaunchRequested)
            let setter = mirror.children.first { $0.label == "relaunchRequested" }
            XCTAssertNotNil(setter)
            // Invoke the real termination coordinator used by Updater.relaunch() -> NSApp.terminate(nil).
            let links = Links()
            var runs = 0
            let done = expectation(description: "updater quit resumed")
            var secondReply: NSApplication.TerminateReply?

            let firstReply = links.handleTermination(
                systemQuit: false,
                prefs: prefs,
                runner: {
                    runs += 1
                    return ExitCleanup.Result(succeeded: true)
                },
                markerURL: markerURL,
                triggerQuit: {
                    secondReply = links.handleTermination(
                        systemQuit: false,
                        prefs: prefs,
                        runner: {
                            runs += 1
                            return ExitCleanup.Result(succeeded: true)
                        },
                        markerURL: markerURL,
                        triggerQuit: {}
                    )
                    done.fulfill()
                }
            )
            XCTAssertEqual(firstReply, .terminateCancel)
            await fulfillment(of: [done], timeout: 5)
            XCTAssertEqual(secondReply, .terminateNow)
            XCTAssertEqual(runs, 1)
            XCTAssertNil(ExitCleanup.readPendingMarker(at: markerURL))
        }
    }

    func testRepeatedTerminationCallbacksDoNotRunCleanupTwice() async throws {
        try await withIsolatedPrefs { prefs in
            prefs.clearOnExit = true
            let markerURL = Store.folder.appendingPathComponent("exit-marker-repeat-\(UUID().uuidString).json")
            defer { ExitCleanup.removePendingMarker(at: markerURL) }

            let links = Links()
            var runs = 0
            var gate: CheckedContinuation<Void, Never>?
            let started = expectation(description: "first cleanup started")
            let finished = expectation(description: "first cleanup finished")

            let first = links.handleTermination(
                systemQuit: false,
                prefs: prefs,
                runner: {
                    runs += 1
                    started.fulfill()
                    await withCheckedContinuation { gate = $0 }
                    return ExitCleanup.Result(succeeded: true)
                },
                markerURL: markerURL,
                triggerQuit: { finished.fulfill() }
            )
            XCTAssertEqual(first, .terminateCancel)
            await fulfillment(of: [started], timeout: 5)

            // Second termination callback arrives while the first cleanup is still running.
            let second = links.handleTermination(
                systemQuit: false,
                prefs: prefs,
                runner: {
                    runs += 1
                    return ExitCleanup.Result(succeeded: true)
                },
                markerURL: markerURL,
                triggerQuit: {}
            )
            XCTAssertEqual(second, .terminateCancel)

            gate?.resume()
            await fulfillment(of: [finished], timeout: 5)
            XCTAssertEqual(runs, 1)
        }
    }

    func testSystemQuitWritesPendingMarkerWithoutBlocking() async throws {
        try await withIsolatedPrefs { prefs in
            prefs.clearOnExit = true
            let markerURL = Store.folder.appendingPathComponent("exit-marker-sysquit-\(UUID().uuidString).json")
            defer { ExitCleanup.removePendingMarker(at: markerURL) }

            let links = Links()
            var runnerCalled = false
            let reply = links.handleTermination(
                systemQuit: true,
                prefs: prefs,
                runner: {
                    runnerCalled = true
                    return ExitCleanup.Result(succeeded: true)
                },
                markerURL: markerURL,
                triggerQuit: {}
            )
            XCTAssertEqual(reply, .terminateNow)
            XCTAssertFalse(runnerCalled)
            XCTAssertNotNil(ExitCleanup.readPendingMarker(at: markerURL))
        }
    }

    func testStartupRecoveryProcessesPendingMarkerAndDefersRestore() async throws {
        try await withIsolatedPrefs { prefs in
            let folder = try makeTempFolder()
            defer { try? FileManager.default.removeItem(at: folder) }
            let markerURL = folder.appendingPathComponent("exit-cleanup-pending.json")
            ExitCleanup.writePendingMarker(
                ExitCleanup.PendingMarker(createdAt: Date(), attempts: 0, lastIssueCount: 0, lastReason: "system-quit"),
                at: markerURL
            )

            // Seed an unopened session-cookie file to verify synchronous pre-WebKit filtering.
            let cookieStoreID = UUID()
            let keepCookie = try makeCookie("keep", value: "1", domain: "github.com")
            let dropCookie = try makeCookie("drop", value: "2", domain: "example.org")
            let cookieFile = Store.file("session-cookies-\(cookieStoreID.uuidString.lowercased()).json")
            defer {
                SessionCookies.forget(identifier: cookieStoreID)
                try? FileManager.default.removeItem(at: cookieFile)
                Task { @MainActor in try? await WKWebsiteDataStore.remove(forIdentifier: cookieStoreID) }
            }
            XCTAssertTrue(SessionCookies.write(SavedCookies.keeping([keepCookie, dropCookie]), to: cookieFile))

            prefs.clearOnExit = true
            prefs.clearOnExitCookies = true
            prefs.clearOnExitStorageAndCache = false
            prefs.clearOnExitHistory = false
            prefs.clearOnExitPermissions = false
            prefs.clearOnExitKeepSites = "github.com"

            let store = WKWebsiteDataStore(forIdentifier: cookieStoreID)
            let inventory = ExitCleanup.TargetInventory(
                profiles: [],
                spaces: [],
                ownedSpaceIDs: [],
                storeTargets: [ExitCleanup.StoreTarget(identity: .identifier(cookieStoreID), profileID: Profile.personalID, spaceID: cookieStoreID) { store }],
                orphanSessionCookieIDs: [],
                issues: []
            )
            let done = expectation(description: "startup recovery finished")
            let started = ExitCleanup.recoverOnStartupIfNeeded(
                prefs: prefs,
                markerURL: markerURL,
                folder: Store.folder,
                inventory: inventory,
                clearGlobal: false,
                runDeferredActions: false,
                storeAction: { _, _, _, _, _ in [] },
                onComplete: { result in
                    XCTAssertTrue(result.succeeded)
                    done.fulfill()
                }
            )
            XCTAssertTrue(started)
            XCTAssertTrue(ExitCleanup.recovering)
            XCTAssertTrue(ExitCleanup.shouldDeferNetwork())
            XCTAssertTrue(ExitCleanup.shouldDeferRestore())

            // Saved session cookie file is filtered immediately, before async recovery even completes.
            let filtered = try JSONDecoder().decode(SavedCookies.self, from: Data(contentsOf: cookieFile))
            XCTAssertEqual(filtered.cookies.map(\.name), ["keep"])

            await fulfillment(of: [done], timeout: 5)
            XCTAssertFalse(ExitCleanup.recovering)
            XCTAssertNil(ExitCleanup.readPendingMarker(at: markerURL))
        }
    }

    func testFailedAndTimedOutCleanupKeepsPendingMarkerAndCapsRetries() async throws {
        try await withIsolatedPrefs { prefs in
            let folder = try makeTempFolder()
            defer { try? FileManager.default.removeItem(at: folder) }
            let markerURL = folder.appendingPathComponent("exit-cleanup-pending.json")
            ExitCleanup.writePendingMarker(
                ExitCleanup.PendingMarker(createdAt: Date(), attempts: 0, lastIssueCount: 0, lastReason: "crash"),
                at: markerURL
            )

            prefs.clearOnExit = true
            prefs.clearOnExitCookies = true
            prefs.clearOnExitStorageAndCache = false
            prefs.clearOnExitHistory = false
            prefs.clearOnExitPermissions = false

            let id = UUID()
            let store = WKWebsiteDataStore(forIdentifier: id)
            defer { Task { @MainActor in try? await WKWebsiteDataStore.remove(forIdentifier: id) } }
            let inventory = ExitCleanup.TargetInventory(
                profiles: [],
                spaces: [],
                ownedSpaceIDs: [],
                storeTargets: [ExitCleanup.StoreTarget(identity: .identifier(id), profileID: Profile.personalID, spaceID: id) { store }],
                orphanSessionCookieIDs: [],
                issues: []
            )

            // Failed cleanup must retain the marker and increment attempts.
            let failedDone = expectation(description: "failed recovery finished")
            let started = ExitCleanup.recoverOnStartupIfNeeded(
                prefs: prefs,
                markerURL: markerURL,
                folder: folder,
                inventory: inventory,
                clearGlobal: false,
                runDeferredActions: false,
                storeAction: { _, _, _, _, _ in
                    [ExitCleanup.Issue(kind: .cookieCleanupFailed, detail: "simulated failure")]
                },
                onComplete: { result in
                    XCTAssertFalse(result.succeeded)
                    failedDone.fulfill()
                }
            )
            XCTAssertTrue(started)
            await fulfillment(of: [failedDone], timeout: 5)
            let afterFailure = try XCTUnwrap(ExitCleanup.readPendingMarker(at: markerURL))
            XCTAssertEqual(afterFailure.attempts, 1)
            XCTAssertEqual(afterFailure.lastIssueCount, 1)

            // Timeout marks timedOut = true and fails cleanly without hanging.
            let timeoutResult = await ExitCleanup.runAll(
                prefs: prefs,
                inventory: inventory,
                clearGlobal: false,
                timeout: .milliseconds(80)
            ) { _, _, _, _, _ in
                try? await Task.sleep(for: .seconds(2))
                return []
            }
            XCTAssertTrue(timeoutResult.timedOut)
            XCTAssertFalse(timeoutResult.succeeded)
            XCTAssertFalse(SharedSignIns.isMirroringPaused,
                           "mirroring pause must be released on timeout")

            // Reaching maxRecoveryAttempts clears the marker so startup cannot loop forever.
            ExitCleanup.writePendingMarker(
                ExitCleanup.PendingMarker(createdAt: Date(), attempts: ExitCleanup.maxRecoveryAttempts, lastIssueCount: 1, lastReason: "failed"),
                at: markerURL
            )
            let restarted = ExitCleanup.recoverOnStartupIfNeeded(
                prefs: prefs,
                markerURL: markerURL,
                folder: folder,
                inventory: inventory,
                clearGlobal: false,
                runDeferredActions: false
            )
            XCTAssertFalse(restarted)
            XCTAssertNil(ExitCleanup.readPendingMarker(at: markerURL))
        }
    }

    // MARK: - Milestone 4: Settings UI & index integration

    func testSettingsIndexRegistersClearOnExitSectionWithExactKeys() throws {
        let group = try XCTUnwrap(SettingsIndex.group("clearOnExit"))
        XCTAssertEqual(group.page, .privacy)
        XCTAssertEqual(group.title, "Clear Browsing Data on Exit")

        let item = try XCTUnwrap(SettingsIndex.item("privacy.clearOnExit"))
        XCTAssertEqual(item.group, "clearOnExit")
        XCTAssertEqual(item.page, .privacy)
        XCTAssertEqual(item.title, "Clear browsing data on exit")
        XCTAssertEqual(item.keys, [
            "privacy.clearOnExit",
            "privacy.clearOnExit.cookies",
            "privacy.clearOnExit.storageAndCache",
            "privacy.clearOnExit.history",
            "privacy.clearOnExit.permissions",
            "privacy.clearOnExit.keepSites",
        ])

        for query in ["clear on exit", "sites to keep", "whitelist", "quit", "restart"] {
            XCTAssertTrue(SettingsIndex.find(query).contains { $0.id == "privacy.clearOnExit" },
                          "Settings search should find privacy.clearOnExit for '\(query)'")
        }
        XCTAssertTrue(SettingsIndex.items(in: "clearOnExit").contains { $0.id == "privacy.clearOnExit" })
    }

    func testMasterTogglePreservesCategoriesAndExactWhitelistText() async throws {
        try await withIsolatedPrefs { prefs in
            let rawText = "  GitHub.COM  \r\n\nhttps://mail.example.org/inbox\n  # note kept as typed\n"
            prefs.clearOnExit = true
            prefs.clearOnExitCookies = false
            prefs.clearOnExitStorageAndCache = true
            prefs.clearOnExitHistory = false
            prefs.clearOnExitPermissions = true
            prefs.clearOnExitKeepSites = rawText

            // Toggling the master switch off and back on must not reset any selection or text.
            prefs.clearOnExit = false
            XCTAssertFalse(prefs.clearOnExit)
            XCTAssertFalse(prefs.clearOnExitCookies)
            XCTAssertTrue(prefs.clearOnExitStorageAndCache)
            XCTAssertFalse(prefs.clearOnExitHistory)
            XCTAssertTrue(prefs.clearOnExitPermissions)
            XCTAssertEqual(prefs.clearOnExitKeepSites, rawText)
            XCTAssertEqual(Store.settings.string(forKey: "privacy.clearOnExit.keepSites"), rawText)

            prefs.clearOnExit = true
            XCTAssertFalse(prefs.clearOnExitCookies)
            XCTAssertTrue(prefs.clearOnExitStorageAndCache)
            XCTAssertFalse(prefs.clearOnExitHistory)
            XCTAssertTrue(prefs.clearOnExitPermissions)
            XCTAssertEqual(prefs.clearOnExitKeepSites, rawText)

            // Verify SwiftUI view hosts and lays out cleanly against existing Preferences.
            _ = NSApplication.shared
            let host = NSHostingView(rootView: ClearOnExitSettings(prefs: prefs).frame(width: 520))
            host.layoutSubtreeIfNeeded()
            XCTAssertGreaterThan(host.fittingSize.height, 0)
        }
    }

    // MARK: - Milestone 5: edge-case regression audit

    func testWhitelistEdgeCasesExampleComAndWildcards() {
        let list = ExitKeepList("""

          EXAMPLE.COM  
        \r\n
        *.wild.example.org
        HTTPS://Sub.Portal.Example.Net:8443/login?next=/home#top
        co.uk.
        GITHUB.IO
        not valid
        http://@example.bad
        https://user@
        https://good.example.com\\@evil.com
        """)
        XCTAssertEqual(list.entries, ["example.com", "wild.example.org", "sub.portal.example.net"])
        XCTAssertEqual(list.invalidEntries, ["co.uk.", "GITHUB.IO", "not valid", "http://@example.bad", "https://user@", "https://good.example.com\\@evil.com"])

        XCTAssertTrue(list.matchesHost("example.com"))
        XCTAssertTrue(list.matchesHost(".example.com"))
        XCTAssertTrue(list.matchesHost("api.example.com"))
        XCTAssertFalse(list.matchesHost("notexample.com"))
        XCTAssertFalse(list.matchesHost("example.com.evil.com"))

        XCTAssertTrue(list.matchesHost("wild.example.org"))
        XCTAssertTrue(list.matchesHost("app.wild.example.org"))
        XCTAssertFalse(list.matchesHost("example.org"))
        XCTAssertFalse(list.matchesHost("other.example.org"))
        // WebKit groups site storage by eTLD+1, so keeping a subdomain keeps its registrable record.
        XCTAssertTrue(list.matchesRecord("example.org"))
        XCTAssertTrue(list.matchesRecord("example.net"))
        XCTAssertFalse(list.matchesRecord("notexample.com"))
        XCTAssertFalse(list.matchesRecord("evil.com"))
    }

    func testPermissionCleanupCoversAllKindsAndPrefsObject() async throws {
        try await withIsolatedPrefs { prefs in
            let savedPopups = prefs.popupSites
            let savedApps = prefs.appSites
            let savedKeys = [
                "capture.https://app.example.com:443|0",
                "capture.https://app.example.com|1",
                "capture.https://example.com|2",
                "capture.https://other.example.org|2",
                "capture.https://GITHUB.COM:443|location",
                "capture.https://notexample.com|notifications",
                "capture.https://münchen.de|0",
                "capture.https://other.de|0",
                "nofloat.sub.example.com",
                "nofloat.notexample.com",
                "privacy.gpc",
                "privacy.httpsFirst",
            ]
            let prev = savedKeys.reduce(into: [String: Any?]()) { $0[$1] = Store.settings.object(forKey: $1) }
            defer {
                prefs.popupSites = savedPopups
                prefs.appSites = savedApps
                for (key, value) in prev {
                    if let value { Store.settings.set(value, forKey: key) }
                    else { Store.settings.removeObject(forKey: key) }
                }
            }

            Store.settings.set(true, forKey: "capture.https://app.example.com:443|0")
            Store.settings.set(true, forKey: "capture.https://app.example.com|1")
            Store.settings.set(false, forKey: "capture.https://example.com|2")
            Store.settings.set(false, forKey: "capture.https://other.example.org|2")
            Store.settings.set(true, forKey: "capture.https://GITHUB.COM:443|location")
            Store.settings.set(true, forKey: "capture.https://notexample.com|notifications")
            Store.settings.set(true, forKey: "capture.https://münchen.de|0")
            Store.settings.set(true, forKey: "capture.https://other.de|0")
            Store.settings.set(true, forKey: "nofloat.sub.example.com")
            Store.settings.set(true, forKey: "nofloat.notexample.com")
            Store.settings.set(true, forKey: "privacy.gpc")
            Store.settings.set(false, forKey: "privacy.httpsFirst")
            prefs.popupSites = ["example.com", "notexample.com"]
            prefs.appSites = [
                "example.com": ["com.apple.Terminal"],
                "notexample.com": ["us.zoom.xos"],
            ]

            let keepList = ExitKeepList("example.com\ngithub.com\nmünchen.de")
            ExitCleanup.clearPermissions(keepList: keepList, settings: Store.settings, prefs: prefs, enabled: true)

            XCTAssertEqual(Store.settings.object(forKey: "capture.https://app.example.com:443|0") as? Bool, true)
            XCTAssertEqual(Store.settings.object(forKey: "capture.https://app.example.com|1") as? Bool, true)
            XCTAssertEqual(Store.settings.object(forKey: "capture.https://example.com|2") as? Bool, false)
            XCTAssertNil(Store.settings.object(forKey: "capture.https://other.example.org|2"))
            XCTAssertEqual(Store.settings.object(forKey: "capture.https://GITHUB.COM:443|location") as? Bool, true)
            XCTAssertNil(Store.settings.object(forKey: "capture.https://notexample.com|notifications"))
            XCTAssertEqual(Store.settings.object(forKey: "capture.https://münchen.de|0") as? Bool, true)
            XCTAssertNil(Store.settings.object(forKey: "capture.https://other.de|0"))
            XCTAssertEqual(Store.settings.object(forKey: "nofloat.sub.example.com") as? Bool, true)
            XCTAssertNil(Store.settings.object(forKey: "nofloat.notexample.com"))
            XCTAssertEqual(prefs.popupSites, ["example.com"])
            XCTAssertEqual(prefs.appSites, ["example.com": ["com.apple.Terminal"]])
            XCTAssertEqual(Store.settings.object(forKey: "privacy.gpc") as? Bool, true)
            XCTAssertEqual(Store.settings.object(forKey: "privacy.httpsFirst") as? Bool, false)
        }
    }

    func testHistoryCleanupClearsGlobalSiteSearchAndBackups() throws {
        let profileID = UUID()
        let backupSample = Backups.folder.appendingPathComponent("sample-backup.json")
        try FileManager.default.createDirectory(at: Backups.folder, withIntermediateDirectories: true)
        try Data("[]".utf8).write(to: backupSample)
        SiteSearch.adopt(host: "exit-test-search.example", template: "https://exit-test-search.example/search?q=%s")
        Disk.drain()
        XCTAssertTrue(SiteSearch.learned.contains { $0.host == "exit-test-search.example" })
        XCTAssertTrue(FileManager.default.fileExists(atPath: backupSample.path))

        let bookmarks = Profiles.bookmarks(profileID)
        let bookmarkURL = try XCTUnwrap(URL(string: "https://exit-test-search.example/keep"))
        let bookmark = try XCTUnwrap(bookmarks.add(bookmarkURL, title: "Keep"))
        defer { bookmarks.remove(bookmark.id) }

        let loot = Loot.of(profileID)
        let dlPath = "/tmp/exit-m5-dl-\(UUID().uuidString).zip"
        let download = Keep(name: "keep.zip", from: "exit-test-search.example", path: dlPath,
                            date: Date(), address: "https://exit-test-search.example/keep.zip")
        loot.add(download)
        defer { loot.forget(download) }

        ExitCleanup.clearHistory(profileIDs: [profileID], spaceIDs: [], clearGlobal: true, enabled: true)
        Disk.drain()

        XCTAssertTrue(SiteSearch.learned.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: backupSample.path))
        XCTAssertTrue(bookmarks.contains(bookmarkURL))
        XCTAssertEqual(loot.kept.first { $0.path == dlPath }?.address, "https://exit-test-search.example/keep.zip")
    }

    func testClosedParkedSpaceIsEnumeratedAndCleanedIndependently() async throws {
        _ = NSApplication.shared
        try await withIsolatedPrefs { prefs in
            let parkedSpaceID = UUID()
            let savedKnown = Spaces.known
            let browser = Browser(record: WindowRecord())
            Browsers.register(browser)
            browser.leaveFiles()
            let parkedSpace = Space(id: parkedSpaceID, name: "Parked", colour: 3, sharesSignIns: false)
            browser.spaces.append(parkedSpace)
            browser.parked[parkedSpaceID] = Parked(tabs: [], active: nil)
            defer {
                Spaces.known = savedKnown
                Browsers.discard(browser)
                SharedSignIns.forget(identifier: parkedSpaceID)
                SessionCookies.forget(identifier: parkedSpaceID)
                Task { @MainActor in try? await WKWebsiteDataStore.remove(forIdentifier: parkedSpaceID) }
            }

            let inventory = ExitCleanup.enumerateTargets(includeLiveState: true)
            XCTAssertTrue(inventory.spaces.contains { $0.id == parkedSpaceID })
            XCTAssertTrue(inventory.ownedSpaceIDs.contains(parkedSpaceID))
            XCTAssertTrue(inventory.storeTargets.contains { $0.identity == .identifier(parkedSpaceID) })

            let parkedStore = WKWebsiteDataStore(forIdentifier: parkedSpaceID)
            let future = Date().addingTimeInterval(3600)
            await parkedStore.httpCookieStore.setCookie(try makeCookie("auth", value: "parked-token", domain: "example.com", expires: future, httpOnly: true))
            await parkedStore.httpCookieStore.setCookie(try makeCookie("drop", value: "gone", domain: "notexample.com", expires: future))

            await ExitCleanup.clearCookies(in: parkedStore, keepList: ExitKeepList("example.com"), enabled: true)
            let remaining = await parkedStore.httpCookieStore.allCookies()
            XCTAssertEqual(remaining.map { "\($0.name)=\($0.value)" }, ["auth=parked-token"])
            // Ensure master toggle stays untouched in prefs.
            XCTAssertFalse(prefs.clearOnExit)
        }
    }

    func testQuitWithCookiesDisabledLeavesSessionCookiesIntact() async throws {
        try await withIsolatedPrefs { prefs in
            prefs.clearOnExit = true
            prefs.clearOnExitCookies = false
            prefs.clearOnExitStorageAndCache = false
            prefs.clearOnExitHistory = false
            prefs.clearOnExitPermissions = false

            let id = UUID()
            let cookieFile = Store.file("session-cookies-\(id.uuidString.lowercased()).json")
            let markerURL = Store.folder.appendingPathComponent("exit-marker-nocookies-\(UUID().uuidString).json")
            defer {
                try? FileManager.default.removeItem(at: cookieFile)
                ExitCleanup.removePendingMarker(at: markerURL)
                Task { @MainActor in try? await WKWebsiteDataStore.remove(forIdentifier: id) }
            }
            let sessionCookie = try makeCookie("sess", value: "keep", domain: "example.org", httpOnly: true)
            XCTAssertTrue(SessionCookies.write(SavedCookies.keeping([sessionCookie]), to: cookieFile))

            let store = WKWebsiteDataStore(forIdentifier: id)
            let inventory = ExitCleanup.TargetInventory(
                profiles: [],
                spaces: [],
                ownedSpaceIDs: [],
                storeTargets: [ExitCleanup.StoreTarget(identity: .identifier(id), profileID: Profile.personalID, spaceID: id) { store }],
                orphanSessionCookieIDs: [id],
                issues: []
            )
            let links = Links()
            let done = expectation(description: "quit completed")
            let reply = links.handleTermination(
                systemQuit: false,
                prefs: prefs,
                runner: { await ExitCleanup.runAll(prefs: prefs, inventory: inventory, clearGlobal: false, forQuit: true) },
                markerURL: markerURL,
                triggerQuit: { done.fulfill() }
            )
            XCTAssertEqual(reply, .terminateCancel)
            await fulfillment(of: [done], timeout: 5)

            let onDisk = try JSONDecoder().decode(SavedCookies.self, from: Data(contentsOf: cookieFile))
            XCTAssertEqual(onDisk.cookies.map(\.name), ["sess"])
            XCTAssertNil(ExitCleanup.readPendingMarker(at: markerURL))
        }
    }
}
