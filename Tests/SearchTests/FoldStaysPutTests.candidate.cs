// Generated from Tests/SearchTests/FoldStaysPutTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class FoldStaysPutTests
{
    [global::Xunit.Fact]
    public void testOffTheEdgeIsWatchedAsBefore()
    {
        global::Xunit.Assert.True(Fold.edgeWatched(sidebar: true, hides: false, staysPut: false, peeking: false));
    }

    [global::Xunit.Fact]
    public void testOnAColumnFoldedByHandStaysFolded()
    {
        global::Xunit.Assert.False(Fold.edgeWatched(sidebar: true, hides: false, staysPut: true, peeking: false));
    }

    [global::Xunit.Fact]
    public void testAColumnAlreadyOutStillGoesWhenThePointerLeaves()
    {
        global::Xunit.Assert.True(Fold.edgeWatched(sidebar: true, hides: false, staysPut: true, peeking: true));
    }

    [global::Xunit.Fact]
    public void testAColumnHiddenUntilTheEdgeStillComesFromTheEdge()
    {
        global::Xunit.Assert.True(Fold.edgeWatched(sidebar: true, hides: true, staysPut: true, peeking: false));
    }

    [global::Xunit.Fact]
    public void testTheStripAcrossTheTopIsUnchanged()
    {
        global::Xunit.Assert.True(Fold.edgeWatched(sidebar: false, hides: false, staysPut: true, peeking: false));
    }

    [global::Xunit.Fact]
    public void testTheSwitchIsInSettings()
    {
        var entry = SettingsIndex.items.first((__swiftArg1_0) => (__swiftArg1_0.id == "sidebar.foldStays"));
        global::Xunit.Assert.NotNull(entry);
        ((Action)(() => { var __swiftActual2 = entry?.keys; var __swiftExpected2 = new[] { "sidebar.foldStays" }; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
    }
}
