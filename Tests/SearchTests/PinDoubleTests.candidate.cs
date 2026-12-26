// Generated from Tests/SearchTests/PinDoubleTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class PinDoubleTests
{
    [global::Xunit.Fact]
    public void testFromAnotherSquareAWanderedPinGoesHome()
    {
        global::Xunit.Assert.True(PinDouble.goesHome(clicks: 2, live: true, opened: true, wandered: true));
    }

    [global::Xunit.Fact]
    public void testFromAnotherSquareAPinAtHomeIsOnlyPicked()
    {
        global::Xunit.Assert.False(PinDouble.goesHome(clicks: 2, live: true, opened: true, wandered: false));
    }

    [global::Xunit.Fact]
    public void testOnTheSquareYouAreOnItGoesHomeOrToItsLetter()
    {
        global::Xunit.Assert.True(PinDouble.goesHome(clicks: 2, live: true, opened: false, wandered: true));
        global::Xunit.Assert.True(PinDouble.goesHome(clicks: 2, live: true, opened: false, wandered: false));
    }

    [global::Xunit.Fact]
    public void testOnlyADoubleClick()
    {
        global::Xunit.Assert.False(PinDouble.goesHome(clicks: 1, live: true, opened: false, wandered: true));
        global::Xunit.Assert.False(PinDouble.goesHome(clicks: 3, live: true, opened: false, wandered: true));
        global::Xunit.Assert.False(PinDouble.goesHome(clicks: 2, live: false, opened: false, wandered: true));
    }
}
