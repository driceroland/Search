// Generated from Tests/SearchTests/GroupPeekTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class GroupPeekTests
{
    private List<Browser> browsers = new List<Browser> {  };

    private Action? restorePreferences;

    [global::Xunit.Fact]
    public void testRenamingAGroupRefuses()
    {
        var browser = makeBrowser();
        browser.prefs.pinFolderPeek = true;
        var group = browser.addTabGroup(containing: (browser.tabs.last ?? throw new global::Xunit.Sdk.XunitException("Expected a value.")));
        browser.toggleTabGroup(group);
        browser.editingGroupID = group;
        ((Action)(() => { var __swiftActual1 = FolderPeek.refusal(group, @in: browser); var __swiftExpected1 = "being renamed"; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
    }

    [global::Xunit.Fact]
    public void testNoPeekForAGoneGroup()
    {
        var browser = makeBrowser();
        browser.prefs.pinFolderPeek = true;
        ((Action)(() => { var __swiftActual2 = FolderPeek.refusal(Guid.NewGuid(), @in: browser); var __swiftExpected2 = "not a folded folder"; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
    }
}
