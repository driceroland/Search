// Generated from Tests/SearchTests/PinNumberBackTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class PinNumberBackTests
{
    [global::Xunit.Fact]
    public void testAlwaysOn()
    {
        var saved = Store.settings.@object(forKey: "pins.numberBack");
        try
        {
            Store.settings.removeObject(forKey: "pins.numberBack");
            global::Xunit.Assert.True(new Preferences().pinNumberGoesBack);
            Store.settings.set(false, forKey: "pins.numberBack");
            global::Xunit.Assert.True(new Preferences().pinNumberGoesBack);
        }
        finally
        {
            Store.settings.set(saved, forKey: "pins.numberBack");
        }
    }
}
