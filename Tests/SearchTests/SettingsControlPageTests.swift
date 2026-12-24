import XCTest
@testable import Search

/// A row's switch is drawn by its page's function in Settings.swift
/// (`pageControl`: `tabsControl` for Tabs, `spacesControl` for Spaces, ...).
/// A case put in another page's function is never reached, and the row
/// shows no switch (#2727). Read from the source, as OptInTests reads
/// WhatsNew.swift: no Settings window is made.
@MainActor
final class SettingsControlPageTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testEveryRowsControlIsInItsPagesFunction() throws {
        let source = try String(contentsOfFile: #filePath.replacingOccurrences(
            of: "Tests/SearchTests/SettingsControlPageTests.swift", with: "Sources/Search/Settings.swift"), encoding: .utf8)
        let functions = Self.functions(in: source)
        let route = Self.route(in: source)
        XCTAssertGreaterThan(functions.count, 5, "the page functions were found")
        XCTAssertGreaterThan(route.count, 5, "pageControl's routes were found")
        XCTAssertTrue(functions["tabsControl"]?.contains("tabs.newPlace") == true, "a case read where it is")

        var checked = 0
        for item in SettingsIndex.items {
            let holders = functions.filter { $0.value.contains(item.id) }.map(\.key)
            guard !holders.isEmpty else { continue }  // a row with no control of its own
            let page = "\(item.page)"
            guard let wanted = route[page] else { continue }  // a page drawn whole, as Themes
            checked += 1
            XCTAssertTrue(holders.contains(wanted), "\(item.id) is on \(page), drawn by \(wanted), but its case is in \(holders.sorted())")
        }
        XCTAssertGreaterThan(checked, 100, "rows with a control were checked")
    }

    /// The case ids in each `private func <name>Control(_ id: String)`.
    private static func functions(in source: String) -> [String: Set<String>] {
        let start = try! NSRegularExpression(pattern: #"private func (\w+Control)\(_ id: String\)"#)
        let text = source as NSString
        let starts = start.matches(in: source, range: NSRange(location: 0, length: text.length))
        let caseLine = try! NSRegularExpression(pattern: #"^\s*case ("[\w.]+"(?:,\s*"[\w.]+")*):"#, options: .anchorsMatchLines)
        let id = try! NSRegularExpression(pattern: #""([\w.]+)""#)
        var found: [String: Set<String>] = [:]
        for (n, match) in starts.enumerated() {
            let from = match.range.location
            let to = n + 1 < starts.count ? starts[n + 1].range.location : text.length
            let body = text.substring(with: NSRange(location: from, length: to - from))
            var ids = Set<String>()
            for line in caseLine.matches(in: body, range: NSRange(location: 0, length: (body as NSString).length)) {
                let list = (body as NSString).substring(with: line.range(at: 1))
                for one in id.matches(in: list, range: NSRange(location: 0, length: (list as NSString).length)) {
                    ids.insert((list as NSString).substring(with: one.range(at: 1)))
                }
            }
            found[text.substring(with: match.range(at: 1))] = ids
        }
        return found
    }

    /// Page to function, from pageControl's `case .tabs: tabsControl(item.id)`.
    private static func route(in source: String) -> [String: String] {
        guard let from = source.range(of: "private func pageControl(") else { return [:] }
        let body = source[from.upperBound...].prefix(1500)
        let line = try! NSRegularExpression(pattern: #"case ((?:\.\w+(?:,\s*)?)+): (\w+Control)\(item\.id\)"#)
        let text = String(body) as NSString
        var route: [String: String] = [:]
        for match in line.matches(in: String(body), range: NSRange(location: 0, length: text.length)) {
            let function = text.substring(with: match.range(at: 2))
            for page in text.substring(with: match.range(at: 1)).split(separator: ",") {
                route[page.trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "."))] = function
            }
        }
        return route
    }
}
