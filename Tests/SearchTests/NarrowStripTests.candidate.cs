// Generated from Tests/SearchTests/NarrowStripTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class NarrowStripTests
{
    private List<(string, Any?)> saved = new List<(string, Any?)> {  };

    [global::Xunit.Fact]
    public void testOnForEveryoneAndASwitch()
    {
        global::Xunit.Assert.True(new Preferences().narrowsToIcons);
        Store.settings.set(false, forKey: "sidebar.narrowIcons");
        global::Xunit.Assert.False((new Preferences().narrowsToIcons), "an off line is followed");
        Retired.honoured = false;
        try
        {
            global::Xunit.Assert.False((new Preferences().narrowsToIcons), "a switch, not a retired line");
            global::Xunit.Assert.False(Retired.switches.contains((__swiftArg1_0) => (__swiftArg1_0.key == "sidebar.narrowIcons")));
            var row = SettingsIndex.items.first((__swiftArg2_0) => (__swiftArg2_0.id == "sidebar.narrowIcons"));
            ((Action)(() => { var __swiftActual3 = row?.advanced; var __swiftExpected3 = true; global::Xunit.Assert.Equal(__swiftExpected3, __swiftActual3); }))();
            ((Action)(() => { var __swiftActual4 = row?.findOnly; var __swiftExpected4 = false; global::Xunit.Assert.Equal(__swiftExpected4, __swiftActual4); }))();
            ((Action)(() => { var __swiftActual5 = row?.within; var __swiftExpected5 = "window.column"; global::Xunit.Assert.Equal(__swiftExpected5, __swiftActual5); }))();
            Store.settings.removeObject(forKey: "sidebar.narrowIcons");
            var prefs = new Preferences();
            prefs.sideWidth = (Metrics.sideMin - 30);
            ((Action)(() => { var __swiftActual6 = prefs.columnWidth; var __swiftExpected6 = Metrics.sideMin; global::Xunit.Assert.Equal(__swiftExpected6, __swiftActual6); }))();
        }
        finally
        {
            Retired.honoured = true;
        }
    }

    [global::Xunit.Fact]
    public void testBackForwardAndReloadInTheStripIsASwitch()
    {
        Store.settings.removeObject(forKey: "sidebar.narrowIcons.helm");
        try
        {
            global::Xunit.Assert.False(new Preferences().stripHelm);
            var prefs = new Preferences();
            prefs.stripHelm = true;
            global::Xunit.Assert.True((new Preferences().stripHelm), "kept");
            var row = (SettingsIndex.items.first((__swiftArg7_0) => (__swiftArg7_0.id == "sidebar.narrowIcons.helm")) ?? throw new global::Xunit.Sdk.XunitException("Expected a value."));
            ((Action)(() => { var __swiftActual8 = row.keys; var __swiftExpected8 = new[] { "sidebar.narrowIcons.helm" }; global::Xunit.Assert.Equal(__swiftExpected8, __swiftActual8); }))();
            ((Action)(() => { var __swiftActual9 = row.within; var __swiftExpected9 = "window.column"; global::Xunit.Assert.Equal(__swiftExpected9, __swiftActual9); }))();
            global::Xunit.Assert.True(row.advanced);
            prefs.narrowsToIcons = true;
            prefs.sideIcons = false;
            ((Action)(() => { var __swiftActual10 = SettingsIndex.applies(row, prefs); var __swiftExpected10 = ((!prefs.toolbar) && (prefs.helmDoors > 0)); global::Xunit.Assert.Equal(__swiftExpected10, __swiftActual10); }))();
            prefs.sideIcons = true;
            global::Xunit.Assert.False((SettingsIndex.applies(row, prefs)), "icons only has them already");
            prefs.sideIcons = false;
            prefs.narrowsToIcons = false;
            global::Xunit.Assert.False((SettingsIndex.applies(row, prefs)), "no strip to put them in");
        }
        finally
        {
            Store.settings.removeObject(forKey: "sidebar.narrowIcons.helm");
        }
    }

    [global::Xunit.Fact]
    public void testNeverUnderTheLineWithTitles()
    {
        var prefs = new Preferences();
        prefs.narrowsToIcons = true;
        prefs.sideWidth = (Metrics.sideMin - 30);
        ((Action)(() => { var __swiftActual11 = prefs.columnWidth; var __swiftExpected11 = Metrics.sideMin; global::Xunit.Assert.Equal(__swiftExpected11, __swiftActual11); }))();
        prefs.sideWidth = 300;
        ((Action)(() => { var __swiftActual12 = prefs.columnWidth; var __swiftExpected12 = 300; global::Xunit.Assert.Equal(__swiftExpected12, __swiftActual12); }))();
    }

    [global::Xunit.Fact]
    public void testNarrowedIsTheStripAndKeepsTheWidthForLater()
    {
        var prefs = new Preferences();
        prefs.narrowsToIcons = true;
        prefs.sideWidth = 260;
        prefs.narrowed = true;
        global::Xunit.Assert.True(prefs.narrowStrip);
        global::Xunit.Assert.True(prefs.iconColumn);
        ((Action)(() => { var __swiftActual13 = prefs.columnWidth; var __swiftExpected13 = Metrics.iconColumn; global::Xunit.Assert.Equal(__swiftExpected13, __swiftActual13); }))();
        global::Xunit.Assert.True((new Preferences().narrowStrip), "still a strip after a relaunch");
        prefs.narrowed = false;
        ((Action)(() => { var __swiftActual14 = prefs.columnWidth; var __swiftExpected14 = 260; global::Xunit.Assert.Equal(__swiftExpected14, __swiftActual14); }))();
    }

    [global::Xunit.Fact]
    public void testIconsOnlyIsNotTheStrip()
    {
        var prefs = new Preferences();
        prefs.narrowsToIcons = true;
        prefs.narrowed = true;
        prefs.sideIcons = true;
        global::Xunit.Assert.False((prefs.narrowStrip), "icons only keeps back, forward and reload");
        global::Xunit.Assert.True(prefs.iconColumn);
        prefs.sideIcons = false;
        prefs.sidebar = false;
        global::Xunit.Assert.False(prefs.narrowStrip);
        global::Xunit.Assert.False(prefs.iconColumn);
    }
}
