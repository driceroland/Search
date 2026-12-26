// Generated from Tests/SearchTests/ExtensionWakeInjectTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class ExtensionWakeInjectTests
{
    private JSContext pages;

    private string sent()
    {
        return (pages.evaluateScript("JSON.stringify(sent)")?.toString() ?? "");
    }

    private void clearSent()
    {
        pages.evaluateScript("sent.length = 0");
    }

    [global::Xunit.Fact]
    public void testAnotherLoadAClickOrLaterStillSendsThem()
    {
        var first = worker();
        first.evaluateScript("inject({ tabId: 1, frameIds: [0] });");
        drain(first);
        clearSent();
        pages.evaluateScript("state.load = 'load-2'");
        var updated = worker();
        updated.evaluateScript("inject({ tabId: 1, frameIds: [0] });");
        drain(updated);
        ((Action)(() => { var __swiftActual1 = sent(); var __swiftExpected1 = "[{\"frames\":[0],\"files\":\"search-guard.js,content/bootstrap-autofill-overlay.js\"}]"; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
        clearSent();
        var clicked = worker();
        clicked.evaluateScript("chrome.action.onClicked.addListener(() => inject({ tabId: 1, frameIds: [0] })); click();");
        drain(clicked);
        ((Action)(() => { var __swiftActual2 = sent(); var __swiftExpected2 = "[{\"frames\":[0],\"files\":\"search-guard.js,content/bootstrap-autofill-overlay.js\"}]"; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
        clearSent();
        var used = worker();
        used.evaluateScript("used = true; inject({ tabId: 1, frameIds: [0] });");
        drain(used);
        ((Action)(() => { var __swiftActual3 = sent(); var __swiftExpected3 = "[{\"frames\":[0],\"files\":\"search-guard.js,content/bootstrap-autofill-overlay.js\"}]"; global::Xunit.Assert.Equal(__swiftExpected3, __swiftActual3); }))();
        clearSent();
        var late = worker();
        late.evaluateScript("fixture.now += 31000; inject({ tabId: 1, frameIds: [0] });");
        drain(late);
        ((Action)(() => { var __swiftActual4 = sent(); var __swiftExpected4 = "[{\"frames\":[0],\"files\":\"search-guard.js,content/bootstrap-autofill-overlay.js\"}]"; global::Xunit.Assert.Equal(__swiftExpected4, __swiftActual4); }))();
        clearSent();
        var byDocument = worker();
        byDocument.evaluateScript("inject({ tabId: 1, documentIds: ['doc1'] });");
        drain(byDocument);
        ((Action)(() => { var __swiftActual5 = sent(); var __swiftExpected5 = "[{\"frames\":[0],\"files\":\"search-guard.js,content/bootstrap-autofill-overlay.js\"}]"; global::Xunit.Assert.Equal(__swiftExpected5, __swiftActual5); }))();
    }
}
