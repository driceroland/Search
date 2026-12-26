// Generated from Tests/SearchTests/SidebarDefaultTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class SidebarDefaultTests
{
    private string suite = "";

    private UserDefaults store;

    [global::Xunit.Fact]
    public void testFreshInstallGetsTheColumnAndWritesNoLine()
    {
        global::Xunit.Assert.True(launch());
        global::Xunit.Assert.Null(store.@object(forKey: "sidebar"));
        global::Xunit.Assert.True(store.@bool(forKey: SidebarDefault.settledKey));
    }

    [global::Xunit.Fact]
    public void testFreshInstallKeepsTheColumnAtItsSecondLaunch()
    {
        global::Xunit.Assert.True(launch());
        store.set(true, forKey: "welcomed");
        store.set("{{0, 0}, {1200, 800}}", forKey: "NSWindow Frame search");
        global::Xunit.Assert.True(launch(ranBefore: true));
        global::Xunit.Assert.Null(store.@object(forKey: "sidebar"));
    }

    [global::Xunit.Fact]
    public void testAChoiceAlreadyMadeIsLeftAlone()
    {
        store.set(true, forKey: "welcomed");
        store.set(true, forKey: "sidebar");
        global::Xunit.Assert.True(launch(ranBefore: true));
        store.removePersistentDomain(forName: suite);
        store.set(true, forKey: "welcomed");
        store.set(false, forKey: "sidebar");
        global::Xunit.Assert.False(launch(ranBefore: true));
    }

    [global::Xunit.Fact]
    public void testTheOldMannerLineStillDecides()
    {
        store.set("side", forKey: "manner");
        global::Xunit.Assert.True(launch(ranBefore: true));
        global::Xunit.Assert.Null(store.@object(forKey: "sidebar"));
        store.removePersistentDomain(forName: suite);
        store.set("strip", forKey: "manner");
        global::Xunit.Assert.False(launch(ranBefore: true));
        global::Xunit.Assert.Null(store.@object(forKey: "sidebar"));
    }

    [global::Xunit.Fact]
    public void testTestWorldsKeepTabsAcrossTheTopAndWriteNothing()
    {
        global::Xunit.Assert.False(launch(testing: true));
        store.set(true, forKey: "welcomed");
        store.removeObject(forKey: SidebarDefault.settledKey);
        global::Xunit.Assert.False(launch(testing: true, ranBefore: true));
        global::Xunit.Assert.Null(store.@object(forKey: "sidebar"));
    }
}
