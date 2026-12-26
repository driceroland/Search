// Generated from Tests/SearchTests/SpaceGradientTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class SpaceGradientTests
{
    [global::Xunit.Fact]
    public void testMissingFieldsTakeTheirDefaults()
    {
        var gradient = new JSONDecoder().decode(SpaceGradient.self, from: new Data("{\"colours\":[\"#4285F5\",\"#F59E33\"]}".utf8));
        ((Action)(() => { var __swiftActual2 = gradient.angle; var __swiftExpected2 = SpaceGradient.defaultAngle; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
        global::Xunit.Assert.False(gradient.grain);
        global::Xunit.Assert.True(gradient.usable);
    }

    [global::Xunit.Fact]
    public void testFoundInSettings()
    {
        global::Xunit.Assert.True(SettingsIndex.find("gradient").contains((__swiftArg3_0) => (__swiftArg3_0.id == "note.spaceGradient")));
        global::Xunit.Assert.True(SettingsIndex.find("space colour").contains((__swiftArg4_0) => (__swiftArg4_0.id == "note.spaceGradient")));
    }
}
