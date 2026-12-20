import XCTest
@testable import Search

final class MessageCodeTargetTests: XCTestCase {
    func testOnlyAnEnabledActiveOrdinaryHTTPSDocumentHasATarget() {
        let tab = UUID(), other = UUID(), field = UUID().uuidString
        let schemes = [
            "https://example.test/verify",
            "http://example.test",
            "file:///verify",
            "about:blank",
            "data:text/plain,verify",
        ]
        for enabled in [false, true] {
            for privateTab in [false, true] {
                for agent in [false, true] {
                    for active in [tab, other, nil] {
                        for address in schemes {
                            let target = MessageCodeTarget(
                                tab: tab,
                                active: active,
                                document: 1,
                                committed: URL(string: address),
                                field: field,
                                enabled: enabled,
                                privateTab: privateTab,
                                agent: agent
                            )
                            XCTAssertEqual(
                                target != nil,
                                enabled && !privateTab && !agent && active == tab && address.hasPrefix("https:")
                            )
                        }
                    }
                }
            }
        }
    }

    func testHintBelongsToOneTabDocumentAddressAndField() throws {
        let tab = UUID(), field = UUID().uuidString
        let page = URL(string: "https://example.test/verify")!
        func target(_ id: UUID, _ document: UInt64, _ url: URL?, _ box: String?) -> MessageCodeTarget? {
            MessageCodeTarget(
                tab: id,
                active: id,
                document: document,
                committed: url,
                field: box,
                enabled: true,
                privateTab: false,
                agent: false
            )
        }
        let offered = try XCTUnwrap(target(tab, 1, page, field))
        XCTAssertEqual(target(tab, 1, page, field), offered)
        XCTAssertNotEqual(target(UUID(), 1, page, field), offered)
        XCTAssertNotEqual(target(tab, 2, page, field), offered)
        XCTAssertNotEqual(target(tab, 1, page, UUID().uuidString), offered)
        for address in [
            "https://example.test:8443/verify",
            "https://other.example.test/verify",
            "https://example.test/other",
        ] {
            XCTAssertNotEqual(target(tab, 1, URL(string: address), field), offered)
        }
        XCTAssertNil(target(tab, 1, nil, field))
        for invalid in [nil, "", "not-a-field-id"] as [String?] {
            XCTAssertNil(target(tab, 1, page, invalid))
        }
    }
}
