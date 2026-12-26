// Generated from Tests/SearchTests/NotificationTabTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class NotificationTabTests
{
    private readonly string site = "https://chat.example";

    private List<Browser> browsers = new List<Browser> {  };

    private Browser window()
    {
        var browser = new Browser(@record: new WindowRecord());
        browsers.append(browser);
        return browser;
    }

    private void go(Search.Tab tab, string to)
    {
        tab.restore(url: (new URL(@string: to) ?? throw new global::Xunit.Sdk.XunitException("Expected a value.")), title: "A page");
    }

    private Search.Tab tab(Browser @in, string at)
    {
        @in.newTab();
        var tab = (@in.active ?? throw new global::Xunit.Sdk.XunitException("Expected a value."));
        go(tab, to: at);
        return tab;
    }

    private (Browser, Search.Tab)? chosen(string? tab = null, WKWebsiteDataStore? from)
    {
        Dictionary<AnyHashable, Any> info = new Dictionary<AnyHashable, Any> { ["search.kind"] = "page", ["search.id"] = "1", ["search.origin"] = site };
        if ((tab is { } __swiftOptional1))
        {
            info[SiteNotifications.senderKey] = __swiftOptional1;
        }
        return SiteNotifications.tabToBringForward(info, from: from, among: browsers);
    }

    [global::Xunit.Fact]
    public void testNothingOnTheSiteChoosesNothing()
    {
        var browser = window();
        var sender = tab(@in: browser, at: "https://elsewhere.example/");
        global::Xunit.Assert.Null(chosen(tab: sender.id.uuidString, from: sender.store));
    }
}
