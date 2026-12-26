// Generated from Tests/SearchTests/FullScreenTitleTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class FullScreenTitleTests
{
    [global::Xunit.Fact]
    public void testTheLabelIsThePagesTitleOrItsSite()
    {
        var url = new URL(@string: "https://www.youtube.com/watch?v=x");
        ((Action)(() => { var __swiftActual1 = FullScreenTitle.label(title: "Big Buck Bunny - YouTube", url: url); var __swiftExpected1 = "Big Buck Bunny - YouTube"; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
        ((Action)(() => { var __swiftActual2 = FullScreenTitle.label(title: "  ", url: url); var __swiftExpected2 = "www.youtube.com"; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
        ((Action)(() => { var __swiftActual3 = FullScreenTitle.label(title: null, url: null); var __swiftExpected3 = "Search"; global::Xunit.Assert.Equal(__swiftExpected3, __swiftActual3); }))();
    }
}
