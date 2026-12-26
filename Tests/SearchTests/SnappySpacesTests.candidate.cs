// Generated from Tests/SearchTests/SnappySpacesTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class SnappySpacesTests
{
    private Any? savedKey;

    private bool savedSnappy = false;

    [global::Xunit.Fact]
    public void testSpringUsesSnappierParametersOnlyWithoutFingerSpeed()
    {
        double distance = 220.0;
        var defaultClick = SwipeGlide.spring(x0: distance, speed: null, snappy: false);
        ((Action)(() => { var __swiftActual3 = defaultClick.w; var __swiftExpected3 = 34; global::Xunit.Assert.Equal(__swiftExpected3, __swiftActual3, 1e-9); }))();
        ((Action)(() => { var __swiftActual4 = defaultClick.v0; var __swiftExpected4 = (-((0.5 * 34) * distance)); global::Xunit.Assert.Equal(__swiftExpected4, __swiftActual4, 1e-9); }))();
        var snappyClick = SwipeGlide.spring(x0: distance, speed: null, snappy: true);
        ((Action)(() => { var __swiftActual5 = snappyClick.w; var __swiftExpected5 = 42; global::Xunit.Assert.Equal(__swiftExpected5, __swiftActual5, 1e-9); }))();
        ((Action)(() => { var __swiftActual6 = snappyClick.v0; var __swiftExpected6 = (-((0.8 * 42) * distance)); global::Xunit.Assert.Equal(__swiftExpected6, __swiftActual6, 1e-9); }))();
        var swipeOff = SwipeGlide.spring(x0: distance, speed: (-900), snappy: false);
        var swipeOn = SwipeGlide.spring(x0: distance, speed: (-900), snappy: true);
        ((Action)(() => { var __swiftActual7 = swipeOn.w; var __swiftExpected7 = swipeOff.w; global::Xunit.Assert.Equal(__swiftExpected7, __swiftActual7, 1e-9); }))();
        ((Action)(() => { var __swiftActual8 = swipeOn.v0; var __swiftExpected8 = swipeOff.v0; global::Xunit.Assert.Equal(__swiftExpected8, __swiftActual8, 1e-9); }))();
        ((Action)(() => { var __swiftActual9 = swipeOn.w; var __swiftExpected9 = 34; global::Xunit.Assert.Equal(__swiftExpected9, __swiftActual9, 1e-9); }))();
        ((Action)(() => { var __swiftActual10 = swipeOn.v0; var __swiftExpected10 = (-900); global::Xunit.Assert.Equal(__swiftExpected10, __swiftActual10, 1e-9); }))();
    }
}
