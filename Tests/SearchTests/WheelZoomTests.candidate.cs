// Generated from Tests/SearchTests/WheelZoomTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class WheelZoomTests
{
    private WheelZoom.Notch notch(bool command = true, bool others = false, bool precise = false, bool phased = false, double deltaY = 1)
    {
        return new WheelZoom.Notch(command: command, otherModifiers: others, precise: precise, phased: phased, deltaY: deltaY);
    }

    [global::Xunit.Fact]
    public void testCommandAndANotchZoomOnlyWithTheSwitchOn()
    {
        global::Xunit.Assert.True((WheelZoom.factor(notch(), on: false)) is null, "off: the page's");
        ((Action)(() => { var __swiftActual1 = (WheelZoom.factor(notch(deltaY: 1), on: true) ?? throw new global::Xunit.Sdk.XunitException("Expected a value.")); var __swiftExpected1 = 1.1; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1, 0.0001); }))();
        ((Action)(() => { var __swiftActual2 = (WheelZoom.factor(notch(deltaY: (-3)), on: true) ?? throw new global::Xunit.Sdk.XunitException("Expected a value.")); var __swiftExpected2 = (1 / 1.1); global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2, 0.0001); }))();
    }

    [global::Xunit.Fact]
    public void testOnlyAPlainWheelWithCommandAlone()
    {
        global::Xunit.Assert.True((WheelZoom.factor(notch(command: false), on: true)) is null, "no ⌘: a scroll");
        global::Xunit.Assert.True((WheelZoom.factor(notch(others: true), on: true)) is null, "⌘ with another key: the page's");
        global::Xunit.Assert.True((WheelZoom.factor(notch(precise: true), on: true)) is null, "a trackpad pinches instead");
        global::Xunit.Assert.True((WheelZoom.factor(notch(phased: true), on: true)) is null, "a gesture, not a notch");
        global::Xunit.Assert.True((WheelZoom.factor(notch(deltaY: 0), on: true)) is null, "sideways");
    }
}
