// Generated from Tests/SearchTests/NewTabAndEscapeTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class NewTabAndEscapeTests
{
    private Func<Browser, List<Tab>> blanks
    {
        get
        {
            return (__swiftArg1_0) => __swiftArg1_0.tabs.filter((__swiftArg2_0) => ((__swiftArg2_0.pin == null) && __swiftArg2_0.isBlank));
        }
    }

    [global::Xunit.Fact]
    public void testBothSwitchesAreOffByDefault()
    {
        Store.settings.removeObject(forKey: "tabs.newEveryTime");
        Store.settings.removeObject(forKey: "keys.escapeStops");
        var prefs = new Preferences();
        global::Xunit.Assert.False(prefs.newTabEveryTime);
        global::Xunit.Assert.False(prefs.escapeStopsLoading);
    }
}
