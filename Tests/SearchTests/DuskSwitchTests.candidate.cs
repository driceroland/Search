// Generated from Tests/SearchTests/DuskSwitchTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class DuskSwitchTests
{
    private List<(string, Any?)> saved = new List<(string, Any?)> {  };

    [global::Xunit.Fact]
    public void testTakenBackOnADarkSiteLetsGo()
    {
        global::Xunit.Assert.True(Dusk.letsGoUnsure(dusked: true, shy: false, native: true));
        global::Xunit.Assert.False((Dusk.letsGoUnsure(dusked: false, shy: false, native: true)), "not darkened: looked at as before");
        global::Xunit.Assert.False((Dusk.letsGoUnsure(dusked: true, shy: false, native: false)), "measured light: stays darkened");
        global::Xunit.Assert.False((Dusk.letsGoUnsure(dusked: true, shy: false, native: null)), "not measured yet: looked at");
        global::Xunit.Assert.False((Dusk.letsGoUnsure(dusked: true, shy: true, native: true)), "a private tab's ⇧⌘D is its own");
    }
}
