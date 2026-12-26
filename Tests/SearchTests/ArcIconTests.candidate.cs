// Generated from Tests/SearchTests/ArcIconTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class ArcIconTests
{
    [global::Xunit.Fact]
    public void testArcsOwnIcons()
    {
        ((Action)(() => { var __swiftActual1 = Arc.symbol(emoji: null, arcIcon: "bulb", name: "Work"); var __swiftExpected1 = "lightbulb"; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
        ((Action)(() => { var __swiftActual2 = Arc.symbol(emoji: null, arcIcon: "leaf", name: "Work"); var __swiftExpected2 = "leaf"; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
        ((Action)(() => { var __swiftActual3 = Arc.symbol(emoji: null, arcIcon: "star", name: "Work"); var __swiftExpected3 = "sparkles"; global::Xunit.Assert.Equal(__swiftExpected3, __swiftActual3); }))();
        ((Action)(() => { var __swiftActual4 = Arc.symbol(emoji: null, arcIcon: "pizza", name: "Perso"); var __swiftExpected4 = "cup.and.saucer"; global::Xunit.Assert.Equal(__swiftExpected4, __swiftActual4); }))();
    }

    [global::Xunit.Fact]
    public void testEveryArcIconIsOneOfSearchs()
    {
        foreach (var name in new[] { "construction", "people", "star", "bulb", "leaf", "pizza" })
        {
            global::Xunit.Assert.True((Spaces.icons.contains(Arc.symbol(emoji: null, arcIcon: name, name: ""))), name);
        }
    }

    [global::Xunit.Fact]
    public void testAnUnknownArcIconFallsBackToTheName()
    {
        ((Action)(() => { var __swiftActual5 = Arc.symbol(emoji: null, arcIcon: "rocket", name: "Home"); var __swiftExpected5 = "house"; global::Xunit.Assert.Equal(__swiftExpected5, __swiftActual5); }))();
        ((Action)(() => { var __swiftActual6 = Arc.symbol(emoji: "🤖", name: "Work"); var __swiftExpected6 = "sparkles"; global::Xunit.Assert.Equal(__swiftExpected6, __swiftActual6); }))();
    }
}
