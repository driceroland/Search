// Generated from Tests/SearchTests/DownloadFlightTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class DownloadFlightTests
{
    [global::Xunit.Fact]
    public void testTheFlightStartsAtTheClickAndEndsAtTheButton()
    {
        var start = DownloadFlight.point(from: click, to: foot, at: 0);
        var end = DownloadFlight.point(from: click, to: foot, at: 1);
        ((Action)(() => { var __swiftActual1 = start.x; var __swiftExpected1 = click.x; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1, 0.001); }))();
        ((Action)(() => { var __swiftActual2 = start.y; var __swiftExpected2 = click.y; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2, 0.001); }))();
        ((Action)(() => { var __swiftActual3 = end.x; var __swiftExpected3 = foot.x; global::Xunit.Assert.Equal(__swiftExpected3, __swiftActual3, 0.001); }))();
        ((Action)(() => { var __swiftActual4 = end.y; var __swiftExpected4 = foot.y; global::Xunit.Assert.Equal(__swiftExpected4, __swiftActual4, 0.001); }))();
    }

    [global::Xunit.Fact]
    public void testItFadesInAsItLiftsOffAndOutAsItLands()
    {
        ((Action)(() => { var __swiftActual6 = DownloadFlight.opacity(at: 0); var __swiftExpected6 = 0; global::Xunit.Assert.Equal(__swiftExpected6, __swiftActual6, 0.001); }))();
        ((Action)(() => { var __swiftActual7 = DownloadFlight.opacity(at: DownloadFlight.fadeIn); var __swiftExpected7 = 1; global::Xunit.Assert.Equal(__swiftExpected7, __swiftActual7, 0.001); }))();
        ((Action)(() => { var __swiftActual8 = DownloadFlight.opacity(at: 0.5); var __swiftExpected8 = 1; global::Xunit.Assert.Equal(__swiftExpected8, __swiftActual8, 0.001); }))();
        ((Action)(() => { var __swiftActual9 = DownloadFlight.opacity(at: 1); var __swiftExpected9 = 0; global::Xunit.Assert.Equal(__swiftExpected9, __swiftActual9, 0.001); }))();
    }
}
