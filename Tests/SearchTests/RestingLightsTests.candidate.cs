// Generated from Tests/SearchTests/RestingLightsTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class RestingLightsTests
{
    [global::Xunit.Fact]
    public void testTheCirclesStepAsideForThePointerOverTheButtons()
    {
        global::Xunit.Assert.False(RestingLights.drawn(spots: spots, pointer: new NSPoint(x: 14, y: 13)));
        global::Xunit.Assert.False(RestingLights.drawn(spots: spots, pointer: new NSPoint(x: 54, y: 13)));
        global::Xunit.Assert.False(RestingLights.drawn(spots: spots, pointer: new NSPoint(x: 24, y: 13)));
    }
}
