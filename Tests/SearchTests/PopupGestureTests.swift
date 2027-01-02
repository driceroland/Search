import JavaScriptCore
import XCTest
@testable import Search

final class PopupGestureTests: XCTestCase {
    func testLongLivedMenuPreservesFrameAndOneWindowLimit() {
        var permission = PopupGesture()
        permission.record(origin: "iframe", kind: "menu", now: 10)
        XCTAssertFalse(permission.take(origin: "iframe", now: 20))
        permission.menuClosed(now: 20)
        XCTAssertFalse(permission.take(origin: "sibling", now: 20.1))
        XCTAssertTrue(permission.take(origin: "iframe", now: 20.2))
        permission.menuClosed(now: 21)
        XCTAssertFalse(permission.take(origin: "iframe", now: 21.1))
    }

    func testMenuCannotCreateOrRearmAGesture() {
        var permission = PopupGesture()
        permission.menuClosed(now: 10)
        XCTAssertFalse(permission.take(origin: "same", now: 10.1))
        permission.record(origin: "same", kind: "input", now: 10)
        permission.menuClosed(now: 20)
        XCTAssertFalse(permission.take(origin: "same", now: 20.1))
        permission.record(origin: "same", kind: "input", now: 11)
        XCTAssertTrue(permission.take(origin: "same", now: 11.1))
        permission.record(origin: "same", kind: "menu", now: 11.2)
        permission.menuClosed(now: 20)
        XCTAssertFalse(permission.take(origin: "same", now: 20.1))
        permission.record(origin: "same", kind: "menu", now: 21)
        permission.clear()
        permission.menuClosed(now: 22)
        XCTAssertFalse(permission.take(origin: "same", now: 22.1))
    }

    /// Idea 1215: SharePoint's Excel frame hands "Open in Desktop App" over
    /// a moment after the click in it; once, from that frame only, and
    /// without spending the window the click grants.
    func testHandOffAfterAClickInTheSameFrameOnce() {
        var permission = PopupGesture()
        let frame = "https://excel.officeapps.live.com:443"
        XCTAssertFalse(permission.takeHandOff(origin: frame, now: 10))
        permission.record(origin: frame, kind: "input", now: 10)
        XCTAssertFalse(permission.takeHandOff(origin: "https://ads.example:443", now: 10.5))
        XCTAssertFalse(permission.takeHandOff(origin: nil, now: 10.5))
        XCTAssertTrue(permission.takeHandOff(origin: frame, now: 11))
        XCTAssertFalse(permission.takeHandOff(origin: frame, now: 11.1))
        XCTAssertTrue(permission.take(origin: frame, now: 11.2))
        permission.record(origin: frame, kind: "input", now: 20)
        XCTAssertFalse(permission.takeHandOff(origin: frame, now: 25.5))
    }

    /// Idea 1315: OneDrive's own Open in app, a click on the page itself,
    /// has Word's frame of another site hand the link over; once. A click
    /// in one frame still lets no other frame do it.
    func testHandOffFromAFrameAfterAClickOnThePageOnce() {
        var permission = PopupGesture()
        let page = "https://onedrive.live.com:443", frame = "https://word.cloud.microsoft:443"
        permission.record(origin: page, kind: "input", mainFrame: true, now: 10)
        XCTAssertTrue(permission.takeHandOff(origin: frame, now: 11))
        XCTAssertFalse(permission.takeHandOff(origin: frame, now: 11.1))
        permission.record(origin: page, kind: "input", mainFrame: true, now: 20)
        XCTAssertFalse(permission.takeHandOff(origin: frame, now: 25.5))
        permission.record(origin: frame, kind: "input", now: 30)
        XCTAssertFalse(permission.takeHandOff(origin: "https://ads.example:443", now: 30.5))
    }

    func testAsyncRequestCanOpenOnceWithinActivationWindow() {
        var permission = PopupGesture()
        XCTAssertFalse(permission.take(origin: "https://example.com:443", now: 10))
        permission.record(origin: "https://example.com:443", kind: "input", now: 10)
        XCTAssertTrue(permission.take(origin: "https://example.com:443", now: 12))
        XCTAssertFalse(permission.take(origin: "https://example.com:443", now: 12.1))
    }

    func testOneClickOneTabWhicheverOpensFirst() {
        // The page's window.open first (Gmail's handler), then ⌘-click's own tab.
        var permission = PopupGesture()
        let made = UUID()
        permission.record(origin: "same", kind: "input", now: 10)
        permission.record(origin: "same", kind: "click", now: 10.05)
        XCTAssertTrue(permission.take(origin: "same", now: 10.1))
        permission.opened(made)
        XCTAssertEqual(permission.claim(now: 10.2), made)

        // ⌘-click's own tab first: the page's window.open after it is refused.
        permission.record(origin: "same", kind: "input", now: 20)
        XCTAssertNil(permission.claim(now: 20.1))
        XCTAssertFalse(permission.take(origin: "same", now: 20.2))

        // A window from an earlier click is not this click's.
        permission.record(origin: "same", kind: "input", now: 30)
        XCTAssertTrue(permission.take(origin: "same", now: 30.1))
        permission.opened(made)
        permission.record(origin: "same", kind: "input", now: 31)
        XCTAssertNil(permission.claim(now: 31.1))
        XCTAssertFalse(permission.take(origin: "same", now: 31.2))

        // Nor one from before the page changed (clear keeps the count going).
        permission.record(origin: "same", kind: "input", now: 40)
        XCTAssertTrue(permission.take(origin: "same", now: 40.1))
        permission.opened(made)
        permission.clear()
        permission.record(origin: "same", kind: "input", now: 41)
        XCTAssertNil(permission.claim(now: 41.1))

        // No recent interaction: Search's own tab opens, nothing is spent.
        var idle = PopupGesture()
        XCTAssertNil(idle.claim(now: 50))
        idle.record(origin: "same", kind: "input", now: 50)
        XCTAssertNil(idle.claim(now: 56))
    }

    func testClickDoesNotRearmConsumedMousedown() {
        var permission = PopupGesture()
        permission.record(origin: "same", kind: "input", now: 10)
        XCTAssertTrue(permission.take(origin: "same", now: 10.01))
        permission.record(origin: "same", kind: "click", now: 10.1)
        XCTAssertFalse(permission.take(origin: "same", now: 10.2))
        permission.record(origin: "same", kind: "input", now: 10.3)
        XCTAssertTrue(permission.take(origin: "same", now: 10.4))
    }

    func testUnrelatedFrameExpiredGestureAndNewDocumentCannotOpen() {
        var permission = PopupGesture()
        permission.record(origin: "first", kind: "input", now: 10)
        XCTAssertFalse(permission.take(origin: "third-party", now: 11))
        XCTAssertFalse(permission.take(origin: "first", now: 15.01))
        permission.record(origin: "first", kind: "input", now: 20)
        permission.clear()
        XCTAssertFalse(permission.take(origin: "first", now: 20.1))
    }

    func testAssistiveClickCanOpenWithoutMousedown() {
        var permission = PopupGesture()
        permission.record(origin: "same", kind: "click", now: 10)
        XCTAssertTrue(permission.take(origin: "same", now: 10.1))
        permission.record(origin: "same", kind: "click", now: 10.2)
        XCTAssertTrue(permission.take(origin: "same", now: 10.3))
    }

    func testIframeInteractionAlsoActivatesItsTopLevelPage() {
        var permission = PopupGesture()
        permission.record(origin: "iframe", kind: "input", now: 10)
        XCTAssertFalse(permission.take(origin: "sibling", now: 10.1))
        XCTAssertTrue(permission.take(origin: "parent", mainFrame: true, now: 10.2))
        XCTAssertFalse(permission.take(origin: "iframe", now: 10.3))
    }

    func testOpaqueOriginsCannotAuthorizeEachOther() {
        var permission = PopupGesture()
        permission.record(origin: nil, kind: "input", now: 10)
        XCTAssertFalse(permission.take(origin: nil, now: 11), "another opaque frame has no matching origin")
        XCTAssertFalse(permission.take(origin: "https://ads.example:443", now: 11))
        XCTAssertTrue(permission.take(origin: "https://parent.example:443", mainFrame: true, now: 12))
        XCTAssertFalse(permission.take(origin: nil, mainFrame: true, now: 12.1))
    }

    func testOpaqueMainFrameCanUseItsOwnGestureOnce() {
        var permission = PopupGesture()
        permission.record(origin: nil, kind: "click", now: 10)
        XCTAssertTrue(permission.take(origin: nil, mainFrame: true, now: 12))
        XCTAssertFalse(permission.take(origin: nil, mainFrame: true, now: 12.1))
    }

    func testEmptyOriginComponentsNeverMakeASharedKey() {
        XCTAssertNil(PopupGesture.originKey(scheme: "", host: "", port: 0))
        XCTAssertNil(PopupGesture.originKey(scheme: "data", host: "", port: 0))
        XCTAssertNil(PopupGesture.originKey(scheme: "file", host: "", port: 0))
        XCTAssertEqual(PopupGesture.originKey(scheme: "https", host: "example.com", port: 443), "https://example.com:443")
        XCTAssertNotEqual(PopupGesture.originKey(scheme: "http", host: "example.com", port: 80),
                          PopupGesture.originKey(scheme: "http", host: "example.com", port: 8080))
    }

    func testDelayedClickDoesNotRearmConsumedMousedown() {
        for delay in [1.01, 2, 4.99, 5] {
            var permission = PopupGesture()
            permission.record(origin: "same", kind: "input", now: 10)
            XCTAssertTrue(permission.take(origin: "same", now: 10.01))
            permission.record(origin: "same", kind: "click", now: 10 + delay)
            XCTAssertFalse(permission.take(origin: "same", now: 10 + delay))
        }
    }

    func testDelayedClickDoesNotExtendUnusedMousedown() {
        var permission = PopupGesture()
        permission.record(origin: "same", kind: "input", now: 10)
        permission.record(origin: "same", kind: "click", now: 14.9)
        XCTAssertFalse(permission.take(origin: "same", now: 15.01))
        permission.record(origin: "same", kind: "click", now: 15.1)
        XCTAssertTrue(permission.take(origin: "same", now: 15.2), "a later assistive click is still supported")
    }

    func testRepeatedAdRequestsCannotStealOrRearmPageGesture() {
        var permission = PopupGesture()
        permission.record(origin: "page", kind: "input", now: 10)
        for offset in 1...20 {
            XCTAssertFalse(permission.take(origin: "ad", now: 10 + Double(offset) / 10))
        }
        XCTAssertTrue(permission.take(origin: "page", mainFrame: true, now: 12))
        XCTAssertFalse(permission.take(origin: "page", mainFrame: true, now: 12.1))
    }

    func testNavigationRevokesGestureBeforeUnloadAndMenuClose() {
        var permission = PopupGesture()
        permission.record(origin: "same", kind: "menu", now: 10)
        permission.clear() // The main-frame policy clears before answering .allow.
        XCTAssertFalse(permission.take(origin: "same", mainFrame: true, now: 10.1))
        permission.menuClosed(now: 20)
        XCTAssertFalse(permission.take(origin: "same", mainFrame: true, now: 20.1))
    }

    /// #1888: a window a page opens for a press with ⌘ held — a
    /// palette's ⌘↵, a row's ⌘-click — goes behind, as a ⌘-clicked link's
    /// tab does; ⇧ as well brings it forward, for the middle button too.
    func testCommandSendsTheWindowBehindUnlessShift() {
        var gesture = PopupGesture()
        gesture.record(origin: "a", kind: "input", now: 1)
        XCTAssertFalse(gesture.behind)
        gesture.record(origin: "a", kind: "input", command: true, now: 2)
        XCTAssertTrue(gesture.behind)
        // The click that follows the ⌘ press is the same interaction.
        gesture.record(origin: "a", kind: "click", now: 2.1)
        XCTAssertTrue(gesture.behind)
        gesture.record(origin: "a", kind: "input", command: true, shift: true, now: 3)
        XCTAssertFalse(gesture.behind)
        gesture.record(origin: "a", kind: "middle", now: 4)
        XCTAssertTrue(gesture.behind)
        gesture.record(origin: "a", kind: "middle", shift: true, now: 5)
        XCTAssertFalse(gesture.behind)
        // An assistive click on its own, with ⌘: behind as well.
        gesture.record(origin: "b", kind: "click", command: true, now: 9)
        XCTAssertTrue(gesture.behind)
    }

    func testRelayReadsTheKeysHeldFromItsMessage() {
        func read(_ body: String) -> String? {
            PopupGestureRelay.read(body).map { "\($0.kind) \($0.command) \($0.shift)" }
        }
        XCTAssertEqual(read("input"), "input false false")
        XCTAssertEqual(read("input+cmd"), "input true false")
        XCTAssertEqual(read("middle+cmd+shift"), "middle true true")
        XCTAssertEqual(read("click+shift"), "click false true")
        XCTAssertNil(read("other+cmd"))
        XCTAssertNil(read("input+opt"))
    }

    /// A press of the mouse says so, and the link it was on after a line
    /// break (see PopUnders).
    func testRelayReadsThePressAndItsLink() {
        let plain = PopupGestureRelay.read("input+mouse")
        XCTAssertEqual(plain?.mouse, true)
        XCTAssertNil(plain?.link)
        let linked = PopupGestureRelay.read("click+cmd+mouse\nhttps://example.com/a?b=1")
        XCTAssertEqual(linked?.kind, "click")
        XCTAssertEqual(linked?.command, true)
        XCTAssertEqual(linked?.link?.absoluteString, "https://example.com/a?b=1")
        XCTAssertEqual(PopupGestureRelay.read("input")?.mouse, false)
    }

    func testRelayNamesTheLinkUnderThePress() throws {
        let context = try XCTUnwrap(JSContext())
        context.evaluateScript("""
        var sent = [], listeners = {};
        var window = { webkit: { messageHandlers: { officePopupGesture: {
          postMessage: function (kind) { sent.push(kind); }
        } } } };
        function addEventListener(type, callback) { listeners[type] = callback; }
        var link = { tagName: 'A', href: 'https://other.example/x' };
        var span = { tagName: 'SPAN' };
        """)
        context.evaluateScript(PopupGestureRelay.script)
        context.evaluateScript("""
        listeners.mousedown({ type: 'mousedown', button: 0, isTrusted: true, composedPath: function () { return [span, link]; } });
        listeners.mousedown({ type: 'mousedown', button: 0, isTrusted: true, composedPath: function () { return [span]; } });
        listeners.keydown({ type: 'keydown', key: 'Enter', isTrusted: true, composedPath: function () { return [link]; } });
        """)
        XCTAssertEqual(context.evaluateScript("JSON.stringify(sent)")?.toString(),
                       #"["input+mouse\nhttps://other.example/x","input+mouse","input\nhttps://other.example/x"]"#)
        context.evaluateScript("""
        sent = [];
        function menu() { listeners.contextmenu({ type: 'contextmenu', isTrusted: true, composedPath: function () { return [span, link]; } }); }
        menu();
        link.href += 'x'.repeat(2000);
        menu();
        """)
        XCTAssertEqual(context.evaluateScript("JSON.stringify(sent)")?.toString(),
                       #"["menu+mouse\nhttps://other.example/x","menu+mouse"]"#)
        XCTAssertNil(context.exception)
    }

    /// What PopUnders refuses: another site's page in a window with no
    /// size, not the page's site, the frame's or the pressed link's.
    func testPopUndersRefuseOnlyAnotherSitesUnsizedTab() {
        func refuses(_ target: String, link: String? = nil, frame: String = "video.example", sized: Bool = false) -> Bool {
            PopUnders.refuses(target: URL(string: target), page: URL(string: "https://www.video.example/watch"),
                              frameScheme: "https", frameHost: frame, link: link.flatMap(URL.init(string:)), sized: sized)
        }
        XCTAssertTrue(refuses("https://worncalmy.cfd/x"))
        XCTAssertFalse(refuses("https://cdn.video.example/more"))
        XCTAssertFalse(refuses("https://other.example/x", link: "https://www.other.example/x"))
        XCTAssertFalse(refuses("https://accounts.google.com/o/oauth2", sized: true))
        XCTAssertFalse(refuses("https://player.example/x", frame: "player.example"))
        XCTAssertFalse(refuses("about:blank"))
    }

    /// A button's press opens what it likes, until its site tried a
    /// pop-under from a press on none (ideas 2503, 2227).
    func testAButtonsTabIsNotAPopUnderUntilItsSiteTriedOne() {
        func refuses(button: Bool, tried: Bool) -> Bool {
            PopUnders.refuses(target: URL(string: "https://bank.example/pay"), page: URL(string: "https://bills.example/"),
                              frameScheme: "https", frameHost: "bills.example", link: nil, sized: false,
                              button: button, tried: tried)
        }
        XCTAssertFalse(refuses(button: true, tried: false))
        XCTAssertTrue(refuses(button: true, tried: true))
        XCTAssertTrue(refuses(button: false, tried: false))
        XCTAssertEqual(PopupGestureRelay.read("input+mouse+button")?.button, true)
        XCTAssertEqual(PopupGestureRelay.read("input+mouse")?.button, false)
    }

    /// The button is the press's, not the click's that follows it, nor an
    /// earlier press's; a menu or a key has none.
    func testTheButtonIsThePresss() {
        var gesture = PopupGesture()
        gesture.record(origin: "a", kind: "input", pointer: true, control: true, now: 1)
        gesture.record(origin: "a", kind: "click", pointer: true, now: 1.1)
        XCTAssertTrue(gesture.control)
        gesture.record(origin: "a", kind: "input", pointer: true, now: 2)
        gesture.record(origin: "a", kind: "click", pointer: true, control: true, now: 2.1)
        XCTAssertFalse(gesture.control)
        gesture.record(origin: "a", kind: "input", pointer: true, control: true, now: 3)
        gesture.record(origin: "a", kind: "menu", now: 3.1)
        XCTAssertFalse(gesture.control)
        gesture.record(origin: "a", kind: "input", control: true, now: 4)
        XCTAssertFalse(gesture.control)
    }

    func testRelaySaysWhichKeysWereHeld() throws {
        let context = try XCTUnwrap(JSContext())
        context.evaluateScript("""
        var sent = [], listeners = {};
        var window = { webkit: { messageHandlers: { officePopupGesture: {
          postMessage: function (kind) { sent.push(kind); }
        } } } };
        function addEventListener(type, callback) { listeners[type] = callback; }
        """)
        context.evaluateScript(PopupGestureRelay.script)
        context.evaluateScript("""
        listeners.keydown({ type: 'keydown', key: 'Meta', metaKey: true, isTrusted: true });
        listeners.keydown({ type: 'keydown', key: 'Enter', metaKey: true, isTrusted: true });
        listeners.keyup({ type: 'keyup', key: 'Enter', isTrusted: true });
        listeners.keydown({ type: 'keydown', key: 'Enter', metaKey: true, shiftKey: true, isTrusted: true });
        listeners.keyup({ type: 'keyup', key: 'Enter', isTrusted: true });
        listeners.mousedown({ type: 'mousedown', button: 0, metaKey: true, isTrusted: true });
        listeners.mousedown({ type: 'mousedown', button: 1, shiftKey: true, isTrusted: true });
        listeners.mousedown({ type: 'mousedown', button: 0, metaKey: true, isTrusted: false });
        """)
        XCTAssertEqual(context.evaluateScript("JSON.stringify(sent)")?.toString(),
                       #"["input+cmd","input+cmd+shift","input+cmd+mouse","middle+shift+mouse"]"#)
        XCTAssertNil(context.exception)
    }

    func testRelayIgnoresRepeatedKeysAndSyntheticEvents() throws {
        let context = try XCTUnwrap(JSContext())
        context.evaluateScript("""
        var sent = [], listeners = {};
        var window = { webkit: { messageHandlers: { officePopupGesture: {
          postMessage: function (kind) { sent.push(kind); }
        } } } };
        function addEventListener(type, callback) { listeners[type] = callback; }
        function key(name, repeat, trusted) {
          listeners.keydown({ type: 'keydown', key: name, repeat: repeat, isTrusted: trusted });
        }
        """)
        context.evaluateScript(PopupGestureRelay.script)
        context.evaluateScript("""
        key('Enter', false, true); key('Enter', true, true); key('Enter', true, true);
        listeners.click({ type: 'click', isTrusted: true, detail: 0 });
        """)
        XCTAssertEqual(context.evaluateScript("JSON.stringify(sent)")?.toString(), "[\"input\"]")
        context.evaluateScript("""
        key('Escape', false, true); key('Shift', false, true); key('Enter', false, false);
        listeners.click({ type: 'click', isTrusted: false });
        listeners.mousedown({ type: 'mousedown', isTrusted: false });
        listeners.contextmenu({ type: 'contextmenu', isTrusted: false });
        """)
        XCTAssertEqual(context.evaluateScript("sent.length")?.toInt32(), 1)
        context.evaluateScript("""
        listeners.keyup({ type: 'keyup', key: 'Enter', isTrusted: true });
        listeners.click({ type: 'click', isTrusted: true, detail: 0 });
        """)
        XCTAssertEqual(context.evaluateScript("JSON.stringify(sent)")?.toString(), "[\"input\",\"click\"]")
        XCTAssertNil(context.exception)
    }

    /// A #fragment jump on the same page keeps the click; leaving the
    /// document does not (idea 1200).
    func testFragmentJumpKeepsTheDocument() {
        let page = URL(string: "https://teams.example/v2/")!
        let leaves = { (to: String, reload: Bool, method: String?) in
            PopupGesture.leavesDocument(to: URL(string: to), from: page, reload: reload, method: method)
        }
        XCTAssertFalse(leaves("https://teams.example/v2/#signin", false, "GET"))
        XCTAssertFalse(leaves("https://teams.example/v2/#signin", false, nil))
        XCTAssertTrue(leaves("https://teams.example/v2/#signin", true, "GET"), "a reload is a new document")
        XCTAssertTrue(leaves("https://teams.example/v2/#signin", false, "POST"), "a POST is a new document")
        XCTAssertTrue(leaves("https://teams.example/v2/", false, "GET"), "the same address without a fragment loads it again")
        XCTAssertTrue(leaves("https://teams.example/other#signin", false, "GET"))
        XCTAssertTrue(leaves("https://login.example/#signin", false, "GET"))
        XCTAssertTrue(PopupGesture.leavesDocument(to: URL(string: "https://teams.example/v2/#a"), from: nil, reload: false, method: "GET"))
    }

}
