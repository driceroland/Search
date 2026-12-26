// Generated from Tests/SearchTests/OwnPageMetricsTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class OwnPageMetricsTests
{
    [global::Xunit.Fact]
    public void testListWidthStaysCenteredComfortableColumn()
    {
        ((Action)(() => { var __swiftActual1 = OwnPageMetrics.listWidth(card: 560, @in: 1400); var __swiftExpected1 = 624; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
        ((Action)(() => { var __swiftActual2 = OwnPageMetrics.listWidth(card: 600, @in: 1400); var __swiftExpected2 = 664; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
        ((Action)(() => { var __swiftActual3 = OwnPageMetrics.listWidth(card: 600, @in: 800); var __swiftExpected3 = 664; global::Xunit.Assert.Equal(__swiftExpected3, __swiftActual3); }))();
        ((Action)(() => { var __swiftActual4 = OwnPageMetrics.listWidth(card: 560, @in: 500); var __swiftExpected4 = 444; global::Xunit.Assert.Equal(__swiftExpected4, __swiftActual4); }))();
    }

    [global::Xunit.Fact]
    public void testSettingsWidthCapsWithoutFillingThePane()
    {
        ((Action)(() => { var __swiftActual5 = OwnPageMetrics.settingsWidth(@in: 1400); var __swiftExpected5 = 680; global::Xunit.Assert.Equal(__swiftExpected5, __swiftActual5); }))();
        ((Action)(() => { var __swiftActual6 = OwnPageMetrics.settingsWidth(@in: 700); var __swiftExpected6 = 644; global::Xunit.Assert.Equal(__swiftExpected6, __swiftActual6); }))();
        ((Action)(() => { var __swiftActual7 = OwnPageMetrics.settingsWidth(@in: 500); var __swiftExpected7 = 600; global::Xunit.Assert.Equal(__swiftExpected7, __swiftActual7); }))();
    }
}
