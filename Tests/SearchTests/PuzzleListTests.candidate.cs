// Generated from Tests/SearchTests/PuzzleListTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class PuzzleListTests
{
    private sealed class Window
    {
    }

    private ObjectIdentifier key
    {
        get
        {
            return new ObjectIdentifier(window);
        }
    }

    [global::Xunit.Fact]
    public void testOnlyTheCopyInSightShowsTheList()
    {
        global::Xunit.Assert.True(PuzzleList.open(owner: key, key: key, live: true));
        global::Xunit.Assert.False((PuzzleList.open(owner: key, key: key, live: false)), "the hidden copy hangs no second popover");
        global::Xunit.Assert.False(PuzzleList.open(owner: null, key: key, live: true));
        global::Xunit.Assert.False((PuzzleList.open(owner: new ObjectIdentifier(other), key: key, live: true)), "another window's list");
    }

    [global::Xunit.Fact]
    public void testTheHiddenCopyClosingLeavesTheListOpen()
    {
        var opened = PuzzleList.pressed(owner: null, key: key, live: true);
        ((Action)(() => { var __swiftActual1 = opened; var __swiftExpected1 = key; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
        ((Action)(() => { var __swiftActual2 = PuzzleList.closed(owner: opened, key: key, live: false); var __swiftExpected2 = key; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
        global::Xunit.Assert.True((PuzzleList.open(owner: key, key: key, live: true)), "the list in sight is still open");
        global::Xunit.Assert.Null(PuzzleList.closed(owner: opened, key: key, live: true));
    }
}
