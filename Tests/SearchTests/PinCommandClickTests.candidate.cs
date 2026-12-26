// Generated from Tests/SearchTests/PinCommandClickTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class PinCommandClickTests
{
    private Browser browser;

    private Tab pin(Uri home, Uri? current = null, bool listed = false)
    {
        if ((browser.tabs.count == 1) && browser.tabs[0].isBlank)
        {
            var tab = browser.tabs[0];
            tab.setAddressOptimistically((current ?? home));
            tab.pin = "E";
            tab.pinID = Guid.NewGuid();
            tab.home = home;
            tab.listed = listed;
            return tab;
        }
        var tab = new Tab(configuration: Web.configuration(space: browser.spaceID));
        tab.setAddressOptimistically((current ?? home));
        tab.pin = "E";
        tab.pinID = Guid.NewGuid();
        tab.home = home;
        tab.listed = listed;
        browser.prepare(tab);
        browser.insert(tab, at: browser.pinnedCount);
        return tab;
    }

    [global::Xunit.Fact]
    public void testCommandClickWanderedPinCarriesPinFolderAndClearsOnMovedTab()
    {
        var tab = pin(home: home, current: article, listed: true);
        var folderID = Guid.NewGuid();
        tab.pinFolder = folderID;
        tab.name = "Custom Name";
        browser.select(tab);
        browser.commandClickPin(tab);
        ((Action)(() => { var __swiftActual10 = browser.pinnedCount; var __swiftExpected10 = 1; global::Xunit.Assert.Equal(__swiftExpected10, __swiftActual10); }))();
        ((Action)(() => { var __swiftActual11 = browser.tabs.count; var __swiftExpected11 = 2; global::Xunit.Assert.Equal(__swiftExpected11, __swiftActual11); }))();
        var freshPin = browser.tabs[0];
        ((Action)(() => { var __swiftActual12 = freshPin.pinFolder; var __swiftExpected12 = folderID; global::Xunit.Assert.Equal(__swiftExpected12, __swiftActual12); }))();
        ((Action)(() => { var __swiftActual13 = freshPin.name; var __swiftExpected13 = "Custom Name"; global::Xunit.Assert.Equal(__swiftExpected13, __swiftActual13); }))();
        var looseTab = browser.tabs[1];
        global::Xunit.Assert.Null(looseTab.pinFolder);
        global::Xunit.Assert.Null(looseTab.name);
    }
}
