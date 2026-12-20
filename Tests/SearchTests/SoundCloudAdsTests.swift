import WebKit
import XCTest
@testable import Search

/// SoundCloud's rules (idea 1669): matched as WebKit would match their
/// filters, and compiled. No page, no network.
@MainActor
final class SoundCloudAdsTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    private func blocks(_ rule: [String: Any]) -> Bool {
        (rule["action"] as? [String: Any])?["type"] as? String == "block"
    }

    private func trigger(_ rule: [String: Any]) -> [String: Any] {
        rule["trigger"] as? [String: Any] ?? [:]
    }

    private func matches(_ filter: String, _ url: String) throws -> Bool {
        try NSRegularExpression(pattern: filter).firstMatch(in: url, range: NSRange(url.startIndex..., in: url)) != nil
    }

    func testAudioAdsAreBlockedEverywhereAndNothingElseOfTheAPI() throws {
        let rule = try XCTUnwrap(SoundCloudAds.rules.first { blocks($0) && trigger($0)["if-domain"] == nil })
        let filter = try XCTUnwrap(trigger(rule)["url-filter"] as? String)
        for url in [
            "https://api-v2.soundcloud.com/audio-ads?client_id=x&track_urn=soundcloud%3Atracks%3A1",
            "https://api-v2.soundcloud.com/audio-ads",
        ] {
            XCTAssertTrue(try matches(filter, url), url)
        }
        for url in [
            "https://api-v2.soundcloud.com/tracks/123/streams?client_id=x",
            "https://api-v2.soundcloud.com/media/soundcloud:tracks:1/abc/stream/hls",
            "https://cf-hls-media.sndcdn.com/media/0/30000/abc.m4s",
            "https://api-v2.soundcloud.com/stream?promoted_playlist=true",
            "https://api-v2.soundcloud.com/me/play-history",
            "https://api-v2.soundcloud.com/search?q=audio-ads",
            "https://example.com/audio-ads",
            "https://api-v2.soundcloud.com.evil.test/audio-ads",
            "https://api.soundcloud.com/audio-ads",
        ] {
            XCTAssertFalse(try matches(filter, url), url)
        }
    }

    func testAdsWizzAndBannerBoxesOnlyOnSoundCloud() throws {
        let scoped = SoundCloudAds.rules.filter { trigger($0)["if-domain"] != nil }
        XCTAssertEqual(scoped.count, 3)
        for rule in scoped {
            XCTAssertEqual(trigger(rule)["if-domain"] as? [String], ["*soundcloud.com"])
        }
        let filters = scoped.filter(blocks).compactMap { trigger($0)["url-filter"] as? String }
        func blocked(_ url: String) throws -> Bool {
            try filters.contains { try matches($0, url) }
        }
        for url in [
            "https://synchrobox.adswizz.com/register2.php",
            "https://cdn.adswizz.com/adswizz/js/SynchroClient2.js",
            "https://htlbid.com/v3/soundcloud.com/htlbid.js",
        ] {
            XCTAssertTrue(try blocked(url), url)
        }
        for url in [
            "https://notadswizz.com/x",
            "https://a-v2.sndcdn.com/assets/0-f09975a1.js",
            "https://api-v2.soundcloud.com/tracks/1/streams",
        ] {
            XCTAssertFalse(try blocked(url), url)
        }
        let hiding = try XCTUnwrap(scoped.first { !blocks($0) })
        XCTAssertEqual((hiding["action"] as? [String: Any])?["selector"] as? String, ".bannerAd")
    }

    func testRulesCompileInWebKit() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("scads-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = try XCTUnwrap(WKContentRuleListStore(url: folder))
        let data = try JSONSerialization.data(withJSONObject: SoundCloudAds.rules)
        let json = try XCTUnwrap(String(data: data, encoding: .utf8))
        let list = try await store.compileContentRuleList(forIdentifier: "fixture", encodedContentRuleList: json)
        XCTAssertNotNil(list)
    }
}
