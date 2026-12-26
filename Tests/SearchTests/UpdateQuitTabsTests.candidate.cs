// Generated from Tests/SearchTests/UpdateQuitTabsTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class UpdateQuitTabsTests
{
    private List<Browser> made = new List<Browser> {  };

    private Action? restorePrefs;

    private Browser launch()
    {
        var browser = new Browser(@record: null);
        made.append(browser);
        return browser;
    }

    private void quit(Browser browser)
    {
        browser.flushSession();
        Disk.drain();
        browser.closeAll();
    }
}
