// Generated from Tests/SearchTests/SelectedAddressTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class SelectedAddressTests
{
    private string? go(string text)
    {
        return SelectedAddress.url(@in: text)?.absoluteString;
    }

    [global::Xunit.Fact]
    public void testAnAddressSelectedWhole()
    {
        ((Action)(() => { var __swiftActual1 = go("example.com"); var __swiftExpected1 = "https://example.com"; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
        ((Action)(() => { var __swiftActual2 = go("  www.example.com/docs?x=1 \n"); var __swiftExpected2 = "https://www.example.com/docs?x=1"; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
        ((Action)(() => { var __swiftActual3 = go("http://example.com/a"); var __swiftExpected3 = "http://example.com/a"; global::Xunit.Assert.Equal(__swiftExpected3, __swiftActual3); }))();
        ((Action)(() => { var __swiftActual4 = go("localhost:3000/x"); var __swiftExpected4 = "http://localhost:3000/x"; global::Xunit.Assert.Equal(__swiftExpected4, __swiftActual4); }))();
        ((Action)(() => { var __swiftActual5 = go("printer.local"); var __swiftExpected5 = "http://printer.local"; global::Xunit.Assert.Equal(__swiftExpected5, __swiftActual5); }))();
    }

    [global::Xunit.Fact]
    public void testWhatProsePutsAroundIt()
    {
        ((Action)(() => { var __swiftActual6 = go("example.com."); var __swiftExpected6 = "https://example.com"; global::Xunit.Assert.Equal(__swiftExpected6, __swiftActual6); }))();
        ((Action)(() => { var __swiftActual7 = go("(example.com)"); var __swiftExpected7 = "https://example.com"; global::Xunit.Assert.Equal(__swiftExpected7, __swiftActual7); }))();
        ((Action)(() => { var __swiftActual8 = go("“example.com/docs”,"); var __swiftExpected8 = "https://example.com/docs"; global::Xunit.Assert.Equal(__swiftExpected8, __swiftActual8); }))();
        ((Action)(() => { var __swiftActual9 = go("<https://example.com/a>"); var __swiftExpected9 = "https://example.com/a"; global::Xunit.Assert.Equal(__swiftExpected9, __swiftActual9); }))();
        ((Action)(() => { var __swiftActual10 = go("en.wikipedia.org/wiki/Swift_(language)"); var __swiftExpected10 = "https://en.wikipedia.org/wiki/Swift_(language)"; global::Xunit.Assert.Equal(__swiftExpected10, __swiftActual10); }))();
    }

    [global::Xunit.Fact]
    public void testAnAddressBrokenOverTwoLines()
    {
        ((Action)(() => { var __swiftActual11 = go("example.com/a-very-\nlong-path"); var __swiftExpected11 = "https://example.com/a-very-long-path"; global::Xunit.Assert.Equal(__swiftExpected11, __swiftActual11); }))();
    }

    [global::Xunit.Fact]
    public void testOneAddressAmongWords()
    {
        ((Action)(() => { var __swiftActual12 = go("See example.com/docs for more."); var __swiftExpected12 = "https://example.com/docs"; global::Xunit.Assert.Equal(__swiftExpected12, __swiftActual12); }))();
        ((Action)(() => { var __swiftActual13 = go("Read https://example.com/a and then https://example.com/a again"); var __swiftExpected13 = "https://example.com/a"; global::Xunit.Assert.Equal(__swiftExpected13, __swiftActual13); }))();
        ((Action)(() => { var __swiftActual14 = go("It runs at localhost:3000/x now"); var __swiftExpected14 = "http://localhost:3000/x"; global::Xunit.Assert.Equal(__swiftExpected14, __swiftActual14); }))();
        ((Action)(() => { var __swiftActual15 = go("The router is 192.168.1.1/admin."); var __swiftExpected15 = "http://192.168.1.1/admin"; global::Xunit.Assert.Equal(__swiftExpected15, __swiftActual15); }))();
        global::Xunit.Assert.Null(go("I wrote it in Node.js today"));
    }

    [global::Xunit.Fact]
    public void testNothingToGoTo()
    {
        global::Xunit.Assert.Null(go(""));
        global::Xunit.Assert.Null(go("hello world"));
        global::Xunit.Assert.Null(go("version 1.2.3"));
        global::Xunit.Assert.Null(go("todo"));
        global::Xunit.Assert.Null(go("someone@example.com"));
        global::Xunit.Assert.Null(go("mailto:someone@example.com"));
        global::Xunit.Assert.Null(go("javascript:alert(1)"));
        global::Xunit.Assert.Null(go("file:///etc/passwd"));
        global::Xunit.Assert.Null(go("example.com or example.org"));
    }

    [global::Xunit.Fact]
    public void testWhereTheItemGoes()
    {
        ((Action)(() => { var __swiftActual16 = SelectedAddress.place(@in: new[] { "WKMenuItemIdentifierCopy", "WKMenuItemIdentifierSearchWeb" }); var __swiftExpected16 = 1; global::Xunit.Assert.Equal(__swiftExpected16, __swiftActual16); }))();
        ((Action)(() => { var __swiftActual17 = SelectedAddress.place(@in: new[] { "WKMenuItemIdentifierOpenLinkInNewWindow", "WKMenuItemIdentifierCopyLink", "WKMenuItemIdentifierShareMenu" }); var __swiftExpected17 = 2; global::Xunit.Assert.Equal(__swiftExpected17, __swiftActual17); }))();
        ((Action)(() => { var __swiftActual18 = SelectedAddress.place(@in: new[] { "WKMenuItemIdentifierCopyLink", "SearchCopyCleanLink", "WKMenuItemIdentifierShareMenu" }); var __swiftExpected18 = 2; global::Xunit.Assert.Equal(__swiftExpected18, __swiftActual18); }))();
        ((Action)(() => { var __swiftActual19 = SelectedAddress.place(@in: new[] { "WKMenuItemIdentifierCopyLink" }); var __swiftExpected19 = 1; global::Xunit.Assert.Equal(__swiftExpected19, __swiftActual19); }))();
        global::Xunit.Assert.Null(SelectedAddress.place(@in: new[] { "WKMenuItemIdentifierReload", "WKMenuItemIdentifierInspectElement" }));
    }
}
