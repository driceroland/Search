// Generated from Tests/SearchTests/ClearRecentlyClosedTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class ClearRecentlyClosedTests
{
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
            browser.clearHistory();
        }
    }
}
