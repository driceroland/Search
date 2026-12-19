import AppKit
import WebKit
import XCTest
@testable import Search

@MainActor
final class SmartZoomTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    private let tap = CGPoint(x: 300, y: 160)

    private func withPage(zoom: CGFloat = 1, _ check: (PageView) async throws -> Void) async throws {
        _ = NSApplication.shared
        let motion = (Motion.instant, Motion.testReduceMotion)
        Motion.instant = false
        Motion.testReduceMotion = false
        defer { (Motion.instant, Motion.testReduceMotion) = motion }

        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let page = PageView(frame: CGRect(x: 0, y: 0, width: 1000, height: 640), configuration: config)
        page.allowsMagnification = true
        PageRoom.shared.made().contentView?.addSubview(page)
        defer { page.removeFromSuperview() }
        page.pageZoom = zoom
        // With the two 12px margins the column fits at exactly 2×.
        page.loadHTMLString("""
        <!doctype html><style>body{margin:0} main{margin-left:162px;width:476px;height:4000px;background:teal}</style>
        <main></main><script>scrollTo(0, 1000)</script>
        """, baseURL: nil)
        for _ in 0..<200 {
            if (try? await page.evaluateJavaScript("scrollY") as? Int) == 1000 {
                try await check(page)
                return
            }
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTFail("The test column did not load")
    }

    private func animation(_ page: PageView) -> CABasicAnimation? {
        page.layer?.sublayers?.compactMap { $0.animation(forKey: "smartZoom") as? CABasicAnimation }.first
    }

    private func move(_ page: PageView, from: CGRect, to: CGRect) async throws {
        page.smartZoom(at: tap)
        for _ in 0..<200 {
            if let move = animation(page) {
                XCTAssertEqual(move.keyPath, "contentsRect")
                XCTAssertEqual((move.fromValue as? NSValue)?.rectValue, from)
                XCTAssertEqual((move.toValue as? NSValue)?.rectValue, to)
                XCTAssertGreaterThan(move.duration, 0)
                return
            }
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTFail("No smart zoom animation")
    }

    func testTheSameColumnInBothDirections() async throws {
        try await withPage { page in
            let full = CGRect(x: 0, y: 0, width: 1, height: 1)
            let column = CGRect(x: 0.15, y: 0.125, width: 0.5, height: 0.5)
            try await move(page, from: full, to: column)
            XCTAssertEqual(page.magnification, 2)
            let inward = try await page.evaluateJavaScript("[scrollX, scrollY]") as? [Int]
            XCTAssertEqual(inward, [150, 1080])

            // Tap again before the first animation has settled.
            try await move(page, from: column, to: full)
            XCTAssertEqual(page.magnification, 1)
            let outward = try await page.evaluateJavaScript("[scrollX, scrollY]") as? [Int]
            XCTAssertEqual(outward, [0, 1000])
            try await Task.sleep(for: .milliseconds(350))
            XCTAssertNil(animation(page))
        }
    }

    func testPageZoomAndTakingThePageOutOfItsWindow() async throws {
        try await withPage(zoom: 1.25) { page in
            try await move(
                page,
                from: CGRect(x: 0, y: 0, width: 1, height: 1),
                to: CGRect(x: 0.1875, y: 0.09375, width: 0.625, height: 0.625)
            )
            XCTAssertEqual(page.magnification, 1.6, accuracy: 0.001)
            XCTAssertEqual(page.pageZoom, 1.25)
            page.removeFromSuperview()
            XCTAssertNil(animation(page))
        }
    }

    func testBothMotionSettingsSkipTheAnimation() async throws {
        try await withPage { page in
            for scale in [CGFloat(2), 1] {
                Motion.instant = scale == 2
                Motion.testReduceMotion = !Motion.instant
                page.smartZoom(at: tap)
                for _ in 0..<200 where page.magnification != scale {
                    try await Task.sleep(for: .milliseconds(10))
                }
                XCTAssertEqual(page.magnification, scale)
                let y = try await page.evaluateJavaScript("scrollY") as? Int
                XCTAssertEqual(y, scale == 2 ? 1080 : 1000)
                XCTAssertNil(animation(page))
            }
        }
    }
}
