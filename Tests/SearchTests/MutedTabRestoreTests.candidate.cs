// Generated from Tests/SearchTests/MutedTabRestoreTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class MutedTabRestoreTests
{
    [global::Xunit.Fact]
    public void testReopenedTabsKeepMutedAndUnmutedState()
    {
        withBrowser((browser, tabs) => { tabs[1].toggleMute(); browser.close(tabs[1]); browser.reopen(); var muted = (browser.tabs.first((__swiftArg1_0) => (__swiftArg1_0.address == tabs[1].address)) ?? throw new global::Xunit.Sdk.XunitException("Expected a value.")); global::Xunit.Assert.True(muted.muted); browser.close((browser.tabs.first((__swiftArg2_0) => (__swiftArg2_0.address == tabs[2].address)) ?? throw new global::Xunit.Sdk.XunitException("Expected a value."))); browser.reopen(); var unmuted = (browser.tabs.first((__swiftArg3_0) => (__swiftArg3_0.address == tabs[2].address)) ?? throw new global::Xunit.Sdk.XunitException("Expected a value.")); global::Xunit.Assert.False(unmuted.muted); });
    }

    [global::Xunit.Fact]
    public void testClosedGroupKeepsMutedTabState()
    {
        withBrowser((browser, tabs) => { browser.prefs.usesTabGroups = true; tabs[2].toggleMute(); var group = browser.addTabGroup(containing: tabs[1]); browser.move(tabs[2], toGroup: group); browser.closeTabGroup(group); browser.reopen(); var unmuted = (browser.tabs.first((__swiftArg4_0) => (__swiftArg4_0.address == tabs[1].address)) ?? throw new global::Xunit.Sdk.XunitException("Expected a value.")); var muted = (browser.tabs.first((__swiftArg5_0) => (__swiftArg5_0.address == tabs[2].address)) ?? throw new global::Xunit.Sdk.XunitException("Expected a value.")); global::Xunit.Assert.False(unmuted.muted); global::Xunit.Assert.True(muted.muted); });
    }

    private void withBrowser(Action<Browser, List<Tab>> body)
    {
        var browser = makeBrowser();
        var groups = browser.prefs.usesTabGroups;
        try
        {
            browser.prefs.usesTabGroups = false;
            body(browser, browser.tabs);
        }
        finally
        {
            browser.closeAll();
            browser.prefs.usesTabGroups = groups;
        }
    }

    private bool? savedMute(Browser browser, Uri? address)
    {
        return savedShape(browser).tabs.first((__swiftArg8_0) => (__swiftArg8_0.url == address?.absoluteString))?.muted;
    }

    private Session.Shape sessionShape(List<Dictionary<string, Any>> tabs, long active)
    {
        Dictionary<string, Any> @object = new Dictionary<string, Any> { ["tabs"] = tabs, ["active"] = active };
        return new JSONDecoder().decode(Session.Shape.self, from: JSONSerialization.data(withJSONObject: @object));
    }
}
