// Generated from Tests/SearchTests/PopupGestureTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class PopupGestureTests
{
    [global::Xunit.Fact]
    public void testLongLivedMenuPreservesFrameAndOneWindowLimit()
    {
        var permission = new PopupGesture();
        permission.@record(origin: "iframe", kind: "menu", now: 10);
        global::Xunit.Assert.False(permission.take(origin: "iframe", now: 20));
        permission.menuClosed(now: 20);
        global::Xunit.Assert.False(permission.take(origin: "sibling", now: 20.1));
        global::Xunit.Assert.True(permission.take(origin: "iframe", now: 20.2));
        permission.menuClosed(now: 21);
        global::Xunit.Assert.False(permission.take(origin: "iframe", now: 21.1));
    }

    [global::Xunit.Fact]
    public void testMenuCannotCreateOrRearmAGesture()
    {
        var permission = new PopupGesture();
        permission.menuClosed(now: 10);
        global::Xunit.Assert.False(permission.take(origin: "same", now: 10.1));
        permission.@record(origin: "same", kind: "input", now: 10);
        permission.menuClosed(now: 20);
        global::Xunit.Assert.False(permission.take(origin: "same", now: 20.1));
        permission.@record(origin: "same", kind: "input", now: 11);
        global::Xunit.Assert.True(permission.take(origin: "same", now: 11.1));
        permission.@record(origin: "same", kind: "menu", now: 11.2);
        permission.menuClosed(now: 20);
        global::Xunit.Assert.False(permission.take(origin: "same", now: 20.1));
        permission.@record(origin: "same", kind: "menu", now: 21);
        permission.clear();
        permission.menuClosed(now: 22);
        global::Xunit.Assert.False(permission.take(origin: "same", now: 22.1));
    }

    [global::Xunit.Fact]
    public void testHandOffAfterAClickInTheSameFrameOnce()
    {
        var permission = new PopupGesture();
        string frame = "https://excel.officeapps.live.com:443";
        global::Xunit.Assert.False(permission.takeHandOff(origin: frame, now: 10));
        permission.@record(origin: frame, kind: "input", now: 10);
        global::Xunit.Assert.False(permission.takeHandOff(origin: "https://ads.example:443", now: 10.5));
        global::Xunit.Assert.False(permission.takeHandOff(origin: null, now: 10.5));
        global::Xunit.Assert.True(permission.takeHandOff(origin: frame, now: 11));
        global::Xunit.Assert.False(permission.takeHandOff(origin: frame, now: 11.1));
        global::Xunit.Assert.True(permission.take(origin: frame, now: 11.2));
        permission.@record(origin: frame, kind: "input", now: 20);
        global::Xunit.Assert.False(permission.takeHandOff(origin: frame, now: 25.5));
    }

    [global::Xunit.Fact]
    public void testAsyncRequestCanOpenOnceWithinActivationWindow()
    {
        var permission = new PopupGesture();
        global::Xunit.Assert.False(permission.take(origin: "https://example.com:443", now: 10));
        permission.@record(origin: "https://example.com:443", kind: "input", now: 10);
        global::Xunit.Assert.True(permission.take(origin: "https://example.com:443", now: 12));
        global::Xunit.Assert.False(permission.take(origin: "https://example.com:443", now: 12.1));
    }

    [global::Xunit.Fact]
    public void testOneClickOneTabWhicheverOpensFirst()
    {
        var permission = new PopupGesture();
        var made = Guid.NewGuid();
        permission.@record(origin: "same", kind: "input", now: 10);
        permission.@record(origin: "same", kind: "click", now: 10.05);
        global::Xunit.Assert.True(permission.take(origin: "same", now: 10.1));
        permission.opened(made);
        ((Action)(() => { var __swiftActual1 = permission.claim(now: 10.2); var __swiftExpected1 = made; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
        permission.@record(origin: "same", kind: "input", now: 20);
        global::Xunit.Assert.Null(permission.claim(now: 20.1));
        global::Xunit.Assert.False(permission.take(origin: "same", now: 20.2));
        permission.@record(origin: "same", kind: "input", now: 30);
        global::Xunit.Assert.True(permission.take(origin: "same", now: 30.1));
        permission.opened(made);
        permission.@record(origin: "same", kind: "input", now: 31);
        global::Xunit.Assert.Null(permission.claim(now: 31.1));
        global::Xunit.Assert.False(permission.take(origin: "same", now: 31.2));
        permission.@record(origin: "same", kind: "input", now: 40);
        global::Xunit.Assert.True(permission.take(origin: "same", now: 40.1));
        permission.opened(made);
        permission.clear();
        permission.@record(origin: "same", kind: "input", now: 41);
        global::Xunit.Assert.Null(permission.claim(now: 41.1));
        var idle = new PopupGesture();
        global::Xunit.Assert.Null(idle.claim(now: 50));
        idle.@record(origin: "same", kind: "input", now: 50);
        global::Xunit.Assert.Null(idle.claim(now: 56));
    }

    [global::Xunit.Fact]
    public void testClickDoesNotRearmConsumedMousedown()
    {
        var permission = new PopupGesture();
        permission.@record(origin: "same", kind: "input", now: 10);
        global::Xunit.Assert.True(permission.take(origin: "same", now: 10.01));
        permission.@record(origin: "same", kind: "click", now: 10.1);
        global::Xunit.Assert.False(permission.take(origin: "same", now: 10.2));
        permission.@record(origin: "same", kind: "input", now: 10.3);
        global::Xunit.Assert.True(permission.take(origin: "same", now: 10.4));
    }

    [global::Xunit.Fact]
    public void testUnrelatedFrameExpiredGestureAndNewDocumentCannotOpen()
    {
        var permission = new PopupGesture();
        permission.@record(origin: "first", kind: "input", now: 10);
        global::Xunit.Assert.False(permission.take(origin: "third-party", now: 11));
        global::Xunit.Assert.False(permission.take(origin: "first", now: 15.01));
        permission.@record(origin: "first", kind: "input", now: 20);
        permission.clear();
        global::Xunit.Assert.False(permission.take(origin: "first", now: 20.1));
    }

    [global::Xunit.Fact]
    public void testAssistiveClickCanOpenWithoutMousedown()
    {
        var permission = new PopupGesture();
        permission.@record(origin: "same", kind: "click", now: 10);
        global::Xunit.Assert.True(permission.take(origin: "same", now: 10.1));
        permission.@record(origin: "same", kind: "click", now: 10.2);
        global::Xunit.Assert.True(permission.take(origin: "same", now: 10.3));
    }

    [global::Xunit.Fact]
    public void testIframeInteractionAlsoActivatesItsTopLevelPage()
    {
        var permission = new PopupGesture();
        permission.@record(origin: "iframe", kind: "input", now: 10);
        global::Xunit.Assert.False(permission.take(origin: "sibling", now: 10.1));
        global::Xunit.Assert.True(permission.take(origin: "parent", mainFrame: true, now: 10.2));
        global::Xunit.Assert.False(permission.take(origin: "iframe", now: 10.3));
    }

    [global::Xunit.Fact]
    public void testOpaqueOriginsCannotAuthorizeEachOther()
    {
        var permission = new PopupGesture();
        permission.@record(origin: null, kind: "input", now: 10);
        global::Xunit.Assert.False((permission.take(origin: null, now: 11)), "another opaque frame has no matching origin");
        global::Xunit.Assert.False(permission.take(origin: "https://ads.example:443", now: 11));
        global::Xunit.Assert.True(permission.take(origin: "https://parent.example:443", mainFrame: true, now: 12));
        global::Xunit.Assert.False(permission.take(origin: null, mainFrame: true, now: 12.1));
    }

    [global::Xunit.Fact]
    public void testOpaqueMainFrameCanUseItsOwnGestureOnce()
    {
        var permission = new PopupGesture();
        permission.@record(origin: null, kind: "click", now: 10);
        global::Xunit.Assert.True(permission.take(origin: null, mainFrame: true, now: 12));
        global::Xunit.Assert.False(permission.take(origin: null, mainFrame: true, now: 12.1));
    }

    [global::Xunit.Fact]
    public void testDelayedClickDoesNotRearmConsumedMousedown()
    {
        foreach (var delay in new[] { 1.01, 2, 4.99, 5 })
        {
            var permission = new PopupGesture();
            permission.@record(origin: "same", kind: "input", now: 10);
            global::Xunit.Assert.True(permission.take(origin: "same", now: 10.01));
            permission.@record(origin: "same", kind: "click", now: (10 + delay));
            global::Xunit.Assert.False(permission.take(origin: "same", now: (10 + delay)));
        }
    }

    [global::Xunit.Fact]
    public void testDelayedClickDoesNotExtendUnusedMousedown()
    {
        var permission = new PopupGesture();
        permission.@record(origin: "same", kind: "input", now: 10);
        permission.@record(origin: "same", kind: "click", now: 14.9);
        global::Xunit.Assert.False(permission.take(origin: "same", now: 15.01));
        permission.@record(origin: "same", kind: "click", now: 15.1);
        global::Xunit.Assert.True((permission.take(origin: "same", now: 15.2)), "a later assistive click is still supported");
    }

    [global::Xunit.Fact]
    public void testNavigationRevokesGestureBeforeUnloadAndMenuClose()
    {
        var permission = new PopupGesture();
        permission.@record(origin: "same", kind: "menu", now: 10);
        permission.clear();
        global::Xunit.Assert.False(permission.take(origin: "same", mainFrame: true, now: 10.1));
        permission.menuClosed(now: 20);
        global::Xunit.Assert.False(permission.take(origin: "same", mainFrame: true, now: 20.1));
    }

    [global::Xunit.Fact]
    public void testCommandSendsTheWindowBehindUnlessShift()
    {
        var gesture = new PopupGesture();
        gesture.@record(origin: "a", kind: "input", now: 1);
        global::Xunit.Assert.False(gesture.behind);
        gesture.@record(origin: "a", kind: "input", command: true, now: 2);
        global::Xunit.Assert.True(gesture.behind);
        gesture.@record(origin: "a", kind: "click", now: 2.1);
        global::Xunit.Assert.True(gesture.behind);
        gesture.@record(origin: "a", kind: "input", command: true, shift: true, now: 3);
        global::Xunit.Assert.False(gesture.behind);
        gesture.@record(origin: "a", kind: "middle", now: 4);
        global::Xunit.Assert.True(gesture.behind);
        gesture.@record(origin: "a", kind: "middle", shift: true, now: 5);
        global::Xunit.Assert.False(gesture.behind);
        gesture.@record(origin: "b", kind: "click", command: true, now: 9);
        global::Xunit.Assert.True(gesture.behind);
    }

    [global::Xunit.Fact]
    public void testRelayReadsTheKeysHeldFromItsMessage()
    {
        string? read(string body)
        {
            return PopupGestureRelay.read(body).map((__swiftArg3_0) => $"{(__swiftArg3_0.kind)} {(__swiftArg3_0.command)} {(__swiftArg3_0.shift)}");
        }
        ((Action)(() => { var __swiftActual4 = read("input"); var __swiftExpected4 = "input false false"; global::Xunit.Assert.Equal(__swiftExpected4, __swiftActual4); }))();
        ((Action)(() => { var __swiftActual5 = read("input+cmd"); var __swiftExpected5 = "input true false"; global::Xunit.Assert.Equal(__swiftExpected5, __swiftActual5); }))();
        ((Action)(() => { var __swiftActual6 = read("middle+cmd+shift"); var __swiftExpected6 = "middle true true"; global::Xunit.Assert.Equal(__swiftExpected6, __swiftActual6); }))();
        ((Action)(() => { var __swiftActual7 = read("click+shift"); var __swiftExpected7 = "click false true"; global::Xunit.Assert.Equal(__swiftExpected7, __swiftActual7); }))();
        global::Xunit.Assert.Null(read("other+cmd"));
        global::Xunit.Assert.Null(read("input+opt"));
    }

    [global::Xunit.Fact]
    public void testRelayReadsThePressAndItsLink()
    {
        var plain = PopupGestureRelay.read("input+mouse");
        ((Action)(() => { var __swiftActual8 = plain?.mouse; var __swiftExpected8 = true; global::Xunit.Assert.Equal(__swiftExpected8, __swiftActual8); }))();
        global::Xunit.Assert.Null(plain?.link);
        var linked = PopupGestureRelay.read("click+cmd+mouse\nhttps://example.com/a?b=1");
        ((Action)(() => { var __swiftActual9 = linked?.kind; var __swiftExpected9 = "click"; global::Xunit.Assert.Equal(__swiftExpected9, __swiftActual9); }))();
        ((Action)(() => { var __swiftActual10 = linked?.command; var __swiftExpected10 = true; global::Xunit.Assert.Equal(__swiftExpected10, __swiftActual10); }))();
        ((Action)(() => { var __swiftActual11 = linked?.link?.absoluteString; var __swiftExpected11 = "https://example.com/a?b=1"; global::Xunit.Assert.Equal(__swiftExpected11, __swiftActual11); }))();
        ((Action)(() => { var __swiftActual12 = PopupGestureRelay.read("input")?.mouse; var __swiftExpected12 = false; global::Xunit.Assert.Equal(__swiftExpected12, __swiftActual12); }))();
    }

    [global::Xunit.Fact]
    public void testRelayNamesTheLinkUnderThePress()
    {
        var context = (new JSContext() ?? throw new global::Xunit.Sdk.XunitException("Expected a value."));
        context.evaluateScript("var sent = [], listeners = {};\nvar window = { webkit: { messageHandlers: { officePopupGesture: {\n  postMessage: function (kind) { sent.push(kind); }\n} } } };\nfunction addEventListener(type, callback) { listeners[type] = callback; }\nvar link = { tagName: 'A', href: 'https://other.example/x' };\nvar span = { tagName: 'SPAN' };");
        context.evaluateScript(PopupGestureRelay.script);
        context.evaluateScript("listeners.mousedown({ type: 'mousedown', button: 0, isTrusted: true, composedPath: function () { return [span, link]; } });\nlisteners.mousedown({ type: 'mousedown', button: 0, isTrusted: true, composedPath: function () { return [span]; } });\nlisteners.keydown({ type: 'keydown', key: 'Enter', isTrusted: true, composedPath: function () { return [link]; } });");
        ((Action)(() => { var __swiftActual13 = context.evaluateScript("JSON.stringify(sent)")?.toString(); var __swiftExpected13 = "[\"input+mouse\\nhttps://other.example/x\",\"input+mouse\",\"input\\nhttps://other.example/x\"]"; global::Xunit.Assert.Equal(__swiftExpected13, __swiftActual13); }))();
        context.evaluateScript("sent = [];\nfunction menu() { listeners.contextmenu({ type: 'contextmenu', isTrusted: true, composedPath: function () { return [span, link]; } }); }\nmenu();\nlink.href += 'x'.repeat(2000);\nmenu();");
        ((Action)(() => { var __swiftActual14 = context.evaluateScript("JSON.stringify(sent)")?.toString(); var __swiftExpected14 = "[\"menu+mouse\\nhttps://other.example/x\",\"menu+mouse\"]"; global::Xunit.Assert.Equal(__swiftExpected14, __swiftActual14); }))();
        global::Xunit.Assert.Null(context.exception);
    }

    [global::Xunit.Fact]
    public void testRelaySaysWhichKeysWereHeld()
    {
        var context = (new JSContext() ?? throw new global::Xunit.Sdk.XunitException("Expected a value."));
        context.evaluateScript("var sent = [], listeners = {};\nvar window = { webkit: { messageHandlers: { officePopupGesture: {\n  postMessage: function (kind) { sent.push(kind); }\n} } } };\nfunction addEventListener(type, callback) { listeners[type] = callback; }");
        context.evaluateScript(PopupGestureRelay.script);
        context.evaluateScript("listeners.keydown({ type: 'keydown', key: 'Meta', metaKey: true, isTrusted: true });\nlisteners.keydown({ type: 'keydown', key: 'Enter', metaKey: true, isTrusted: true });\nlisteners.keyup({ type: 'keyup', key: 'Enter', isTrusted: true });\nlisteners.keydown({ type: 'keydown', key: 'Enter', metaKey: true, shiftKey: true, isTrusted: true });\nlisteners.keyup({ type: 'keyup', key: 'Enter', isTrusted: true });\nlisteners.mousedown({ type: 'mousedown', button: 0, metaKey: true, isTrusted: true });\nlisteners.mousedown({ type: 'mousedown', button: 1, shiftKey: true, isTrusted: true });\nlisteners.mousedown({ type: 'mousedown', button: 0, metaKey: true, isTrusted: false });");
        ((Action)(() => { var __swiftActual15 = context.evaluateScript("JSON.stringify(sent)")?.toString(); var __swiftExpected15 = "[\"input+cmd\",\"input+cmd+shift\",\"input+cmd+mouse\",\"middle+shift+mouse\"]"; global::Xunit.Assert.Equal(__swiftExpected15, __swiftActual15); }))();
        global::Xunit.Assert.Null(context.exception);
    }

    [global::Xunit.Fact]
    public void testRelayIgnoresRepeatedKeysAndSyntheticEvents()
    {
        var context = (new JSContext() ?? throw new global::Xunit.Sdk.XunitException("Expected a value."));
        context.evaluateScript("var sent = [], listeners = {};\nvar window = { webkit: { messageHandlers: { officePopupGesture: {\n  postMessage: function (kind) { sent.push(kind); }\n} } } };\nfunction addEventListener(type, callback) { listeners[type] = callback; }\nfunction key(name, repeat, trusted) {\n  listeners.keydown({ type: 'keydown', key: name, repeat: repeat, isTrusted: trusted });\n}");
        context.evaluateScript(PopupGestureRelay.script);
        context.evaluateScript("key('Enter', false, true); key('Enter', true, true); key('Enter', true, true);\nlisteners.click({ type: 'click', isTrusted: true, detail: 0 });");
        ((Action)(() => { var __swiftActual16 = context.evaluateScript("JSON.stringify(sent)")?.toString(); var __swiftExpected16 = "[\"input\"]"; global::Xunit.Assert.Equal(__swiftExpected16, __swiftActual16); }))();
        context.evaluateScript("key('Escape', false, true); key('Shift', false, true); key('Enter', false, false);\nlisteners.click({ type: 'click', isTrusted: false });\nlisteners.mousedown({ type: 'mousedown', isTrusted: false });\nlisteners.contextmenu({ type: 'contextmenu', isTrusted: false });");
        ((Action)(() => { var __swiftActual17 = context.evaluateScript("sent.length")?.toInt32(); var __swiftExpected17 = 1; global::Xunit.Assert.Equal(__swiftExpected17, __swiftActual17); }))();
        context.evaluateScript("listeners.keyup({ type: 'keyup', key: 'Enter', isTrusted: true });\nlisteners.click({ type: 'click', isTrusted: true, detail: 0 });");
        ((Action)(() => { var __swiftActual18 = context.evaluateScript("JSON.stringify(sent)")?.toString(); var __swiftExpected18 = "[\"input\",\"click\"]"; global::Xunit.Assert.Equal(__swiftExpected18, __swiftActual18); }))();
        global::Xunit.Assert.Null(context.exception);
    }
}
