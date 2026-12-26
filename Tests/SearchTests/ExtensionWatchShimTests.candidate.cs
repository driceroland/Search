// Generated from Tests/SearchTests/ExtensionWatchShimTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class ExtensionWatchShimTests
{
    [global::Xunit.Fact]
    public void testNothingRunsForGroupsWhileNobodyListens()
    {
        var js = page();
        drain(js);
        ((Action)(() => { var __swiftActual1 = js.evaluateScript("ports.length")?.toInt32(); var __swiftExpected1 = 0; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
        ((Action)(() => { var __swiftActual2 = js.evaluateScript("intervals.length")?.toInt32(); var __swiftExpected2 = 0; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
        ((Action)(() => { var __swiftActual3 = js.evaluateScript("callsTo('tabGroups.')")?.toInt32(); var __swiftExpected3 = 0; global::Xunit.Assert.Equal(__swiftExpected3, __swiftActual3); }))();
    }

    [global::Xunit.Fact]
    public void testAnExtensionsOwnGroupChangeIsToldAtOnce()
    {
        var js = page();
        js.evaluateScript("globalThis.seen = [];\nchrome.tabGroups.onUpdated.addListener((g) => seen.push(g.title));\nchrome.tabGroups.update(1, { title: \"Mine\" });");
        drain(js);
        ((Action)(() => { var __swiftActual4 = js.evaluateScript("JSON.stringify(seen)")?.toString(); var __swiftExpected4 = "[\"Mine\"]"; global::Xunit.Assert.Equal(__swiftExpected4, __swiftActual4); }))();
    }

    [global::Xunit.Fact]
    public void testNothingRunsForIdlenessWhileNobodyListens()
    {
        var js = page();
        drain(js);
        ((Action)(() => { var __swiftActual5 = js.evaluateScript("portsNamed('search.idle').length")?.toInt32(); var __swiftExpected5 = 0; global::Xunit.Assert.Equal(__swiftExpected5, __swiftActual5); }))();
        ((Action)(() => { var __swiftActual6 = js.evaluateScript("intervals.length")?.toInt32(); var __swiftExpected6 = 0; global::Xunit.Assert.Equal(__swiftExpected6, __swiftActual6); }))();
        ((Action)(() => { var __swiftActual7 = js.evaluateScript("callsTo('idle.')")?.toInt32(); var __swiftExpected7 = 0; global::Xunit.Assert.Equal(__swiftExpected7, __swiftActual7); }))();
    }
}
