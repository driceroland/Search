// Generated from Tests/SearchTests/TabGroupWindowShimTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class TabGroupWindowShimTests
{
    [global::Xunit.Fact]
    public void testGetNamesTheGroupsOwnWindow()
    {
        var js = page();
        var @out = (settle(js, "chrome.tabGroups.get(555)") ?? throw new global::Xunit.Sdk.XunitException("Expected a value."));
        global::Xunit.Assert.True((@out.contains("\"windowId\":42")), @out);
    }

    [global::Xunit.Fact]
    public void testQueryAndUpdateNameItToo()
    {
        var js = page();
        global::Xunit.Assert.True((settle(js, "chrome.tabGroups.query({})") ?? throw new global::Xunit.Sdk.XunitException("Expected a value.")).contains("\"windowId\":42"));
        global::Xunit.Assert.True((settle(js, "chrome.tabGroups.update(555, { title: \"Claude\" })") ?? throw new global::Xunit.Sdk.XunitException("Expected a value.")).contains("\"windowId\":42"));
    }

    [global::Xunit.Fact]
    public void testAGroupWithNoTabFoundKeepsWhatTheBrowserSaid()
    {
        var js = page();
        js.evaluateScript("group.id = 999;");
        global::Xunit.Assert.True((settle(js, "chrome.tabGroups.get(999)") ?? throw new global::Xunit.Sdk.XunitException("Expected a value.")).contains("\"windowId\":1"));
    }

    [global::Xunit.Fact]
    public void testTabsThatCantBeHadLeaveTheGroupAsGiven()
    {
        var js = page();
        js.evaluateScript("chrome.tabs.query = () => { throw new Error(\"no tabs\"); };");
        global::Xunit.Assert.True((settle(js, "chrome.tabGroups.get(555)") ?? throw new global::Xunit.Sdk.XunitException("Expected a value.")).contains("\"windowId\":1"));
        js.evaluateScript("chrome.tabs.query = () => Promise.resolve({ not: 'a list' });");
        global::Xunit.Assert.True((settle(js, "chrome.tabGroups.get(555)") ?? throw new global::Xunit.Sdk.XunitException("Expected a value.")).contains("\"windowId\":1"));
    }
}
