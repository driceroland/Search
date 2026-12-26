// Generated from Tests/SearchTests/LiquidPinTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class LiquidPinTests
{
    [global::Xunit.Fact]
    public void testGlassOnPin()
    {
        global::Xunit.Assert.True(LiquidTab.glassOnPin(liquid: true, pins: true, colours: false));
        global::Xunit.Assert.False(LiquidTab.glassOnPin(liquid: true, pins: true, colours: true));
        global::Xunit.Assert.False(LiquidTab.glassOnPin(liquid: true, pins: false, colours: false));
        global::Xunit.Assert.False(LiquidTab.glassOnPin(liquid: false, pins: true, colours: false));
        global::Xunit.Assert.False(LiquidTab.glassOnPin(liquid: false, pins: false, colours: true));
    }
}
