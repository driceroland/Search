// Generated from Tests/SearchTests/SpaceWashTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class SpaceWashTests
{
    [global::Xunit.Fact]
    public void testNoColourNoWash()
    {
        global::Xunit.Assert.Null(Spaces.wash(null, dark: false));
        global::Xunit.Assert.Null(Spaces.wash(0, dark: false));
        global::Xunit.Assert.Null(Spaces.wash(0, dark: true));
        global::Xunit.Assert.Null(Spaces.wash(Spaces.colours.count, dark: false));
        global::Xunit.Assert.Null(Spaces.wash((-1), dark: true));
    }
}
