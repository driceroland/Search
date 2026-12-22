import XCTest
@testable import Search

/// GitHub's pull request inbox as a live folder (GitHubPRs.swift): the
/// address it answers to, the searches it asks, how their answers are read
/// and merged, and where the token is put. Nothing here makes a request.
final class GitHubPRsTests: XCTestCase {
    override class func setUp() {
        super.setUp()
        TestWorld.enter()
    }

    func testTheInboxAddressIsRecognisedAndNothingElseIs() {
        XCTAssertTrue(GitHubPRs.isInbox(URL(string: "https://github.com/pulls/inbox")))
        XCTAssertTrue(GitHubPRs.isInbox(URL(string: "https://GitHub.com/pulls/inbox/")))
        XCTAssertTrue(GitHubPRs.isInbox(URL(string: "https://github.com:443/pulls/inbox")))
        XCTAssertFalse(GitHubPRs.isInbox(URL(string: "http://github.com/pulls/inbox")))
        XCTAssertFalse(GitHubPRs.isInbox(URL(string: "https://github.com/pulls")))
        XCTAssertFalse(GitHubPRs.isInbox(URL(string: "https://github.com/pulls/inbox/closed")))
        XCTAssertFalse(GitHubPRs.isInbox(URL(string: "https://github.com/owner/repo/pulls/inbox")))
        XCTAssertFalse(GitHubPRs.isInbox(URL(string: "https://user@github.com/pulls/inbox")))
        XCTAssertFalse(GitHubPRs.isInbox(URL(string: "https://github.com:8443/pulls/inbox")))
        XCTAssertFalse(GitHubPRs.isInbox(URL(string: "https://api.github.com/pulls/inbox")))
        XCTAssertFalse(GitHubPRs.isInbox(nil))
    }

    func testTheSearchesAreTheInboxAndTheTokenStaysOutOfTheAddress() throws {
        XCTAssertEqual(GitHubPRs.searches.map(\.role), [.review, .assigned, .authored, .involved])
        XCTAssertTrue(GitHubPRs.searches.contains { $0.query == "is:pr is:open review-requested:@me" })
        XCTAssertTrue(GitHubPRs.searches.contains { $0.query == "is:pr is:open assignee:@me" })
        XCTAssertTrue(GitHubPRs.searches.contains { $0.query == "is:pr is:open author:@me" })
        XCTAssertTrue(GitHubPRs.searches.contains { $0.query == "is:pr is:open involves:@me" })
        let url = try XCTUnwrap(GitHubPRs.searchURL(query: GitHubPRs.searches[0].query,
                                                      base: URL(string: "https://api.github.com")!))
        XCTAssertEqual(url.host(), "api.github.com")
        XCTAssertEqual(url.path(), "/search/issues")
        let parts = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
        let items = Dictionary(parts.queryItems?.map { ($0.name, $0.value ?? "") } ?? [], uniquingKeysWith: { a, _ in a })
        XCTAssertEqual(items["q"], "is:pr is:open review-requested:@me")
        XCTAssertEqual(items["sort"], "updated")
        XCTAssertEqual(items["order"], "desc")

        let request = GitHubPRs.request(url: url, token: "ghp_secret")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer ghp_secret")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Accept"), "application/vnd.github+json")
        XCTAssertFalse(url.absoluteString.contains("ghp_secret"))
    }

    func testAnAnswerIsReadForPullRequestLinksOnlyWithItsState() throws {
        let json = """
        {"total_count": 7, "incomplete_results": false, "items": [
          {"title": "Fix &amp; polish", "html_url": "https://github.com/o/r/pull/2", "updated_at": "2026-12-21T10:00:00Z", "state": "open", "draft": false},
          {"title": "Other host", "html_url": "https://example.com/o/r/pull/3", "updated_at": "2026-12-21T12:00:00Z"},
          {"title": "Not a PR", "html_url": "https://github.com/o/r/issues/4", "updated_at": "2026-12-21T12:00:00Z"},
          {"title": "  ", "html_url": "https://github.com/o/r/pull/5", "updated_at": "2026-12-21T09:00:00Z", "draft": true},
          {"title": "Merged", "html_url": "https://github.com/o/r/pull/6", "pull_request": {"merged_at": "2026-12-20T09:00:00Z"}},
          {"title": "Closed", "html_url": "https://github.com/o/r/pull/7", "state": "closed"},
          {"title": "No link", "updated_at": "2026-12-21T12:00:00Z"}
        ]}
        """
        let found = try XCTUnwrap(GitHubPRs.parse(Data(json.utf8), role: .review))
        XCTAssertEqual(found.map(\.link.absoluteString),
                       ["https://github.com/o/r/pull/2", "https://github.com/o/r/pull/5",
                        "https://github.com/o/r/pull/6", "https://github.com/o/r/pull/7"])
        XCTAssertEqual(found.map(\.title), ["Fix & polish", "/o/r/pull/5", "Merged", "Closed"])
        XCTAssertEqual(found.map(\.state), [.open, .draft, .merged, .closed])
        XCTAssertEqual(found.map(\.role), [.review, .review, .review, .review])
        XCTAssertNil(GitHubPRs.parse(Data("not json".utf8), role: .review))
        XCTAssertNil(GitHubPRs.parse(Data("{\"items\": 3}".utf8), role: .review))
    }

    func testTheSearchesAreMergedOnceEachReviewsFirstAndAtMostFifty() {
        let older = GitHubPRs.Found(title: "Older", link: URL(string: "https://github.com/o/r/pull/1")!,
                                    updated: "2026-12-20T10:00:00Z", state: .open, role: .review)
        let shared = GitHubPRs.Found(title: "Shared", link: URL(string: "https://github.com/o/r/pull/2")!,
                                     updated: "2026-12-21T09:00:00Z", state: .draft, role: .review)
        let newer = GitHubPRs.Found(title: "Newer", link: URL(string: "https://github.com/o/r/pull/3")!,
                                    updated: "2026-12-21T11:00:00Z", state: .open, role: .assigned)
        let authored = GitHubPRs.Found(title: "Yours", link: URL(string: "https://github.com/o/r/pull/4")!,
                                       updated: "2026-12-21T12:00:00Z", state: .open, role: .authored)
        let involved = GitHubPRs.Found(title: "Involved", link: URL(string: "https://github.com/o/r/pull/5")!,
                                       updated: "2026-12-21T13:00:00Z", state: .open, role: .involved)
        // Newer attention items don't outrank an older review request; the
        // duplicate keeps its first role (and state).
        let merged = GitHubPRs.merge([[shared, older], [newer, shared, authored], [involved]])
        XCTAssertEqual(merged.map(\.title), ["Shared", "Older", "Newer", "Yours", "Involved"])
        XCTAssertEqual(merged.map(\.role), [.review, .review, .assigned, .authored, .involved])
        XCTAssertEqual(merged.map(\.state), [.draft, .open, .open, .open, .open])
        XCTAssertEqual(merged.map(\.link.absoluteString),
                       ["https://github.com/o/r/pull/2", "https://github.com/o/r/pull/1",
                        "https://github.com/o/r/pull/3", "https://github.com/o/r/pull/4",
                        "https://github.com/o/r/pull/5"])

        let many = (1...20).map {
            GitHubPRs.Found(title: "PR \($0)", link: URL(string: "https://github.com/o/r/pull/\($0)")!,
                            updated: String(format: "2026-12-21T%02d:00:00Z", $0), state: .open, role: .review)
        }
        // Twenty fit: the folder keeps fifty, not an ordinary feed's twelve.
        let twenty = GitHubPRs.merge([many, many])
        XCTAssertEqual(twenty.count, 20)
        XCTAssertEqual(twenty.first?.title, "PR 20")
        let lots = (1...80).map {
            GitHubPRs.Found(title: "PR \($0)", link: URL(string: "https://github.com/o/r/pull/\($0)")!,
                            updated: String(format: "2026-12-21T%02d:00:00Z", $0 % 60), state: .open, role: .review)
        }
        let capped = GitHubPRs.merge([lots])
        XCTAssertEqual(capped.count, GitHubPRs.most)
        XCTAssertEqual(GitHubPRs.most, 50)
        XCTAssertEqual(Set(capped.map(\.title)).count, GitHubPRs.most)
    }

    func testARowKeepsItsStateAndRoleAndOlderRowsStillRead() throws {
        let item = FeedItem(id: UUID(), title: "Fix", link: URL(string: "https://github.com/o/r/pull/2")!,
                            state: .draft, role: .review)
        let round = try JSONDecoder().decode(FeedItem.self, from: JSONEncoder().encode(item))
        XCTAssertEqual(round, item)
        let old = try JSONDecoder().decode(FeedItem.self, from: Data(#"{"id":"\#(item.id.uuidString)","title":"Post","link":"https://x.example/p"}"#.utf8))
        XCTAssertNil(old.state)
        XCTAssertNil(old.role)
    }

    func testTheTokenIsKeptInMemoryForATestRun() {
        defer { GitHubToken.forget() }
        GitHubToken.forget()
        XCTAssertNil(GitHubToken.key())
        XCTAssertNil(GitHubToken.hint())
        guard case .kept = GitHubToken.save("  ghp_example1234  ") else { return XCTFail("not kept") }
        XCTAssertEqual(GitHubToken.key(), "ghp_example1234")
        XCTAssertEqual(GitHubToken.hint(), "••••1234")
        GitHubToken.forget()
        XCTAssertNil(GitHubToken.key())
        guard case .failed = GitHubToken.save("   ") else { return XCTFail("an empty token was kept") }
    }
}
