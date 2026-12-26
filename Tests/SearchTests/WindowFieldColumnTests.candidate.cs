// Generated from Tests/SearchTests/WindowFieldColumnTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class WindowFieldColumnTests
{
    [global::Xunit.Fact]
    public void testFieldWidthFitsItsRoom()
    {
        ((Action)(() => { var __swiftActual1 = Omnibox.width(@in: 1400); var __swiftExpected1 = Metrics.fieldWidth; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
        ((Action)(() => { var __swiftActual2 = Omnibox.width(@in: 400); var __swiftExpected2 = 372; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
        ((Action)(() => { var __swiftActual3 = Omnibox.width(@in: 10); var __swiftExpected3 = 0; global::Xunit.Assert.Equal(__swiftExpected3, __swiftActual3); }))();
    }

    [global::Xunit.Fact]
    public void testWideWindowCentresOnTheWindow()
    {
        global::Xunit.Assert.True(Omnibox.clearsColumn(window: 1400, column: 260));
    }

    [global::Xunit.Fact]
    public void testNarrowWindowKeepsBesideTheColumn()
    {
        global::Xunit.Assert.False(Omnibox.clearsColumn(window: 752, column: 260));
        var edge = (Metrics.fieldWidth + (2 * ((260 + 14))));
        global::Xunit.Assert.True(Omnibox.clearsColumn(window: edge, column: 260));
        global::Xunit.Assert.False(Omnibox.clearsColumn(window: (edge - 1), column: 260));
    }

    [global::Xunit.Fact]
    public void testNoColumnAlwaysClears()
    {
        global::Xunit.Assert.True(Omnibox.clearsColumn(window: 300, column: 0));
    }
}
