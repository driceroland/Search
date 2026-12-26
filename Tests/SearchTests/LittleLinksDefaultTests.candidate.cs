// Generated from Tests/SearchTests/LittleLinksDefaultTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class LittleLinksDefaultTests
{
    private string suite = "";

    private UserDefaults store;

    [global::Xunit.Fact]
    public void testANewInstallGetsSmallWindows()
    {
        Preferences.settleLittleLinks(@in: store);
        ((Action)(() => { var __swiftActual1 = little; var __swiftExpected1 = true; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
    }

    [global::Xunit.Fact]
    public void testAChoiceMadeStands()
    {
        store.set(true, forKey: "welcomed");
        store.set(true, forKey: Preferences.littleKey);
        Preferences.settleLittleLinks(@in: store);
        ((Action)(() => { var __swiftActual2 = little; var __swiftExpected2 = true; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
        store.removePersistentDomain(forName: suite);
        store.set(false, forKey: Preferences.littleKey);
        Preferences.settleLittleLinks(@in: store);
        ((Action)(() => { var __swiftActual3 = little; var __swiftExpected3 = false; global::Xunit.Assert.Equal(__swiftExpected3, __swiftActual3); }))();
    }

    [global::Xunit.Fact]
    public void testSettledOnceForANewInstall()
    {
        Preferences.settleLittleLinks(@in: store);
        store.set(true, forKey: "welcomed");
        store.set(false, forKey: "passkeys.for");
        Preferences.settleLittleLinks(@in: store);
        ((Action)(() => { var __swiftActual4 = little; var __swiftExpected4 = true; global::Xunit.Assert.Equal(__swiftExpected4, __swiftActual4); }))();
    }
}
