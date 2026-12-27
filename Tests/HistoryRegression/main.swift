import Foundation

private struct LegacyVisit: Codable {
    var url: String
    var key: String
    var title: String
    var count: Int
    var last: Date
}

@MainActor
private enum Checks {
    static var failures: [String] = []

    static func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
        guard !condition() else { return }
        failures.append(message)
        fputs("FAIL: \(message)\n", stderr)
    }
}

private func url(_ string: String) -> URL {
    guard let url = URL(string: string) else { fatalError("Invalid test URL: \(string)") }
    return url
}

private func sameRouteIgnoringFragment(_ leftURL: URL, _ rightURL: URL) -> Bool {
    guard let left = URLComponents(url: leftURL, resolvingAgainstBaseURL: false),
          let right = URLComponents(url: rightURL, resolvingAgainstBaseURL: false)
    else { return false }
    return left.scheme?.lowercased() == right.scheme?.lowercased()
        && left.host?.lowercased() == right.host?.lowercased()
        && left.port == right.port
        && left.percentEncodedPath == right.percentEncodedPath
        && left.percentEncodedQuery == right.percentEncodedQuery
}

/// A history read from the current store's file: reading it runs off the
/// main queue, so wait for it to land before looking.
@MainActor
private func loadedHistory() -> History {
    let before = ChangePublisher.sent
    let history = History()
    let deadline = Date().addingTimeInterval(5)
    while ChangePublisher.sent == before, Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
    return history
}

@MainActor
private func traces(_ history: History, host: String) -> [History.Trace] {
    history.everything().filter { $0.url.host()?.lowercased() == host.lowercased() }
}

@MainActor
private func testRecordAndTakeKeepCanonicalIdentityComponents() {
    Store.use("identity")
    let history = History()
    let addresses = [
        "http://identity.example.test:8080/A?Q=One#first",
        "https://identity.example.test:8080/A?Q=One",
        "https://identity.example.test:9090/A?Q=One",
        "https://identity.example.test:8080/a?Q=One",
        "https://identity.example.test:8080/A?q=One",
        "https://identity.example.test:8080/A?Q=one"
    ]

    history.record(url(addresses[0]), title: "HTTP")
    for (index, address) in addresses.dropFirst().enumerated() {
        history.take(
            url(address),
            title: "Imported \(index)",
            count: index + 2,
            last: Date(timeIntervalSince1970: 1_700_000_000 + Double(index))
        )
    }
    // Fragments identify an in-page position, not a separate history entry.
    history.take(
        url("http://identity.example.test:8080/A?Q=One#later"),
        title: "",
        count: 8,
        last: Date(timeIntervalSince1970: 1_700_000_100)
    )

    let pages = traces(history, host: "identity.example.test").filter {
        ["/A", "/a"].contains($0.url.path())
    }
    Checks.expect(pages.count == 6, "record/take should keep scheme, port, path case, and query case distinct")
    Checks.expect(Set(pages.map(\.key)).count == 6, "each canonical page should have a distinct history identity")
    let original = pages.first { $0.url.scheme == "http" && $0.url.port == 8080 }
    Checks.expect(original?.count == 8, "a fragment-only repeat should update the original visit")
    Checks.expect(pages.allSatisfy { !$0.key.contains("#") }, "canonical history identities should omit fragments")

    Store.use("recorded-local-paths")
    let recorded = History()
    for address in [
        "http://localhost:3000/a",
        "http://localhost:4000/a",
        "http://localhost:3000/A",
        "http://localhost:4000/A"
    ] {
        recorded.record(url(address), title: address)
    }
    let localPages = traces(recorded, host: "localhost").filter { $0.url.path() != "/" }
    Checks.expect(localPages.count == 4, "record should preserve localhost port and /A versus /a identity")
    Checks.expect(Set(localPages.map(\.key)).count == 4, "recorded localhost variants should each have a unique identity")
}

@MainActor
private func testRetitleAndForgetUseIndependentIdentities() {
    Store.use("retitle-forget")
    let history = History()
    let insecure = url("http://titles.example.test:8080/A?Q=One")
    let secure = url("https://titles.example.test:8080/A?Q=One")
    history.record(insecure, title: "Insecure title")
    history.record(secure, title: "Secure title")
    history.retitle(insecure, "Retitled HTTP")

    var pages = traces(history, host: "titles.example.test").filter { $0.url.path() == "/A" }
    let httpTrace = pages.first { $0.url.scheme == "http" }
    let httpsTrace = pages.first { $0.url.scheme == "https" }
    Checks.expect(pages.count == 2, "different schemes should remain separately retitleable")
    Checks.expect(httpTrace?.title == "Retitled HTTP", "retitle should change only the matching scheme")
    Checks.expect(httpsTrace?.title == "Secure title", "retitle should leave the other scheme unchanged")

    if let httpTrace { history.forget(httpTrace.key) }
    pages = traces(history, host: "titles.example.test").filter { $0.url.path() == "/A" }
    Checks.expect(pages.count == 1 && pages.first?.url.scheme == "https", "forget should remove only the selected identity")
}

@MainActor
private func testLegacyLoadRebuildsIdentityFromStoredURL() {
    Store.use("legacy-load")
    let now = Date(timeIntervalSince1970: 1_700_000_000)
    let legacy = [
        LegacyVisit(url: "https://legacy.example.test:8080/A?Q=One#first", key: "stale-collision", title: "Upper", count: 2, last: now),
        LegacyVisit(url: "https://legacy.example.test:8080/a?Q=One", key: "stale-collision", title: "Lower", count: 3, last: now.addingTimeInterval(1)),
        LegacyVisit(url: "https://legacy.example.test:8080/A?Q=One#again", key: "old-third-key", title: "Duplicate fragment", count: 7, last: now.addingTimeInterval(2))
    ]
    do {
        try JSONEncoder().encode(legacy).write(to: Store.file("history.json"))
    } catch {
        fatalError("Could not seed legacy fixture: \(error)")
    }

    let history = loadedHistory()
    let pages = traces(history, host: "legacy.example.test").filter { ["/A", "/a"].contains($0.url.path()) }
    let upper = pages.first { $0.url.path() == "/A" }
    let lower = pages.first { $0.url.path() == "/a" }
    Checks.expect(pages.count == 2, "legacy keys should be rebuilt so path case survives loading")
    Checks.expect(upper?.count == 9, "legacy records for the same fragment-free URL should merge their counts")
    Checks.expect(lower?.count == 3, "legacy path-case variant should retain its own count")
    Checks.expect(Set(pages.map(\.key)).count == pages.count && pages.allSatisfy { !$0.key.hasPrefix("stale-") && $0.key != "old-third-key" }, "loaded identities should come from stored URLs, not stale keys")
}

@MainActor
private func testRootCreditsKeepOriginAndDirectRootCountsOnce() {
    Store.use("root-origins")
    let history = History()
    for address in [
        "http://origin.example.test:8080/page",
        "https://origin.example.test:8080/page",
        "https://origin.example.test:9090/page"
    ] {
        history.record(url(address), title: "Page")
    }

    let roots = history.suggestions(for: "ORIGIN.EXAMPLE.TEST", limit: 50).filter {
        $0.url.host()?.lowercased() == "origin.example.test" && $0.url.path() == "/"
    }
    let origins = Set(roots.map { "\($0.url.scheme ?? ""):\($0.url.port ?? 0)" })
    Checks.expect(origins == ["http:8080", "https:8080", "https:9090"], "root credits should preserve the visited scheme and port")
    Checks.expect(traces(history, host: "origin.example.test").count == 3, "synthetic root credits should not add rows to visible history")

    Store.use("direct-root")
    let direct = History()
    direct.record(url("https://home.example.test/"), title: "Home")
    var home = traces(direct, host: "home.example.test").filter { $0.url.path() == "/" }
    Checks.expect(home.count == 1 && home.first?.count == 1, "recording a homepage should credit its root only once")
    direct.record(url("https://home.example.test/deep"), title: "Deep page")
    home = traces(direct, host: "home.example.test").filter { $0.url.path() == "/" }
    Checks.expect(home.count == 1 && home.first?.count == 2 && home.first?.title == "Home", "later deep-page credits should update the titled homepage once")

    Store.use("canonical-root")
    let canonical = History()
    canonical.record(url("HTTPS://Normalize.example.test"), title: "First form")
    canonical.record(url("https://normalize.example.test/"), title: "Slash form")
    let normalizedHome = traces(canonical, host: "normalize.example.test").filter { $0.url.path() == "/" }
    Checks.expect(
        normalizedHome.count == 1 && normalizedHome.first?.count == 2
            && normalizedHome.first?.key == "https://normalize.example.test",
        "scheme and host case plus an empty/root slash should normalize to one homepage identity"
    )
}

@MainActor
private func testSuggestionIdsAndSafeCaseInsensitiveCompletion() {
    Store.use("suggestions")
    let history = History()
    history.record(url("https://suggest.example.test/A?Q=One"), title: "Upper page")
    history.record(url("https://suggest.example.test/a?Q=One"), title: "Lower page")
    history.record(url("https://suggest.example.test/A?q=One"), title: "Query case")

    let options = history.suggestions(for: "SUGGEST.EXAMPLE.TEST", limit: 50)
    Checks.expect(options.contains { $0.url.path() == "/A" }, "suggestion matching should ignore host letter case")
    Checks.expect(Set(options.map(\.id)).count == options.count, "suggestion ids should remain unique across case-sensitive URLs")

    let upper = options.first { $0.url.path() == "/A" && $0.url.query() == "Q=One" }
    if let upper {
        let safe = history.completion(for: "SUGGEST.EXAMPLE.TEST", among: [upper])
        Checks.expect(safe == "/A?Q=One", "completion should match the host case-insensitively")
        let unsafe = history.completion(for: "suggest.example.test/a?Q=", among: [upper])
        Checks.expect(unsafe == nil, "completion must not suggest a suffix that changes a case-sensitive path")
        let partialHostWithPath = history.completion(for: "suggest/A", among: [upper])
        Checks.expect(partialHostWithPath == nil, "completion must not append a host remainder after the user already typed a path")
    } else {
        Checks.expect(false, "upper-case path suggestion should be available for completion checks")
    }

    Store.use("scheme-suggestion-ids")
    let schemeHistory = History()
    schemeHistory.record(url("http://scheme-id.example.test:3000/a?Q=One"), title: "HTTP")
    schemeHistory.record(url("https://scheme-id.example.test:3000/a?Q=One"), title: "HTTPS")
    let schemeOptions = schemeHistory.suggestions(for: "scheme-id.example.test", limit: 50).filter {
        $0.url.host() == "scheme-id.example.test" && $0.url.path() == "/a" && $0.url.query() == "Q=One"
    }
    Checks.expect(Set(schemeOptions.map(\.url.scheme)).count == 2, "scheme-only URL variants should both remain suggestions")
    Checks.expect(Set(schemeOptions.map(\.id)).count == schemeOptions.count, "scheme-only URL variants should have unique suggestion ids")
    for candidate in schemeOptions where candidate.key.count > 2 {
        let typed = String(candidate.key.dropLast())
        guard let ending = schemeHistory.completion(for: typed, among: [candidate]) else {
            Checks.expect(false, "a proper prefix of a scheme-specific suggestion should complete")
            continue
        }
        guard let completed = Address.url(from: typed + ending) else {
            Checks.expect(false, "completed scheme-specific suggestion should parse as an address")
            continue
        }
        Checks.expect(
            sameRouteIgnoringFragment(completed, candidate.url),
            "completing a scheme-specific suggestion should resolve to its canonical origin"
        )
    }

    Store.use("known-suppression")
    let knownHistory = History()
    knownHistory.record(url("https://github.com/"), title: "GitHub home")
    let github = knownHistory.suggestions(for: "github", limit: 50)
    Checks.expect(!github.contains { if case .known = $0.kind { return true }; return false }, "a visited known site should not also appear as a known-site suggestion")
}

/// Lets the coalesced save reach the disk, then reads what it wrote.
@MainActor
private func savedFile() -> String {
    RunLoop.main.run(until: Date().addingTimeInterval(2.5))
    return (try? String(contentsOf: Store.file("history.json"), encoding: .utf8)) ?? ""
}

@MainActor
private func testCredentialsNeverReachTheFile() {
    Store.use("credentials")
    let history = History()
    history.record(url("https://user:secret@cred.example.test/page"), title: "Signed in")
    history.take(url("https://user:secret@cred.example.test/other"), title: "Taken", count: 2, last: Date())
    history.retitle(url("https://user:secret@cred.example.test/page"), "Retitled")
    let pages = traces(history, host: "cred.example.test")
    Checks.expect(pages.count == 2, "a page with a name and password in its address should still be kept")
    Checks.expect(pages.first { $0.url.path() == "/page" }?.title == "Retitled", "retitle should find a page recorded with credentials")
    Checks.expect(pages.allSatisfy { !$0.key.contains("secret") && !$0.url.absoluteString.contains("secret") && !$0.address.contains("secret") },
                  "history identities, URLs and addresses should never hold a password")
    Checks.expect(!savedFile().contains("secret"), "history.json should never hold a password")

    Store.use("legacy-credentials")
    let legacy = [LegacyVisit(url: "https://user:secret@oldcred.example.test/page", key: "oldcred.example.test/page", title: "Old", count: 4, last: Date())]
    do { try JSONEncoder().encode(legacy).write(to: Store.file("history.json")) } catch { fatalError("\(error)") }
    let loaded = loadedHistory()
    Checks.expect(traces(loaded, host: "oldcred.example.test").first?.count == 4, "a legacy page kept with credentials should survive loading")
    // Written again at once, with nothing else visited.
    Checks.expect(!savedFile().contains("secret"), "a password kept by an older version should leave history.json as soon as it is loaded")

    Store.use("huge-counts")
    let huge = [
        LegacyVisit(url: "https://big.example.test/", key: "big.example.test", title: "Big", count: Int.max, last: Date()),
        LegacyVisit(url: "https://big.example.test/#again", key: "big.example.test", title: "Big", count: Int.max, last: Date()),
        LegacyVisit(url: "https://neg.example.test/", key: "neg.example.test", title: "Neg", count: -5, last: Date()),
    ]
    do { try JSONEncoder().encode(huge).write(to: Store.file("history.json")) } catch { fatalError("\(error)") }
    let big = loadedHistory()
    big.record(url("https://big.example.test/"), title: "Big")
    Checks.expect(traces(big, host: "big.example.test").first?.count == History.mostVisits, "counts from a hand-edited file are held, added to without overflowing")
    Checks.expect(traces(big, host: "neg.example.test").first?.count == 0, "a negative count from a hand-edited file becomes none")
}

@MainActor
private func testLegacyCreditsMoveToTheOriginTheirPagesUsed() {
    Store.use("legacy-credits")
    let now = Date(timeIntervalSince1970: 1_700_000_000)
    let legacy = [
        // Pages on www, credited to the bare https host by the old rule.
        LegacyVisit(url: "https://site.example.test/", key: "site.example.test", title: "", count: 5, last: now),
        LegacyVisit(url: "https://www.site.example.test/a", key: "site.example.test/a", title: "A", count: 3, last: now),
        LegacyVisit(url: "https://www.site.example.test/b", key: "site.example.test/b", title: "B", count: 2, last: now),
        // A dev server: credited to https:// without its port.
        LegacyVisit(url: "https://localhost/", key: "localhost", title: "", count: 4, last: now),
        LegacyVisit(url: "http://localhost:3000/app", key: "localhost/app", title: "App", count: 4, last: now),
        // Pages on the bare host itself: the credit is already right.
        LegacyVisit(url: "https://bare.example.test/", key: "bare.example.test", title: "", count: 6, last: now),
        LegacyVisit(url: "https://bare.example.test/x", key: "bare.example.test/x", title: "X", count: 6, last: now),
        // A titled front door is a real visit, never moved.
        LegacyVisit(url: "https://titled.example.test/", key: "titled.example.test", title: "Titled", count: 2, last: now),
        LegacyVisit(url: "https://www.titled.example.test/x", key: "titled.example.test/x", title: "X", count: 2, last: now),
    ]
    do { try JSONEncoder().encode(legacy).write(to: Store.file("history.json")) } catch { fatalError("\(error)") }
    let history = loadedHistory()

    let site = history.suggestions(for: "site.example", limit: 50).filter { $0.url.path() == "/" }
    Checks.expect(site.count == 1 && site.first?.url.host() == "www.site.example.test", "a legacy credit should move to the www its pages were on")
    history.record(url("https://www.site.example.test/c"), title: "C")
    let after = history.suggestions(for: "site.example", limit: 50).filter { $0.url.path() == "/" }
    Checks.expect(after.count == 1 && after.first.map { history.completion(for: "site.ex", among: [$0]) } == "ample.test",
                  "new visits should credit the same front door, which still completes without its www")

    let local = history.suggestions(for: "localhost", limit: 50).filter { $0.url.path() == "/" }
    Checks.expect(local.count == 1 && local.first?.url.absoluteString == "http://localhost:3000/", "a legacy credit should move to the scheme and port its pages used")
    let bare = history.suggestions(for: "bare.example", limit: 50).filter { $0.url.path() == "/" }
    Checks.expect(bare.count == 1 && bare.first?.url.host() == "bare.example.test", "a legacy credit on its pages' own origin should stay")
    let titled = history.suggestions(for: "titled.example", limit: 50).filter { $0.url.path() == "/" }
    Checks.expect(titled.count == 1 && titled.first?.url.host() == "titled.example.test", "a titled front door should never move")
}

@MainActor
private func testCompletionFinishesWWWSitesWithoutTheirWWW() {
    Store.use("www-completion")
    let history = History()
    history.record(url("https://www.apple-test.example/iPhone"), title: "iPhone")
    let options = history.suggestions(for: "apple-t", limit: 3)
    Checks.expect(history.completion(for: "apple-t", among: options) == "est.example", "a www site should complete from its name, as before")
    Checks.expect(history.completion(for: "www.apple-t", among: options) == "est.example", "typing the www should still complete")
    let page = options.filter { $0.url.path() == "/iPhone" }
    Checks.expect(history.completion(for: "apple-test.example/iP", among: page) == "hone", "a www page should complete without its www")
    Checks.expect(history.completion(for: "apple-test.example/ip", among: page) == nil, "completion without the www must still keep the path's case")
    history.record(url("http://www.plain-test.example/"), title: "Plain")
    let plain = history.suggestions(for: "plain-t", limit: 3)
    Checks.expect(history.completion(for: "plain-t", among: plain) == nil, "dropping the www must not turn an http page into https")
}

@MainActor
private func testOneLetterCompletesOnlyTheTopVisitedSite() {
    Store.use("one-letter")
    let history = History()
    for _ in 0..<5 { history.record(url("https://x.com/"), title: "X") }
    history.record(url("https://x.com/home"), title: "Home")
    let options = history.suggestions(for: "x", limit: 3)
    Checks.expect(options.first?.key == "x.com", "x.com should be the top row for x, got \(options.map(\.key))")
    Checks.expect(history.completion(for: "x", among: options) == ".com", "one letter should finish the top visited site (#696)")
    Checks.expect(history.completion(for: "X", among: options) == ".com", "one letter should finish whatever its case")
    let room = options.filter { $0.url.path() == "/home" }
    Checks.expect(history.completion(for: "x", among: room) == nil, "one letter must not finish a page inside a site")
    let known = history.suggestions(for: "q", limit: 3)
    Checks.expect(history.completion(for: "q", among: known) == nil, "one letter must not finish a name the app merely knows")
    history.record(url("https://netflix-test.example/"), title: "N")
    let inside = history.suggestions(for: "e", limit: 3).filter { $0.key.hasPrefix("netflix") }
    Checks.expect(history.completion(for: "e", among: inside) == nil, "a letter inside a name still finishes nothing")
    if let top = options.first {
        let lower = [Suggestion(key: "q-test.example", title: "", url: url("https://q-test.example/"), kind: .known), top]
        Checks.expect(history.completion(for: "x", among: lower) == nil, "one letter finishes only the top row")
    }
    Checks.expect(history.completion(for: "x.", among: options) == "com", "two letters still complete as before")
}

@MainActor
private func testTitlesPathsAndSlipsFillWhatTheAddressLeaves() {
    Store.use("loose")
    let history = History()
    history.record(url("https://news.example-test.org/"), title: "Hacker Daily")
    history.record(url("https://docs.example-test.org/guide/concurrency"), title: "Swift Guide")
    for _ in 0..<3 { history.record(url("https://hackerspace.example/"), title: "Space") }

    let byTitle = history.suggestions(for: "daily", limit: 5)
    Checks.expect(byTitle.contains { $0.url.host() == "news.example-test.org" }, "a word of the title should find its page, got \(byTitle.map(\.key))")
    let byPath = history.suggestions(for: "concurrency", limit: 5)
    Checks.expect(byPath.contains { $0.url.path() == "/guide/concurrency" }, "a word of the path should find its page, got \(byPath.map(\.key))")
    let bySlip = history.suggestions(for: "concurency", limit: 5)
    Checks.expect(bySlip.contains { $0.url.path() == "/guide/concurrency" }, "a word with a slip should still find it, got \(bySlip.map(\.key))")
    let words = history.suggestions(for: "guide swift", limit: 5)
    Checks.expect(words.contains { $0.url.path() == "/guide/concurrency" }, "every word, in any order, got \(words.map(\.key))")
    Checks.expect(history.suggestions(for: "guide kotlin", limit: 5).allSatisfy { $0.url.path() != "/guide/concurrency" }, "a word found nowhere finds nothing")

    // The address as typed always comes first, whatever the title says.
    let hacker = history.suggestions(for: "hacker", limit: 5)
    Checks.expect(hacker.first?.url.host() == "hackerspace.example", "the address as typed should lead, got \(hacker.map(\.key))")
    Checks.expect(hacker.contains { $0.url.host() == "news.example-test.org" }, "the title's match should still be offered under it")
    Checks.expect(history.completion(for: "daily", among: byTitle) == nil, "a title's match has no ending to finish")

    Checks.expect(history.suggestions(for: "da", limit: 5).allSatisfy { !$0.title.contains("Daily") }, "two letters match no title")
    Checks.expect(history.suggestions(for: "dai", limit: 5).contains { $0.title.contains("Daily") }, "three letters do")

    // score = fit × log(2 + popularity)
    Store.use("score-slip")
    let slip = History()
    slip.record(url("https://wiki.example/notes"), title: "Pipline notes")
    for _ in 0..<40 { slip.record(url("https://git.example/team/api/-/pipelines"), title: "Pipelines") }
    let often = slip.suggestions(for: "pipline", limit: 5).map(\.key)
    Checks.expect(often.first == "git.example/team/api/-/pipelines", "a page used daily, with a slip, should beat one seen once, got \(often)")

    Store.use("score-tie")
    let tie = History()
    tie.record(url("https://git.example/team/api/-/pipelines"), title: "")
    tie.record(url("https://wiki.example/notes"), title: "Pipline")
    let even = tie.suggestions(for: "pipline", limit: 5).map(\.key)
    Checks.expect(even.first == "wiki.example/notes", "as often visited, the match as typed should lead, got \(even)")

    Store.use("score-many")
    let many = History()
    for _ in 0..<50 { many.record(url("https://git.example/old/api"), title: "") }
    for _ in 0..<500 { many.record(url("https://git.example/team/api"), title: "") }
    let more = many.suggestions(for: "api", limit: 5).map(\.key)
    Checks.expect(more.first == "git.example/team/api", "500 visits should lead 50, got \(more)")

    // A page counts the visits to every page under it.
    Store.use("score-under")
    let under = History()
    for _ in 0..<5 { under.record(url("https://git.example/team/api"), title: "team / api") }
    for _ in 0..<40 { under.record(url("https://git.example/team/api/-/merge_requests/1"), title: "Fix api") }
    for _ in 0..<20 { under.record(url("https://git.example/team/api/-/pipelines/2"), title: "Pipeline · api") }
    under.record(url("https://git.example/team/api-old/-/merge_requests/9"), title: "Old api")
    for _ in 0..<5 { under.record(url("https://rapid.example/"), title: "Rapid") }
    let repo = under.suggestions(for: "api", limit: 3).map(\.key)
    Checks.expect(repo.first == "git.example/team/api", "a repository should lead its merge requests, got \(repo)")
    Checks.expect(repo.dropFirst().first == "git.example/team/api/-/merge_requests/1", "then the busiest page under it, got \(repo)")

    // As often visited, the fit decides.
    Store.use("score-fit")
    let fits = History()
    for page in ["https://api.example/", "https://dev-api.example/", "https://git.example/team/api", "https://rapid.example/"] {
        fits.record(url(page), title: "")
    }
    let fit = fits.suggestions(for: "api", limit: 5).map(\.key)
    Checks.expect(fit.prefix(2).map { $0.hasPrefix("api.") || $0.hasPrefix("dev-api.") } == [true, true] && fit.first?.hasPrefix("api.") == true, "the start of the address, then of a word of the name, got \(fit)")
    Checks.expect(fit.firstIndex(of: "git.example/team/api") ?? 9 < fit.firstIndex { $0.hasPrefix("rapid") } ?? 9, "a word of the path before a word it is hidden in, got \(fit)")

    // A name the app knows, typed with a slip, while nothing visited is near.
    Store.use("loose-known")
    let github = History().suggestions(for: "githb", limit: 5)
    Checks.expect(github.contains { $0.key == "github.com" }, "a known site with a slip should be offered, got \(github.map(\.key))")
}

@MainActor
private func testTrailingSlashIsOnePage() {
    Store.use("trailing-slash")
    let history = History()
    for _ in 0..<7 { history.record(url("https://slash.example.test/team/api"), title: "api") }
    for _ in 0..<6 { history.record(url("https://slash.example.test/team/api/"), title: "api") }
    let pages = traces(history, host: "slash.example.test").filter { $0.url.path() != "/" }
    Checks.expect(pages.count == 1 && pages.first?.count == 13, "a path with and without its trailing slash should be one entry, got \(pages.map(\.key))")
    Checks.expect(pages.first?.key == "https://slash.example.test/team/api", "the identity should leave the trailing slash out")
    Checks.expect(pages.first?.url.absoluteString == "https://slash.example.test/team/api/", "the page should keep the address last visited")
    let rows = history.suggestions(for: "api", limit: 10).filter { $0.url.host() == "slash.example.test" && $0.url.path() != "/" }
    Checks.expect(rows.count == 1, "one page should be one suggestion row, got \(rows.map(\.key))")
    Checks.expect(History.identity(for: url("https://slash.example.test/")) == History.identity(for: url("https://slash.example.test")),
                  "the home page with and without its slash is one page")
    history.record(url("https://slash.example.test/team/api?tab=1"), title: "")
    history.record(url("https://slash.example.test/team/api/?tab=1"), title: "")
    Checks.expect(traces(history, host: "slash.example.test").filter { $0.url.query() == "tab=1" }.count == 1, "the slash before a query is dropped too")

    Store.use("legacy-trailing-slash")
    let now = Date(timeIntervalSince1970: 1_700_000_000)
    let legacy = [
        LegacyVisit(url: "https://oldslash.example.test/team/api", key: "https://oldslash.example.test/team/api", title: "Repo", count: 7, last: now),
        LegacyVisit(url: "https://oldslash.example.test/team/api/", key: "https://oldslash.example.test/team/api/", title: "", count: 6, last: now.addingTimeInterval(1)),
    ]
    do { try JSONEncoder().encode(legacy).write(to: Store.file("history.json")) } catch { fatalError("\(error)") }
    let loaded = traces(loadedHistory(), host: "oldslash.example.test").filter { $0.url.path() != "/" }
    Checks.expect(loaded.count == 1 && loaded.first?.count == 13 && loaded.first?.title == "Repo",
                  "an older file with both spellings should merge them on load, got \(loaded.map { ($0.key, $0.count) })")
}

/// A title that keeps changing — an inbox counting its mail — waits for the
/// next write instead of making one; the first title a page lands with doesn't.
@MainActor
private func testTitleChurnWaitsForTheNextWrite() {
    Store.use("title-churn")
    let file = Store.file("history.json")
    let history = History()
    let inbox = url("https://mail.example.test/inbox")
    history.record(inbox, title: "")
    _ = savedFile()
    try? FileManager.default.removeItem(at: file)

    history.retitle(inbox, "(1) Inbox")
    Checks.expect(savedFile().contains("(1) Inbox"), "a page's first title should be written")
    try? FileManager.default.removeItem(at: file)

    history.retitle(inbox, "(2) Inbox")
    history.retitle(inbox, "(3) Inbox")
    Checks.expect(savedFile().isEmpty, "a title changing again should not rewrite the file")

    history.flush()
    let quit = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
    Checks.expect(quit.contains("(3) Inbox"), "quitting should write the latest title")
}

@MainActor
private func testEverythingMatchesTitleOrAddress() {
    Store.use("everything-matching")
    let history = History()
    let page = url("https://docs.example.test/q3")
    history.record(page, title: "Weekly Report")
    history.record(url("https://travel.example.test/trip"), title: "Straße nach İstanbul")
    func titles(_ typed: String) -> [String] { history.everything(matching: typed).map(\.title) }

    Checks.expect(titles("REPORT") == ["Weekly Report"], "a title should match whatever its case, got \(titles("REPORT"))")
    Checks.expect(titles("docs.example") == ["Weekly Report"], "the address should match, got \(titles("docs.example"))")
    Checks.expect(titles("report docs").isEmpty, "the end of a title and the start of its address are not one match")
    Checks.expect(titles("İstanbul").count == 1 && titles("straße").count == 1, "a title that lowercases to other bytes should match")

    history.retitle(page, "Monthly Summary")
    Checks.expect(titles("summary") == ["Monthly Summary"] && titles("weekly").isEmpty, "a new title should replace the old one")
}

@MainActor
private func testTraceAtAnAddressAndForgettingABatch() {
    Store.use("trace-at")
    let history = loadedHistory()
    history.record(url("https://docs.example.test/q3#notes"), title: "Report")
    let stored = history.everything().first { $0.title == "Report" }?.url.absoluteString ?? ""
    Checks.expect(history.trace(at: stored)?.title == "Report", "the address as kept should find its page")
    Checks.expect(history.trace(at: "https://DOCS.example.test/q3") == nil, "another spelling of it should not, as before")
    Checks.expect(history.trace(at: "https://docs.example.test/") == nil, "a front door with no title is not listed, so not found")
    Checks.expect(history.trace(at: "https://other.example.test/") == nil, "a page never visited is not found")

    func filled(_ name: String) -> History {
        Store.use(name)
        // Read first: a page forgotten while the file is still being read
        // leaves its front door for the read to settle.
        let made = loadedHistory()
        made.record(url("https://site.example.test/a"), title: "A")
        made.record(url("https://site.example.test/b"), title: "B")
        made.record(url("https://kept.example.test/c"), title: "C")
        return made
    }
    let doomed: Set<String> = ["https://site.example.test/a", "https://site.example.test/b"]
    let oneByOne = filled("forget-one-by-one"), batch = filled("forget-batch")
    for key in doomed { oneByOne.forget(key) }
    batch.forget(keys: doomed)
    let left = { (h: History) in h.suggestions(for: "site", limit: 5).map(\.key) + h.everything().map(\.key) }
    Checks.expect(left(oneByOne) == left(batch), "a batch should leave what one by one leaves, got \(left(batch)) and \(left(oneByOne))")
    Checks.expect(!batch.suggestions(for: "site", limit: 5).contains { $0.kind == .visited }, "the front door those pages credited should go with them")
}

/// chrome.history.deleteUrl and deleteRange: nothing they name stays, listed or not.
@MainActor
private func testForgettingWhatTheListLeavesOut() {
    let asked = ["https://a.example.test/x?q=a|b", "https://a.example.test/[x]", "https://a.example.test/100%", "https://m\u{fc}nchen.example.test/a#x",
                 "https://A.example.test:443/b/", "https://a.example.test/c#one"]
    Store.use("forget-at")
    let history = loadedHistory()
    for address in asked { history.record(url(address), title: "Page") }
    for trace in history.everything() {
        Checks.expect(history.trace(at: trace.url.absoluteString) == trace, "a page should be found at the address it is listed at: \(trace.url)")
    }
    for trace in history.everything() { history.forget(at: trace.url.absoluteString) }
    Checks.expect(history.everything().isEmpty, "every listed address should be forgotten, left \(history.everything().map(\.key))")
    Checks.expect(history.suggestions(for: "example.test", limit: 9).allSatisfy { $0.kind != .visited }, "and their front doors with them")

    history.record(url("https://site.example.test/p#one"), title: "P")
    history.forget(at: "https://site.example.test/p#two")
    Checks.expect(history.everything().isEmpty, "a page is kept once for every section, so any of them forgets it")

    // A front door visited, forgotten before its title came.
    history.record(url("https://door.example.test/"), title: "")
    history.forget(at: "https://door.example.test/")
    Checks.expect(history.suggestions(for: "door", limit: 5).allSatisfy { $0.kind != .visited }, "a hidden front door should go by its address")

    let then = Date(timeIntervalSinceNow: -7200), before = Date(timeIntervalSinceNow: -90_000)
    history.record(url("https://old.example.test/kept"), title: "Kept", at: before)
    history.record(url("https://door.example.test/"), title: "", at: then)
    history.record(url("https://range.example.test/p"), title: "P", at: then)
    history.forget(from: then.addingTimeInterval(-60), to: then.addingTimeInterval(60))
    Checks.expect(history.everything().map(\.title) == ["Kept"], "a range should leave only what is outside it")
    for gone in ["door", "range"] {
        Checks.expect(history.suggestions(for: gone, limit: 5).allSatisfy { $0.kind != .visited }, "\(gone) should not be offered after its range went")
    }
    Checks.expect(history.suggestions(for: "old", limit: 5).contains { $0.kind == .visited }, "a page outside the range stays offered")
}

@main
private struct HistoryRegression {
    @MainActor
    static func main() {
        testRecordAndTakeKeepCanonicalIdentityComponents()
        testOneLetterCompletesOnlyTheTopVisitedSite()
        testRetitleAndForgetUseIndependentIdentities()
        testLegacyLoadRebuildsIdentityFromStoredURL()
        testRootCreditsKeepOriginAndDirectRootCountsOnce()
        testSuggestionIdsAndSafeCaseInsensitiveCompletion()
        testCredentialsNeverReachTheFile()
        testLegacyCreditsMoveToTheOriginTheirPagesUsed()
        testCompletionFinishesWWWSitesWithoutTheirWWW()
        testTitlesPathsAndSlipsFillWhatTheAddressLeaves()
        testTitleChurnWaitsForTheNextWrite()
        testTrailingSlashIsOnePage()
        testEverythingMatchesTitleOrAddress()
        testTraceAtAnAddressAndForgettingABatch()
        testForgettingWhatTheListLeavesOut()

        guard Checks.failures.isEmpty else {
            fputs("\(Checks.failures.count) History regression assertion(s) failed.\n", stderr)
            exit(1)
        }
        print("History URL identity regressions passed.")
    }
}
