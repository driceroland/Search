// Generated from Tests/SearchTests/PinSlashTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class PinSlashTests
{
    [global::Xunit.Fact]
    public void testOffByDefault()
    {
        var saved = Store.settings.@object(forKey: "pins.slash");
        try
        {
            Store.settings.removeObject(forKey: "pins.slash");
            global::Xunit.Assert.False(new Preferences().pinSlash);
            global::Xunit.Assert.True((Store.settings.@object(forKey: "pins.slash")) is null, "nothing written for the default");
            new Preferences().pinSlash = true;
            global::Xunit.Assert.True((new Preferences().pinSlash), "turned on, it stays on");
        }
        finally
        {
            Store.settings.set(saved, forKey: "pins.slash");
        }
    }

    [global::Xunit.Fact]
    public void testItsRowInSettings()
    {
        var item = (SettingsIndex.item("pins.slash") ?? throw new global::Xunit.Sdk.XunitException("Expected a value."));
        ((Action)(() => { var __swiftActual1 = item.keys; var __swiftExpected1 = new[] { "pins.slash" }; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
        ((Action)(() => { var __swiftActual2 = item.within; var __swiftExpected2 = "pins.clicks"; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
        global::Xunit.Assert.True(item.advanced);
        foreach (var words in new[] { "slash", "arc pinned row" })
        {
            global::Xunit.Assert.True((SettingsIndex.find(words).contains((__swiftArg3_0) => (__swiftArg3_0.id == "pins.slash"))), words);
        }
        var prefs = new Preferences();
        var before = (prefs.sidebar, prefs.listsPins);
        try
        {
            (prefs.sidebar, prefs.listsPins) = (true, true);
            global::Xunit.Assert.True(SettingsIndex.applies(item, prefs));
            prefs.listsPins = false;
            global::Xunit.Assert.False(SettingsIndex.applies(item, prefs));
        }
        finally
        {
            (prefs.sidebar, prefs.listsPins) = before;
        }
    }

    [global::Xunit.Fact]
    public void testWhichPinsAreAway()
    {
        var home = (new URL(@string: "https://example.com/inbox") ?? throw new global::Xunit.Sdk.XunitException("Expected a value."));
        var tab = new Tab(bench: true);
        tab.restore(url: (new URL(@string: "https://example.com/inbox/42") ?? throw new global::Xunit.Sdk.XunitException("Expected a value.")), title: "Forty-two");
        global::Xunit.Assert.False((PinIconHome.wandered(tab)), "not a pin");
        tab.pin = "E";
        tab.home = home;
        global::Xunit.Assert.False((PinIconHome.wandered(tab)), "a square wears no title to set apart");
        tab.listed = true;
        global::Xunit.Assert.True(PinIconHome.wandered(tab));
        tab.restore(url: (new URL(@string: "https://example.com/inbox/") ?? throw new global::Xunit.Sdk.XunitException("Expected a value.")), title: "Inbox");
        global::Xunit.Assert.False((PinIconHome.wandered(tab)), "home, give or take a trailing slash");
    }
}
