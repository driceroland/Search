// Generated from Tests/SearchTests/SiteCardPlacementTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class SiteCardPlacementTests
{
    [global::Xunit.Fact]
    public void testTheBarAboveThePageLinesUpAtTheEndToo()
    {
        global::Xunit.Assert.True(Toolbar.cardAtEnd);
    }
}
