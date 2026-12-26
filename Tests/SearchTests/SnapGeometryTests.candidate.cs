// Generated from Tests/SearchTests/SnapGeometryTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class SnapGeometryTests
{
    [global::Xunit.Fact]
    public void testAWholePageIsDrawnAtTheScreensScale()
    {
        var drawn = SnapGeometry.raster(new CGSize(width: 1180, height: 5040), backing: 2);
        ((Action)(() => { var __swiftActual2 = drawn?.size; var __swiftExpected2 = new CGSize(width: 1180, height: 5040); global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
        ((Action)(() => { var __swiftActual3 = drawn?.scale; var __swiftExpected3 = 2; global::Xunit.Assert.Equal(__swiftExpected3, __swiftActual3); }))();
        ((Action)(() => { var __swiftActual4 = drawn?.cropped; var __swiftExpected4 = false; global::Xunit.Assert.Equal(__swiftExpected4, __swiftActual4); }))();
    }
}

public sealed class SnapCopyOnlyTests
{
    [global::Xunit.Fact]
    public void testOffUnlessAskedForAndAChoiceStands()
    {
        string key = "pages.capture.copyOnly";
        var saved = Store.settings.@object(forKey: key);
        try
        {
            Store.settings.removeObject(forKey: key);
            global::Xunit.Assert.False(new Preferences().copiesCapturesOnly);
            global::Xunit.Assert.True((Store.settings.@object(forKey: key)) is null, "nothing written just for reading it");
            Store.settings.set(true, forKey: key);
            global::Xunit.Assert.True(new Preferences().copiesCapturesOnly);
        }
        finally
        {
            Store.settings.set(saved, forKey: key);
        }
    }

    [global::Xunit.Fact]
    public void testCopyOnlyNamesNoFile()
    {
        var folder = new URL(fileURLWithPath: new NSTemporaryDirectory()).appendingPathComponent($"snap-copy-only-{(Guid.NewGuid().uuidString)}");
        var date = new Date(timeIntervalSince1970: 0);
        global::Xunit.Assert.Null(SnapGeometry.@file(copyOnly: true, @in: folder, at: date));
        var @file = (SnapGeometry.@file(copyOnly: false, @in: folder, at: date) ?? throw new global::Xunit.Sdk.XunitException("Expected a value."));
        ((Action)(() => { var __swiftActual7 = @file.deletingLastPathComponent().path; var __swiftExpected7 = folder.path; global::Xunit.Assert.Equal(__swiftExpected7, __swiftActual7); }))();
        ((Action)(() => { var __swiftActual8 = @file.lastPathComponent; var __swiftExpected8 = SnapGeometry.fileName(date); global::Xunit.Assert.Equal(__swiftExpected8, __swiftActual8); }))();
    }

    [global::Xunit.Fact]
    public void testTheRowSitsUnderCapturePages()
    {
        var row = (SettingsIndex.item("pages.capture.copyOnly") ?? throw new global::Xunit.Sdk.XunitException("Expected a value."));
        ((Action)(() => { var __swiftActual9 = row.within; var __swiftExpected9 = "pages.extras"; global::Xunit.Assert.Equal(__swiftExpected9, __swiftActual9); }))();
        global::Xunit.Assert.True(row.advanced);
        ((Action)(() => { var __swiftActual10 = row.group; var __swiftExpected10 = "pages"; global::Xunit.Assert.Equal(__swiftExpected10, __swiftActual10); }))();
        ((Action)(() => { var __swiftActual11 = row.keys; var __swiftExpected11 = new[] { "pages.capture.copyOnly" }; global::Xunit.Assert.Equal(__swiftExpected11, __swiftActual11); }))();
        var prefs = new Preferences();
        var captures = prefs.capturesPages;
        try
        {
            prefs.capturesPages = false;
            global::Xunit.Assert.False((SettingsIndex.applies(row, prefs)), "nothing to copy with Capture pages off");
            prefs.capturesPages = true;
            global::Xunit.Assert.True(SettingsIndex.applies(row, prefs));
        }
        finally
        {
            prefs.capturesPages = captures;
        }
    }
}
