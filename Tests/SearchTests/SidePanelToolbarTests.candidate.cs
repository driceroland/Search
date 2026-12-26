// Generated from Tests/SearchTests/SidePanelToolbarTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class SidePanelToolbarTests
{
    [global::Xunit.Fact]
    public void testTheFieldGoesOnlyToTheWeb()
    {
        ((Action)(() => { var __swiftActual2 = SidePanelToolbar.target("example.com")?.absoluteString; var __swiftExpected2 = "https://example.com"; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
        ((Action)(() => { var __swiftActual3 = SidePanelToolbar.target("http://example.com/a")?.absoluteString; var __swiftExpected3 = "http://example.com/a"; global::Xunit.Assert.Equal(__swiftExpected3, __swiftActual3); }))();
        foreach (var typed in new[] { "javascript:alert(1)", "javascript://%0aalert(1)", "file:///etc/passwd", "data:text/html,<b>hi</b>", "search://settings", "about:blank", "webkit-extension://abc/page.html", "ftp://example.com", "hello world", "" })
        {
            global::Xunit.Assert.True((SidePanelToolbar.target(typed)) is null, typed);
        }
    }

    [global::Xunit.Fact]
    public void testTheFieldOffersTheAddressThatArrived()
    {
        ((Action)(() => { var __swiftActual4 = SidePanelToolbar.editable(new URL(@string: "https://example.com/a?b=1")); var __swiftExpected4 = "https://example.com/a?b=1"; global::Xunit.Assert.Equal(__swiftExpected4, __swiftActual4); }))();
        ((Action)(() => { var __swiftActual5 = SidePanelToolbar.editable(null); var __swiftExpected5 = ""; global::Xunit.Assert.Equal(__swiftExpected5, __swiftActual5); }))();
    }
}
