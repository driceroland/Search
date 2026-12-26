// Generated from Tests/SearchTests/ReduceAnimationsTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class ReduceAnimationsTests
{
    private Any? saved;

    [global::Xunit.Fact]
    public void testOffUnlessTurnedOn()
    {
        global::Xunit.Assert.False(new Preferences().instantMotion);
        global::Xunit.Assert.False(Motion.instant);
    }

    [global::Xunit.Fact]
    public void testTheSwitchIsKeptAndReadAgainAtLaunch()
    {
        new Preferences().instantMotion = true;
        global::Xunit.Assert.True(Motion.instant);
        global::Xunit.Assert.True(Store.settings.@bool(forKey: Motion.instantKey));
        Motion.instant = false;
        global::Xunit.Assert.True(new Preferences().instantMotion);
        global::Xunit.Assert.True(Motion.instant);
        new Preferences().instantMotion = false;
        global::Xunit.Assert.False(Motion.instant);
    }

    [global::Xunit.Fact]
    public void testReduceMotionAloneKeepsItsFades()
    {
        Motion.testReduceMotion = true;
        global::Xunit.Assert.True(Motion.reduced);
        global::Xunit.Assert.Null(Motion.glide);
        ((Action)(() => { var __swiftActual1 = Motion.seconds(0.12); var __swiftExpected1 = 0.12; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
        Motion.instant = true;
        ((Action)(() => { var __swiftActual2 = Motion.seconds(0.12); var __swiftExpected2 = 0; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
    }
}
