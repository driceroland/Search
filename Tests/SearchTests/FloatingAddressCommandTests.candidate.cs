// Generated from Tests/SearchTests/FloatingAddressCommandTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class FloatingAddressCommandTests
{
    [global::Xunit.Fact]
    public void testTheOptionIsOffByDefaultAndBelongsToTheAddressBarSetting()
    {
        string key = "address.floatingOnCommand";
        var saved = Store.settings.@object(forKey: key);
        var savedBar = Store.settings.@object(forKey: "address.shown");
        try
        {
            Store.settings.removeObject(forKey: key);
            var prefs = new Preferences();
            global::Xunit.Assert.False(prefs.floatingAddressOnCommand);
            var item = (SettingsIndex.item(key) ?? throw new global::Xunit.Sdk.XunitException("Expected a value."));
            ((Action)(() => { var __swiftActual1 = item.within; var __swiftExpected1 = "address.shown"; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
            global::Xunit.Assert.True(SettingsIndex.find("floating address").contains((__swiftArg2_0) => (__swiftArg2_0.id == key)));
            prefs.addressLine = false;
            global::Xunit.Assert.False(SettingsIndex.applies(item, prefs));
            prefs.addressLine = true;
            global::Xunit.Assert.True(SettingsIndex.applies(item, prefs));
            prefs.floatingAddressOnCommand = true;
            global::Xunit.Assert.True(new Preferences().floatingAddressOnCommand);
            prefs.floatingAddressOnCommand = false;
            global::Xunit.Assert.False(new Preferences().floatingAddressOnCommand);
        }
        finally
        {
            Store.settings.set(saved, forKey: key);
            Store.settings.set(savedBar, forKey: "address.shown");
        }
    }
}
