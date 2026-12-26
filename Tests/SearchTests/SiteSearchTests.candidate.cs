// Generated from Tests/SearchTests/SiteSearchTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class SiteSearchTests
{
    [global::Xunit.Fact]
    public void testKeywordSiteShortcutCanBeOfferedByItsKeyword()
    {
        var keyword = new Keyword(keyword: "grk", template: "https://grok.com/?q=%s");
        var site = (SiteSearch.match("gr", learnedToo: false, keywords: new[] { keyword }) ?? throw new global::Xunit.Sdk.XunitException("Expected a value."));
        ((Action)(() => { var __swiftActual1 = site.name; var __swiftExpected1 = "Grok"; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
        ((Action)(() => { var __swiftActual2 = site.host; var __swiftExpected2 = "grok.com"; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
        ((Action)(() => { var __swiftActual3 = site.template; var __swiftExpected3 = keyword.template; global::Xunit.Assert.Equal(__swiftExpected3, __swiftActual3); }))();
        ((Action)(() => { var __swiftActual4 = site.aliases; var __swiftExpected4 = new[] { "grk" }; global::Xunit.Assert.Equal(__swiftExpected4, __swiftActual4); }))();
    }

    [global::Xunit.Fact]
    public void testPathSearchKeepsAnEncodedSlash()
    {
        var url = (new URL(@string: "https://open.spotify.com/search/AC%2FDC") ?? throw new global::Xunit.Sdk.XunitException("Expected a value."));
        ((Action)(() => { var __swiftActual5 = SiteSearch.words(@in: url, searchedOn: spotify); var __swiftExpected5 = "AC/DC"; global::Xunit.Assert.Equal(__swiftExpected5, __swiftActual5); }))();
    }

    [global::Xunit.Fact]
    public void testPathSearchDecodesAnEncodedSpace()
    {
        var url = (new URL(@string: "https://open.spotify.com/search/daft%20punk") ?? throw new global::Xunit.Sdk.XunitException("Expected a value."));
        ((Action)(() => { var __swiftActual6 = SiteSearch.words(@in: url, searchedOn: spotify); var __swiftExpected6 = "daft punk"; global::Xunit.Assert.Equal(__swiftExpected6, __swiftActual6); }))();
    }

    [global::Xunit.Fact]
    public void testPathSearchRejectsASubpage()
    {
        var url = (new URL(@string: "https://open.spotify.com/search/a/b") ?? throw new global::Xunit.Sdk.XunitException("Expected a value."));
        global::Xunit.Assert.Null(SiteSearch.words(@in: url, searchedOn: spotify));
    }
}
