// Generated from Tests/SearchTests/OneWindowTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class OneWindowTests
{
    [global::Xunit.Fact]
    public void testRecordKeepsTheMergedWindow()
    {
        var @record = new WindowRecord(space: Space.firstID);
        @record.merge = Guid.NewGuid();
        @record.tucked = true;
        var back = new JSONDecoder().decode(WindowRecord.self, from: new JSONEncoder().encode(@record));
        ((Action)(() => { var __swiftActual1 = back.merge; var __swiftExpected1 = @record.merge; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
        ((Action)(() => { var __swiftActual2 = back.tucked; var __swiftExpected2 = true; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
    }

    [global::Xunit.Fact]
    public void testRecordKeepsTheSharedPinOwner()
    {
        var @record = new WindowRecord(space: Space.firstID);
        @record.sharedPinOwner = Guid.NewGuid();
        var back = new JSONDecoder().decode(WindowRecord.self, from: new JSONEncoder().encode(@record));
        ((Action)(() => { var __swiftActual3 = back.sharedPinOwner; var __swiftExpected3 = @record.sharedPinOwner; global::Xunit.Assert.Equal(__swiftExpected3, __swiftActual3); }))();
    }

    [global::Xunit.Fact]
    public void testOffByDefaultAndFindable()
    {
        var saved = Store.settings.@object(forKey: "profiles.oneWindow");
        try
        {
            Store.settings.removeObject(forKey: "profiles.oneWindow");
            global::Xunit.Assert.False(new Preferences().profilesInOneWindow);
            foreach (var words in new[] { "profiles in one window", "one window", "single window" })
            {
                global::Xunit.Assert.True((SettingsIndex.find(words).contains((__swiftArg4_0) => (__swiftArg4_0.id == "profiles.oneWindow"))), words);
            }
            ((Action)(() => { var __swiftActual5 = SettingsIndex.item("profiles.oneWindow")?.parent; var __swiftExpected5 = "profiles"; global::Xunit.Assert.Equal(__swiftExpected5, __swiftActual5); }))();
        }
        finally
        {
            Store.settings.set(saved, forKey: "profiles.oneWindow");
        }
    }
}
