// Generated from Tests/SearchTests/PinFoldersTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class PinFoldersTests
{
    private PinDef def(string letter, Guid? folder = null)
    {
        return new PinDef(id: Guid.NewGuid(), letter: letter, home: $"https://{(letter.lowercased())}.example/", title: letter, name: null, listed: true, folder: folder);
    }

    private PinFolder folder(string name, Guid? @in = null, bool collapsed = false)
    {
        return new PinFolder(id: Guid.NewGuid(), name: name, parent: @in, collapsed: collapsed);
    }

    [global::Xunit.Fact]
    public void testOpenPinsUnderAFoldedFolderIsOffAndALineOfThePeekRow()
    {
        string key = "pins.folderKeepsOpen";
        var saved = Store.settings.@object(forKey: key);
        try
        {
            Store.settings.removeObject(forKey: key);
            global::Xunit.Assert.False(new Preferences().folderKeepsOpen);
            global::Xunit.Assert.True((Store.settings.@object(forKey: key)) is null, "nothing written for the default");
            new Preferences().folderKeepsOpen = true;
            global::Xunit.Assert.True((new Preferences().folderKeepsOpen), "turned on, it stays on");
            var line = (SettingsIndex.item(key) ?? throw new global::Xunit.Sdk.XunitException("Expected a value."));
            ((Action)(() => { var __swiftActual2 = line.keys; var __swiftExpected2 = new[] { key }; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
            ((Action)(() => { var __swiftActual3 = line.within; var __swiftExpected3 = "pins.folderPeek"; global::Xunit.Assert.Equal(__swiftExpected3, __swiftActual3); }))();
            global::Xunit.Assert.True(SettingsIndex.find("open pins folded folder").contains((__swiftArg4_0) => (__swiftArg4_0.id == key)));
        }
        finally
        {
            Store.settings.set(saved, forKey: key);
        }
    }
}
