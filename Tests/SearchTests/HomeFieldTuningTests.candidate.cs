// Generated from Tests/SearchTests/HomeFieldTuningTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class HomeFieldTuningTests
{
    [global::Xunit.Fact]
    public void testFieldSizeScales()
    {
        ((Action)(() => { var __swiftActual2 = FieldSize.small.scale; var __swiftExpected2 = 0.85; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
        ((Action)(() => { var __swiftActual3 = FieldSize.medium.scale; var __swiftExpected3 = 1; global::Xunit.Assert.Equal(__swiftExpected3, __swiftActual3); }))();
        ((Action)(() => { var __swiftActual4 = FieldSize.large.scale; var __swiftExpected4 = 1.25; global::Xunit.Assert.Equal(__swiftExpected4, __swiftActual4); }))();
    }

    [global::Xunit.Fact]
    public void testDefaultLayoutKeepsTheUsualWidthAndBottomEdge()
    {
        foreach (var width in new[] { 500, 800 })
        {
            var page = new CGSize(width: width, height: 600);
            var field = Omnibox.fieldLayout(@in: page, tuning: new HomeTuning());
            ((Action)(() => { var __swiftActual5 = field.width; var __swiftExpected5 = Math.Min(560, (width - 28)); global::Xunit.Assert.Equal(__swiftExpected5, __swiftActual5); }))();
            global::Xunit.Assert.Null(field.top);
            ((Action)(() => { var __swiftActual6 = field.bottom; var __swiftExpected6 = (((page.height / 2) - 30) + 25); global::Xunit.Assert.Equal(__swiftExpected6, __swiftActual6); }))();
        }
    }
}
