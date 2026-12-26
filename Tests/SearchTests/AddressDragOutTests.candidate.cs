// Generated from Tests/SearchTests/AddressDragOutTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class AddressDragOutTests
{
    [global::Xunit.Fact]
    public async Task testAWebPageCarriesItsLinkAndAWeblocNamedAfterThePage()
    {
        string page = "https://example.test/course?v=1#part";
        var provider = (Browser.draggedLink(new URL(@string: page), named: "A course: part 1") ?? throw new global::Xunit.Sdk.XunitException("Expected a value."));
        global::Xunit.Assert.True((provider.registeredTypeIdentifiers.contains("public.url")), $"{(provider.registeredTypeIdentifiers)}");
        global::Xunit.Assert.True((provider.registeredTypeIdentifiers.contains("com.apple.web-internet-location")), $"{(provider.registeredTypeIdentifiers)}");
        ((Action)(() => { var __swiftActual1 = provider.suggestedName; var __swiftExpected1 = "A course- part 1"; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
        var carried = await link(of: provider);
        ((Action)(() => { var __swiftActual2 = carried?.absoluteString; var __swiftExpected2 = page; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
        var saved = await weblocAddress(of: provider);
        ((Action)(() => { var __swiftActual3 = saved; var __swiftExpected3 = page; global::Xunit.Assert.Equal(__swiftExpected3, __swiftActual3); }))();
    }

    [global::Xunit.Fact]
    public void testALongTitleIsClippedToANameTheFinderKeeps()
    {
        var latin = (Browser.draggedLink(new URL(@string: "https://example.test/"), named: new String(repeating: "a", count: 300)) ?? throw new global::Xunit.Sdk.XunitException("Expected a value."));
        ((Action)(() => { var __swiftActual4 = latin.suggestedName; var __swiftExpected4 = new String(repeating: "a", count: 193); global::Xunit.Assert.Equal(__swiftExpected4, __swiftActual4); }))();
        var chinese = (Browser.draggedLink(new URL(@string: "https://example.test/"), named: new String(repeating: "長", count: 100)) ?? throw new global::Xunit.Sdk.XunitException("Expected a value."));
        ((Action)(() => { var __swiftActual5 = chinese.suggestedName; var __swiftExpected5 = new String(repeating: "長", count: 85); global::Xunit.Assert.Equal(__swiftExpected5, __swiftActual5); }))();
        var emoji = (Browser.draggedLink(new URL(@string: "https://example.test/"), named: new String(repeating: "👍🏽", count: 40)) ?? throw new global::Xunit.Sdk.XunitException("Expected a value."));
        ((Action)(() => { var __swiftActual6 = emoji.suggestedName; var __swiftExpected6 = new String(repeating: "👍🏽", count: 31); global::Xunit.Assert.Equal(__swiftExpected6, __swiftActual6); }))();
    }

    [global::Xunit.Fact]
    public async Task testOnlyAWebAddressDragsAndNeverItsPassword()
    {
        var signedIn = (Browser.draggedLink(new URL(@string: "https://me:made-up@example.test/a"), named: "A") ?? throw new global::Xunit.Sdk.XunitException("Expected a value."));
        var carried = await link(of: signedIn);
        ((Action)(() => { var __swiftActual7 = carried?.absoluteString; var __swiftExpected7 = "https://example.test/a"; global::Xunit.Assert.Equal(__swiftExpected7, __swiftActual7); }))();
        var saved = await weblocAddress(of: signedIn);
        ((Action)(() => { var __swiftActual8 = saved; var __swiftExpected8 = "https://example.test/a"; global::Xunit.Assert.Equal(__swiftExpected8, __swiftActual8); }))();
        global::Xunit.Assert.Null(Browser.draggedLink(null, named: "New Tab"));
        global::Xunit.Assert.Null(Browser.draggedLink(new URL(@string: "search://settings"), named: "Settings"));
        global::Xunit.Assert.Null(Browser.draggedLink(new URL(@string: "file:///tmp/a.html"), named: "a.html"));
        global::Xunit.Assert.Null(Browser.draggedLink(new URL(@string: "about:blank"), named: "about:blank"));
    }
}
