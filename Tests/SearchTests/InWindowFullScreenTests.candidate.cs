// Generated from Tests/SearchTests/InWindowFullScreenTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class InWindowFullScreenTests
{
    [global::Xunit.Fact]
    public void testKeyMatchesSettingsRow()
    {
        ((Action)(() => { var __swiftActual1 = InWindowFullScreen.key; var __swiftExpected1 = "fullscreen.inWindow"; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
    }
}
