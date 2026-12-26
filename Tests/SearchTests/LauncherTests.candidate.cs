// Generated from Tests/SearchTests/LauncherTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class LauncherTests
{
    [global::Xunit.Fact]
    public void testOffUntilAskedForAndNoKeyTaken()
    {
        var prefs = new Preferences();
        global::Xunit.Assert.False(prefs.launcher);
        global::Xunit.Assert.Null(prefs.launcherKey);
    }

    [global::Xunit.Fact]
    public void testChosenKeyIsKeptAndTakenAway()
    {
        var prefs = new Preferences();
        prefs.launcher = true;
        prefs.launcherKey = new LauncherKey(combo: new KeyCombo("k", option: true), code: 40);
        var again = new Preferences();
        global::Xunit.Assert.True(again.launcher);
        ((Action)(() => { var __swiftActual1 = again.launcherKey; var __swiftExpected1 = new LauncherKey(combo: new KeyCombo("k", option: true), code: 40); global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
        prefs.launcherKey = null;
        global::Xunit.Assert.Null(new Preferences().launcherKey);
        global::Xunit.Assert.Null(Store.settings.data(forKey: "launcher.key"));
    }

    [global::Xunit.Fact]
    public void testAnUnreadableKeyIsNone()
    {
        Store.settings.set(new Data("not a key".utf8), forKey: "launcher.key");
        global::Xunit.Assert.Null(new Preferences().launcherKey);
    }

    [global::Xunit.Fact]
    public void testOfferedKeyIsShiftCommandSpaceAndOursToGive()
    {
        ((Action)(() => { var __swiftActual2 = LauncherKey.suggested.combo.display; var __swiftExpected2 = "⇧⌘Space"; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
        ((Action)(() => { var __swiftActual3 = LauncherKey.suggested.code; var __swiftExpected3 = checked((ushort)(kVK_Space)); global::Xunit.Assert.Equal(__swiftExpected3, __swiftActual3); }))();
        global::Xunit.Assert.True(LauncherKey.suggested.combo.isUsable);
        global::Xunit.Assert.False(KeyCombo.isReserved(LauncherKey.suggested.combo));
        global::Xunit.Assert.True(LauncherKey.allows(LauncherKey.suggested.combo));
        global::Xunit.Assert.False(LauncherKey.allows(new KeyCombo("space")));
        global::Xunit.Assert.True(KeyCombo.isBrowserOnly(new KeyCombo("space")));
    }

    [global::Xunit.Fact]
    public void testCarbonGetsTheModifiersHeld()
    {
        ((Action)(() => { var __swiftActual4 = HotKey.modifiers(of: LauncherKey.suggested.combo); var __swiftExpected4 = checked((uint)((cmdKey | shiftKey))); global::Xunit.Assert.Equal(__swiftExpected4, __swiftActual4); }))();
        ((Action)(() => { var __swiftActual5 = HotKey.modifiers(of: new KeyCombo("k", command: false, option: true, control: true)); var __swiftExpected5 = checked((uint)((optionKey | controlKey))); global::Xunit.Assert.Equal(__swiftExpected5, __swiftActual5); }))();
        ((Action)(() => { var __swiftActual6 = HotKey.modifiers(of: new KeyCombo("f5", command: false)); var __swiftExpected6 = 0; global::Xunit.Assert.Equal(__swiftExpected6, __swiftActual6); }))();
    }

    [global::Xunit.Fact]
    public void testKeyStandsAsideOnlyWithAWindowOfSearchInFront()
    {
        global::Xunit.Assert.True(Launcher.standsAside(active: true, windowShowing: true));
        global::Xunit.Assert.False(Launcher.standsAside(active: true, windowShowing: false));
        global::Xunit.Assert.False(Launcher.standsAside(active: false, windowShowing: true));
        global::Xunit.Assert.False(Launcher.standsAside(active: false, windowShowing: false));
    }

    [global::Xunit.Fact]
    public void testKeyStaysTheLaunchersInSearchForASmallWindow()
    {
        global::Xunit.Assert.False(Launcher.standsAside(active: true, windowShowing: true, little: true));
        global::Xunit.Assert.False(Launcher.standsAside(active: true, windowShowing: false, little: true));
        global::Xunit.Assert.False(Launcher.standsAside(active: false, windowShowing: true, little: true));
        global::Xunit.Assert.True(Launcher.standsAside(active: true, windowShowing: true, little: false));
    }

    [global::Xunit.Fact]
    public void testAlsoWithSearchInFrontIsOffUnlessTurnedOn()
    {
        global::Xunit.Assert.False(new Preferences().launcherInSearch);
        var prefs = Shared.prefs;
        var saved = (prefs.launcher, prefs.launcherKey, prefs.launcherLittle, prefs.launcherInSearch);
        try
        {
            prefs.launcherLittle = false;
            prefs.launcherInSearch = true;
            global::Xunit.Assert.True((new Preferences().launcherInSearch), "kept");
            global::Xunit.Assert.False(Launcher.standsAside(active: true, windowShowing: true, little: (prefs.launcherLittle || prefs.launcherInSearch)));
            global::Xunit.Assert.True(SettingsIndex.find("also with search in front").contains((__swiftArg7_0) => ((__swiftArg7_0.id == "launcher.inSearch") && (__swiftArg7_0.within == "launcher.on"))));
        }
        finally
        {
            (prefs.launcher, prefs.launcherKey, prefs.launcherLittle, prefs.launcherInSearch) = saved;
        }
    }
}
