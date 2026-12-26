// Generated from Tests/SearchTests/SyncDefaultTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class SyncDefaultTests
{
    private string suite = "";

    private UserDefaults store;

    private (bool sync, bool handoff) starts(bool ranBefore = false)
    {
        SyncDefault.settle(store, ranBefore: ranBefore);
        return SyncDefault.starts(@new: SyncDefault.isNew(store), welcomed: store.@bool(forKey: "welcomed"), syncOn: store.@bool(forKey: ICloudSync.onKey), handoffOn: store.@bool(forKey: "handoff"));
    }

    [global::Xunit.Fact]
    public void testAFreshInstallStartsWithBothOn()
    {
        global::Xunit.Assert.True((starts() == (true, true)));
        ((Action)(() => { var __swiftActual1 = store.@string(forKey: SyncDefault.key); var __swiftExpected1 = SyncDefault.@new; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
        global::Xunit.Assert.Null(store.@object(forKey: ICloudSync.onKey));
        global::Xunit.Assert.Null(store.@object(forKey: "handoff"));
    }

    [global::Xunit.Fact]
    public void testAnInstallFromBeforeIsExistingByItsFolderAlone()
    {
        SyncDefault.settle(store, ranBefore: true);
        global::Xunit.Assert.False(SyncDefault.isNew(store));
    }

    [global::Xunit.Fact]
    public void testSettledOnceAndForAll()
    {
        store.set(true, forKey: "passkeys.for");
        SyncDefault.settle(store, ranBefore: false);
        store.removeObject(forKey: "passkeys.for");
        SyncDefault.settle(store, ranBefore: false);
        global::Xunit.Assert.False(SyncDefault.isNew(store));
    }

    [global::Xunit.Fact]
    public void testExistingWithSyncOffStaysOff()
    {
        store.set(true, forKey: "welcomed");
        store.set(true, forKey: "passkeys.for");
        global::Xunit.Assert.True((starts(ranBefore: true) == (false, false)));
        var icloud = sync();
        global::Xunit.Assert.False(icloud.on);
        global::Xunit.Assert.False(icloud.isScheduled);
        global::Xunit.Assert.Null(store.@object(forKey: ICloudSync.onKey));
        var prefs = Shared.prefs;
        var handoff = prefs.handoff;
        try
        {
            prefs.handoff = false;
            SyncDefault.welcomeLeft(sync: false, handoff: false, prefs: prefs, icloud: icloud);
            global::Xunit.Assert.False(icloud.on);
            global::Xunit.Assert.False(prefs.handoff);
        }
        finally
        {
            prefs.handoff = handoff;
        }
    }
}
