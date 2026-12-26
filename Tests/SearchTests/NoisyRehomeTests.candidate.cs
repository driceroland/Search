// Generated from Tests/SearchTests/NoisyRehomeTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class NoisyRehomeTests
{
    [global::Xunit.Fact]
    public void testMovedToSpaceWithItsOwnSignInsGoesQuiet()
    {
        var tab = playing();
        tab.rehome(@in: Guid.NewGuid());
        global::Xunit.Assert.Null(tab.built);
        global::Xunit.Assert.False(tab.noisy);
    }

    [global::Xunit.Fact]
    public void testPutDownPinGoesQuiet()
    {
        var tab = playing();
        tab.rest();
        global::Xunit.Assert.Null(tab.built);
        global::Xunit.Assert.False(tab.noisy);
    }

    [global::Xunit.Fact]
    public void testPageKeptKeepsItsSound()
    {
        var tab = playing();
        tab.playbackChanged();
        global::Xunit.Assert.NotNull(tab.built);
        global::Xunit.Assert.True(tab.noisy);
    }
}
