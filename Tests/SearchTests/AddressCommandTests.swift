import AppKit
import XCTest
@testable import Search

final class FuzzyTests: XCTestCase {
    private func nearly(_ typed: String, _ text: String) -> Bool {
        Fuzzy.nearly(Array(typed.utf8), in: text.lowercased())
    }

    func testTypoLimitsAndSwapsCountLettersAcrossScripts() {
        XCTAssertFalse(nearly("서울", "서운"))
        XCTAssertFalse(nearly("한글날", "한글달"))
        XCTAssertTrue(nearly("대한민국", "대한국민"))
        XCTAssertTrue(nearly("기차시간", "예매・기차간시"))
        XCTAssertTrue(nearly("안녕하세요", "녕안하세요"))
        XCTAssertTrue(nearly("カタカナ", "カカタナ"))
        XCTAssertTrue(nearly("café", "cafe"))
        XCTAssertTrue(nearly("café".decomposedStringWithCanonicalMapping, "cafe"))
        XCTAssertFalse(nearly("대한민국", "대한사회"))
    }

    func testTypoAcrossTitleAndAddressKeepsWordBoundaries() {
        let address = "https://example.org/notes/1234"
        XCTAssertTrue(nearly("대한국민", "대한민국 기사 " + address))
        XCTAssertTrue(nearly("대한국민", address + " " + "한대국민".decomposedStringWithCanonicalMapping))
        XCTAssertFalse(nearly("대한국민", address + " x대한민국"))
        XCTAssertTrue(nearly("école", "archive e\u{301}cloe " + address))
        XCTAssertTrue(nearly("a한글날", address + " a한날글"))
        XCTAssertTrue(nearly("여행ab", "여행ba " + address))
        let query = ["대한국민", "notes"].map { Fuzzy.Word(Array($0.utf8)) }
        XCTAssertEqual(Fuzzy.match(query, in: "대한국민 " + address), 1)
        XCTAssertEqual(Fuzzy.match(query, in: "대한민국 " + address), 0)
        XCTAssertNil(Fuzzy.match(query, in: "대한민국 기사"))
    }

    func testTypoMatchingIgnoresHowAccentsAreSpelled() {
        let address = "https://example.org/notes/1234"
        // Typed decomposed, page precomposed, and the other way round.
        XCTAssertTrue(nearly("e\u{301}cole", "archive écloe " + address))
        XCTAssertTrue(nearly("école", address + " e\u{301}colr"))
        XCTAssertTrue(nearly("n\u{303}andu\u{301}", "ñadnú " + address))
        XCTAssertTrue(nearly("bäcker", address + " ba\u{308}ckr"))
        // A different accent is a different letter, not a match.
        XCTAssertFalse(nearly("école", address + " ècolx"))
        // Japanese and Chinese words, with the address after or before.
        XCTAssertTrue(nearly("日本語です", "日語本です " + address))
        XCTAssertTrue(nearly("かがやく", address + " か\u{3099}かやく".precomposedStringWithCanonicalMapping))
        XCTAssertTrue(nearly("かがやく", address + " かか\u{3099}やく"))
        XCTAssertFalse(nearly("日本語です", address + " 中本語です"))
        // The word must still start a word, not sit inside a Latin one.
        XCTAssertFalse(nearly("école", address + " xécloe"))
    }

    func testASlipFindsTheWordItMeant() {
        XCTAssertTrue(nearly("githb", "GitHub"), "a letter left out")
        XCTAssertTrue(nearly("gihtub", "github.com"), "two letters swapped")
        XCTAssertTrue(nearly("youtbe", "YouTube"))
        XCTAssertTrue(nearly("wikipeida", "wikipedia.org"))
        XCTAssertTrue(nearly("igthub", "github"), "the first two swapped")
        XCTAssertTrue(nearly("documantation", "Swift Documentation"), "two slips in a long word")
    }

    func testTooFarOrTooShortFindsNothing() {
        XCTAssertFalse(nearly("gti", "git"), "under four letters, no slips")
        XCTAssertFalse(nearly("xithub", "github"), "the first letter has to be right")
        XCTAssertFalse(nearly("gthbb", "github"))
        XCTAssertFalse(nearly("hello", "world wide web"))
    }

    func testOneSlipAtTheEndOfAPrefix() {
        XCTAssertFalse(nearly("githu", "git"))
        XCTAssertTrue(nearly("githu", "gith"))
        XCTAssertTrue(nearly("githu", "githx.com"))
        XCTAssertTrue(nearly("githu", "gituh.com"))
        XCTAssertTrue(nearly("githu", "gitxhub.com"))
        XCTAssertFalse(nearly("githu", "gitxy.com"))
        XCTAssertFalse(nearly("githu", "gixtyhu.com"))
    }

    func testSlipsAtTheEdgesOfTheDistanceBand() {
        XCTAssertTrue(nearly("abcdefgh", "abefgh"), "two letters left out")
        XCTAssertTrue(nearly("abcdefgh", "a12bcdefgh"), "two extra letters")
        XCTAssertTrue(nearly("abcdefgh", "axxxx a1bcedfgh"), "extra letter and a swap")
        XCTAssertFalse(nearly("abcdefgh", "abcxxx abcxxxzzz abcdxxxx"), "no old row may match")
        let prefix = String(repeating: "x", count: 1024)
        XCTAssertTrue(nearly(prefix + "ab", prefix + "ba"))
        XCTAssertFalse(nearly(prefix + "abc", prefix + "xyz"))
    }

    func testLettersInOrderAbbreviate() {
        XCTAssertTrue(Fuzzy.abbreviates("dwn", "downloads"))
        XCTAssertFalse(Fuzzy.abbreviates("wnd", "downloads"))
        XCTAssertFalse(Fuzzy.abbreviates("dnw", "downloads"))
    }
}

@MainActor
final class AddressCommandTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testNoExtensionIsOfferedForAShortWordOrAnAddress() {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        for typed in ["", "b", "bit", "example.com", "https://example.com"] {
            XCTAssertEqual(AddressCommand.extensions(typed, in: browser), [], typed)
        }
    }

    func testPartOfANameIsOfferedButNeverTakesReturn() {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        let saved = browser.prefs.commandBar
        defer { browser.prefs.commandBar = saved }
        browser.prefs.commandBar = true

        XCTAssertEqual(AddressCommand.matching("downloads", in: browser), .downloads)
        XCTAssertNil(AddressCommand.near("downloads", in: browser), "a whole name is the command itself")
        for typed in ["down", "dwn", "Downl", "downlaods", "dowloads"] {
            XCTAssertEqual(AddressCommand.near(typed, in: browser), .downloads, typed)
        }
        XCTAssertEqual(AddressCommand.near("priv", in: browser), .newPrivateTab)
        XCTAssertEqual(AddressCommand.near("setings", in: browser), .settings)
        XCTAssertEqual(AddressCommand.near("side", in: browser), .toggleSidebar)
        XCTAssertNil(AddressCommand.near("do", in: browser), "two letters are any search")
        XCTAssertNil(AddressCommand.near("weather", in: browser))

        let exact = browser.placeOffers(for: "downloads").offers
        XCTAssertEqual(exact.first?.kind, .command(.downloads), "a whole name still runs on Return")

        let part = browser.placeOffers(for: "dwn").offers
        XCTAssertEqual(part.last?.kind, .command(.downloads), "part of a name is offered, last")
        XCTAssertFalse(part.first?.kind.isCommand ?? true, "and Return still searches")

        browser.prefs.commandBar = false
        XCTAssertFalse(browser.placeOffers(for: "dwn").offers.contains { $0.kind.isCommand }, "off means off")
    }

    func testMenuCommandsAndSettingsPagesAreOfferedUnderTheRest() {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        let prefs = browser.prefs
        let saved = (prefs.commandBar, prefs.splitView, prefs.ai, prefs.bookmarksBar)
        defer { (prefs.commandBar, prefs.splitView, prefs.ai, prefs.bookmarksBar) = saved }
        prefs.commandBar = true

        // By the words of the name, in any order, from their start.
        XCTAssertEqual(AddressCommand.listed("hide el", in: browser).first, .menu("view.hide"))
        XCTAssertEqual(AddressCommand.listed("bar bookm", in: browser).first, .menu("bookmarks.bar"))
        XCTAssertEqual(AddressCommand.listed("priv tab", in: browser).first, .menu("file.newPrivateTab"))
        XCTAssertEqual(AddressCommand.listed("appear", in: browser).first, .page(.appearance))
        XCTAssertEqual(AddressCommand.listed("privacy", in: browser).first, .page(.privacy))
        XCTAssertTrue(AddressCommand.listed("zoom", in: browser).starts(with: [.menu("view.zoomIn"), .menu("view.zoomOut")]))
        XCTAssertEqual(AddressCommand.menu("view.hide").title, "Hide Elements…")
        XCTAssertEqual(AddressCommand.menu("view.hide").key, ShortcutStore.shared.key(for: "view.hide")?.display)
        XCTAssertEqual(AddressCommand.page(.privacy).title, "Privacy Settings")

        // Never an address, nor two letters, nor what a word above already is.
        XCTAssertTrue(AddressCommand.listed("reload.com", in: browser).isEmpty)
        XCTAssertTrue(AddressCommand.listed("zo", in: browser).isEmpty)
        XCTAssertFalse(AddressCommand.listed("downloads", in: browser).contains(.menu("history.downloads")))
        XCTAssertFalse(AddressCommand.listed("address", in: browser).contains(.menu("file.openAddress")), "the field is open")

        // Hidden where the menu hides it: a feature off, no page, no pair.
        prefs.splitView = false
        XCTAssertFalse(AddressCommand.listed("split", in: browser).contains(.menu("tabs.split")))
        prefs.splitView = true
        XCTAssertTrue(AddressCommand.listed("split", in: browser).contains(.menu("tabs.split")))
        XCTAssertFalse(AddressCommand.listed("swap pages", in: browser).contains(.menu("tabs.swapSplit")), "no pair on screen")
        prefs.ai = false
        XCTAssertTrue(AddressCommand.listed("summarize", in: browser).isEmpty)
        let captures = prefs.capturesPages
        prefs.capturesPages = false
        XCTAssertFalse(AddressCommand.listed("capture", in: browser).contains(.menu("view.capture")), "Capture pages off")
        prefs.capturesPages = true
        XCTAssertTrue(AddressCommand.listed("capture", in: browser).contains(.menu("view.capture")))
        prefs.capturesPages = captures
        XCTAssertNotEqual(browser.active?.isWeb, true)
        XCTAssertTrue(AddressCommand.listed("reader", in: browser).isEmpty, "no page to read")

        // Under the search, so Return still searches; the menu's action runs.
        let offers = browser.placeOffers(for: "bookmarks bar").offers
        XCTAssertFalse(offers.first?.kind.isCommand ?? true)
        XCTAssertEqual(offers.last?.kind, .command(.menu("bookmarks.bar")))
        let before = prefs.bookmarksBar
        AddressCommand.menu("bookmarks.bar").run(on: browser)
        XCTAssertNotEqual(prefs.bookmarksBar, before, "the menu's own action")

        prefs.commandBar = false
        XCTAssertFalse(browser.placeOffers(for: "bookmarks bar").offers.contains { $0.kind.isCommand }, "off means off")
    }

    /// ⌘L, "move work": the tab in front into a group by its name, into a
    /// new one or out of its own, where the tab menu's Move to Group is.
    func testTheTabInFrontMovesToAGroupByName() throws {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        let prefs = browser.prefs
        let saved = prefs.commandBar
        defer { prefs.commandBar = saved }
        prefs.commandBar = true

        let tab = browser.newTab()
        tab.restore(url: try XCTUnwrap(URL(string: "https://example.com/doc")), title: "Doc")
        let name = "Shelf \(UUID().uuidString.prefix(4))"
        let shelf = try XCTUnwrap(browser.addTabGroup(containing: [browser.newTab()]))
        if let at = browser.tabGroups.firstIndex(where: { $0.id == shelf }) { browser.tabGroups[at].name = name }
        browser.select(tab)

        let toShelf = AddressCommand.moveToGroup(id: shelf, name: name)
        XCTAssertEqual(toShelf.title, "Move to Group: \(name)")
        XCTAssertEqual(AddressCommand.groupMoves("move shelf", in: browser), [toShelf])
        XCTAssertEqual(AddressCommand.groupMoves("new group", in: browser), [.moveToNewGroup])
        XCTAssertFalse(AddressCommand.groupMoves("remove gro", in: browser).contains(.removeFromGroup), "in no group")
        XCTAssertTrue(AddressCommand.groupMoves("sh", in: browser).isEmpty, "two letters are any search")
        XCTAssertTrue(AddressCommand.groupMoves("shelf", in: browser).isEmpty, "a group's name alone is a search")
        XCTAssertTrue(AddressCommand.groupMoves("new", in: browser).isEmpty, "so is new")
        XCTAssertTrue(AddressCommand.groupMoves("shelf.com", in: browser).isEmpty, "never an address")
        let offers = browser.placeOffers(for: "move shelf").offers
        XCTAssertFalse(offers.first?.kind.isCommand ?? true, "Return still searches")
        XCTAssertEqual(offers.last?.kind, .command(toShelf))

        toShelf.run(on: browser)
        XCTAssertEqual(tab.groupID, shelf)
        XCTAssertTrue(AddressCommand.groupMoves("move shelf", in: browser).isEmpty, "already in it")
        XCTAssertTrue(AddressCommand.groupMoves("move to group", in: browser).contains(.removeFromGroup))
        AddressCommand.removeFromGroup.run(on: browser)
        XCTAssertNil(tab.groupID)
        AddressCommand.moveToNewGroup.run(on: browser)
        XCTAssertNotNil(tab.groupID)
        XCTAssertNotEqual(tab.groupID, shelf)

        browser.pin(tab)
        XCTAssertTrue(AddressCommand.groupMoves("move group", in: browser).isEmpty, "a pin is in no group")
        browser.unpin(tab)

        let blank = browser.newTab()
        browser.select(blank)
        XCTAssertFalse(blank.isWeb)
        XCTAssertTrue(AddressCommand.groupMoves("move group", in: browser).isEmpty, "not a web page, as Settings isn't")
    }

    func testABookmarkFoundOnlyThroughATypoGoesUnderHistory() throws {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        let slip = try XCTUnwrap(URL(string: "https://dashboards.example/d/nodes"))
        let mark = try XCTUnwrap(browser.bookmarks.add(slip, title: "Nodes dashboard"))
        defer { browser.bookmarks.remove(mark.id) }

        // "noda": one letter from "nodes", exact only in history.
        let alone = browser.placeOffers(for: "noda").offers.filter { $0.kind == .bookmark }
        XCTAssertEqual(alone.first?.url, slip, "with nothing else, the slip is offered")
        let page = try XCTUnwrap(URL(string: "https://wiki.example/noda"))
        browser.history.record(page, title: "Noda")
        defer { browser.history.forget(History.identity(for: page)) }
        let offers = browser.placeOffers(for: "noda").offers.filter { $0.kind == .visited || $0.kind == .bookmark }
        XCTAssertEqual(offers.first?.url, page, "where you have been, as typed, before a bookmark one letter off")
        XCTAssertTrue(offers.contains { $0.url == slip }, "the bookmark is still offered, under it")

        let exact = browser.placeOffers(for: "nodes").offers.filter { $0.kind == .visited || $0.kind == .bookmark }
        XCTAssertEqual(exact.first?.url, slip, "a bookmark that fits as typed still leads")
    }

    /// "Give feedback" typed at the field reaches the draft; the lone word
    /// "feedback" still searches on Return, with the command offered under it.
    func testFeedbackIsFoundByItsWords() {
        let browser = Browser(record: WindowRecord())
        XCTAssertEqual(AddressCommand.matching("give feedback", in: browser), .feedback)
        XCTAssertEqual(AddressCommand.matching("Send Feedback", in: browser), .feedback)
        XCTAssertNil(AddressCommand.matching("feedback", in: browser))
        XCTAssertEqual(AddressCommand.near("feedback", in: browser), .feedback)
        XCTAssertEqual(AddressCommand.near("give fee", in: browser), .feedback)
        XCTAssertEqual(AddressCommand.feedback.title, "Send Feedback")
    }

    /// The tab in front kept as a bookmark, by the words other browsers use.
    func testBookmarkingTheTabInFrontIsFoundByItsWords() throws {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        defer { browser.closeAll() }
        browser.newTab().restore(url: try XCTUnwrap(URL(string: "https://example.com/")), title: "Home")
        for typed in ["add to bookmarks", "save to bookm", "bookmark this tab", "bookmark tab"] {
            XCTAssertEqual(AddressCommand.listed(typed, in: browser).first, .menu("bookmarks.add"), typed)
        }
    }
}
