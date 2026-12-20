import XCTest
@testable import Search

/// A site let reach servers on this Mac (LocalServers.swift): which
/// addresses, whose requests, and what CORS asks before one is sent.
@MainActor
final class LocalServersTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    private let studio = URL(string: "https://studio.example.com/thread?x=1")!

    func testOnlyThisMac() {
        XCTAssertEqual(
            LocalServers.target(URL(string: "search-local://127.0.0.1:2024/runs?a=%20b")!)?.absoluteString,
            "http://127.0.0.1:2024/runs?a=%20b"
        )
        XCTAssertEqual(
            LocalServers.target(URL(string: "search-local://[::1]:2024/")!)?.absoluteString,
            "http://[::1]:2024/"
        )
        XCTAssertNotNil(LocalServers.target(URL(string: "search-local://localhost:2024/")!))
        for other in [
            "search-local://example.com/",
            "search-local://192.168.1.1/",
            "search-local://127.0.0.1.example.com/",
            "search-local://app.test/",
            "search-local://me:pw@localhost/",
            "http://localhost/",
            "search-local://0.0.0.0/",
            "search-local://[::ffff:127.0.0.1]/",
            "search-local://2130706433/",
            "search-local://0177.0.0.1/",
            "search-local://0x7f.0.0.1/",
            "search-local://127.1/",
            "search-local://localhost./",
            "search-local://127.0.0.1./",
            "search-local://127.0.0.256/",
            "search-local://localhost.example.com/",
            "search-local://127.0.0.1%2Eexample.com/",
        ] {
            XCTAssertNil(LocalServers.target(URL(string: other)!), other)
        }
    }

    func testOnlyThePagesOwnRequests() {
        XCTAssertTrue(LocalServers.own(origin: "https://studio.example.com", page: studio))
        for origin in [
            "https://ads.example.net",
            "http://studio.example.com",
            "https://studio.example.com:8443",
            "null",
            "",
        ] {
            XCTAssertFalse(LocalServers.own(origin: origin, page: studio), origin)
        }
        XCTAssertFalse(LocalServers.own(origin: nil, page: studio))
        XCTAssertFalse(LocalServers.own(origin: "https://studio.example.com", page: nil))
    }

    private func request(_ method: String, _ headers: [String: String] = [:]) -> URLRequest {
        var request = URLRequest(url: URL(string: "http://127.0.0.1:2024/runs")!)
        request.httpMethod = method
        request.setValue("https://studio.example.com", forHTTPHeaderField: "Origin")
        for (name, value) in headers {
            request.setValue(value, forHTTPHeaderField: name)
        }
        return request
    }

    func testAsksFirstWhereCORSDoes() {
        XCTAssertNil(LocalServers.preflight(for: request("GET", ["Accept": "*/*", "User-Agent": "x"])))
        XCTAssertNil(LocalServers.preflight(for: request("POST", ["Content-Type": "text/plain;charset=UTF-8"])))
        XCTAssertNotNil(LocalServers.preflight(for: request("DELETE")))
        let ask = LocalServers.preflight(for: request("POST", ["Content-Type": "application/json", "X-Auth": "1"]))
        XCTAssertEqual(ask?.httpMethod, "OPTIONS")
        XCTAssertEqual(ask?.value(forHTTPHeaderField: "Access-Control-Request-Method"), "POST")
        XCTAssertEqual(ask?.value(forHTTPHeaderField: "Access-Control-Request-Headers"), "content-type,x-auth")
        XCTAssertNil(ask?.value(forHTTPHeaderField: "X-Auth"), "its value waits for the answer")
    }

    /// Fetch's safelist, values included: a page writing its own Accept,
    /// Cache-Control or Priority beyond what the browser sends asks first.
    func testSafelistedHeadersByValue() {
        XCTAssertNil(LocalServers.preflight(for: request("GET", [
            "Accept": "text/event-stream",
            "Accept-Language": "en-GB,en;q=0.9",
            "Content-Language": "de",
            "Cache-Control": "no-cache",
            "Pragma": "no-cache",
            "Priority": "u=3, i",
        ])))
        XCTAssertNil(LocalServers.preflight(for: request("GET", ["Cache-Control": "max-age=0"])))
        for (name, value) in [
            ("Accept", "text/html(evil)"),
            ("Accept", String(repeating: "a", count: 129)),
            ("Accept-Language", "en/US"),
            ("Content-Language", "de\u{e9}"),
            ("Content-Type", "text/plain; x=\"y\""),
            ("Cache-Control", "max-age=60"),
            ("Pragma", "x"),
            ("Priority", "u=9"),
            ("Range", "bytes=0-1"),
        ] {
            XCTAssertEqual(
                LocalServers.preflight(for: request("GET", [name: value]))?
                    .value(forHTTPHeaderField: "Access-Control-Request-Headers"),
                name.lowercased(),
                "\(name): \(value)"
            )
        }
    }

    func testTheServersAnswer() {
        func agrees(_ request: URLRequest, _ headers: [String: String], status: Int = 200) -> Bool {
            LocalServers.agrees(
                HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: headers)!,
                to: request
            )
        }
        let json = request("POST", ["Content-Type": "application/json"])
        let any = ["Access-Control-Allow-Origin": "*", "Access-Control-Allow-Headers": "*"]
        XCTAssertTrue(agrees(json, any))
        XCTAssertTrue(agrees(
            json,
            [
                "Access-Control-Allow-Origin": "https://studio.example.com",
                "Access-Control-Allow-Headers": "Content-Type",
            ]
        ))
        XCTAssertFalse(agrees(json, any, status: 405))
        XCTAssertFalse(agrees(json, ["Access-Control-Allow-Origin": "*"]))
        XCTAssertFalse(agrees(
            json,
            ["Access-Control-Allow-Origin": "https://other.example", "Access-Control-Allow-Headers": "*"]
        ))
        XCTAssertFalse(agrees(json, [:]))
        XCTAssertFalse(agrees(request("DELETE"), any))
        XCTAssertFalse(agrees(request("GET", ["Authorization": "x"]), any), "* doesn't cover it")
    }

    func testOffUntilTurnedOnAndOnlyInDeveloperMode() throws {
        let suite = "localservers.tests.\(UUID().uuidString)"
        let store = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { store.removePersistentDomain(forName: suite) }
        let mode = DevMode(store: store)
        mode.localOverride = true
        try XCTSkipUnless(LocalServers.possible)

        mode.setReachesLocal(true, for: studio, shy: false)
        XCTAssertFalse(mode.reachesLocal(studio, shy: false), "not out of Developer Mode")
        mode.set(true, for: studio, shy: false)
        XCTAssertTrue(mode.reachesLocal(studio, shy: false))
        XCTAssertTrue(DevMode(store: store).reach.contains("studio.example.com"), "remembered")
        XCTAssertFalse(mode.reachesLocal(studio, shy: true), "a private tab is asked for itself")
        XCTAssertFalse(mode.reachesLocal(URL(string: "http://studio.example.com/"), shy: false))
        XCTAssertFalse(mode.reachesLocal(URL(string: "https://example.com/"), shy: false))

        mode.setReachesLocal(false, for: studio, shy: false)
        XCTAssertFalse(mode.reachesLocal(studio, shy: false))
        XCTAssertNil(store.object(forKey: DevMode.reachKey))

        // Developer Mode off takes it away for good, not only out of sight.
        mode.setReachesLocal(true, for: studio, shy: false)
        mode.set(false, for: studio, shy: false)
        mode.set(true, for: studio, shy: false)
        XCTAssertFalse(mode.reachesLocal(studio, shy: false), "asked for again")
        XCTAssertNil(store.object(forKey: DevMode.reachKey))
    }
}
