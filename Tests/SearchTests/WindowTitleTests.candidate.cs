// Generated from Tests/SearchTests/WindowTitleTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class WindowTitleTests
{
    [global::Xunit.Fact]
    public void testWindowIsNamedForItsPage()
    {
        ((Action)(() => { var __swiftActual1 = WindowTitle.name(page: "Example Domain", @private: false); var __swiftExpected1 = "Example Domain"; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
        ((Action)(() => { var __swiftActual2 = WindowTitle.name(page: "  Example Domain \n", @private: false); var __swiftExpected2 = "Example Domain"; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
    }

    [global::Xunit.Fact]
    public void testWindowWithoutAPageTitleIsNamedForTheApp()
    {
        ((Action)(() => { var __swiftActual3 = WindowTitle.name(page: "", @private: false); var __swiftExpected3 = "Search"; global::Xunit.Assert.Equal(__swiftExpected3, __swiftActual3); }))();
        ((Action)(() => { var __swiftActual4 = WindowTitle.name(page: "   ", @private: false); var __swiftExpected4 = "Search"; global::Xunit.Assert.Equal(__swiftExpected4, __swiftActual4); }))();
    }

    [global::Xunit.Fact]
    public void testPrivateTabNeverGivesItsPageAway()
    {
        ((Action)(() => { var __swiftActual5 = WindowTitle.name(page: "Something personal", @private: true); var __swiftExpected5 = "Private Tab"; global::Xunit.Assert.Equal(__swiftExpected5, __swiftActual5); }))();
    }
}
