// Generated from Tests/SearchTests/HidePatternTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class HidePatternTests
{
    [global::Xunit.Fact]
    public void testEveryClassOfTheOnePickedCounts()
    {
        ((Action)(() => { var __swiftActual1 = pattern("DIV", "card tile sponsored"); var __swiftExpected1 = "div.card.tile.sponsored"; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
        ((Action)(() => { var __swiftActual2 = pattern("LI", "  product   product--promo  "); var __swiftExpected2 = "li.product.product--promo"; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
    }

    [global::Xunit.Fact]
    public void testBuildArtefactsAreLeftOut()
    {
        ((Action)(() => { var __swiftActual3 = pattern("DIV", "card css-1x2y3z sc-abc item123456 promo"); var __swiftExpected3 = "div.card.promo"; global::Xunit.Assert.Equal(__swiftExpected3, __swiftActual3); }))();
        ((Action)(() => { var __swiftActual4 = pattern("DIV", "css-abc"); var __swiftExpected4 = ""; global::Xunit.Assert.Equal(__swiftExpected4, __swiftActual4); }))();
    }

    [global::Xunit.Fact]
    public void testAtMostSixClasses()
    {
        ((Action)(() => { var __swiftActual5 = pattern("A", "one two three four five six seven"); var __swiftExpected5 = "a.one.two.three.four.five.six"; global::Xunit.Assert.Equal(__swiftExpected5, __swiftActual5); }))();
    }
}
