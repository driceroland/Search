// Generated from Tests/SearchTests/HandoffTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class HandoffTests
{
    private Browser browser;

    private LocalPageServer fixture;

    private NSWindow window;

    private List<BrowserTab> opened = new List<BrowserTab> {  };

    [global::Xunit.Fact]
    public async Task testThePageOnScreenIsOfferedAndWithdrawn()
    {
        var tab = await loaded(from: null);
        ((Action)(() => { var __swiftActual1 = Handoff.address(of: tab); var __swiftExpected1 = fixture.url("/page"); global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
        Handoff.offer(tab, @in: window);
        ((Action)(() => { var __swiftActual2 = window.userActivity?.activityType; var __swiftExpected2 = NSUserActivityTypeBrowsingWeb; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
        ((Action)(() => { var __swiftActual3 = window.userActivity?.webpageURL; var __swiftExpected3 = fixture.url("/page"); global::Xunit.Assert.Equal(__swiftExpected3, __swiftActual3); }))();
        Handoff.offer(null, @in: window);
        global::Xunit.Assert.Null(window.userActivity);
    }

    [global::Xunit.Fact]
    public async Task testAPrivateTabIsNeverOffered()
    {
        var tab = await loaded(from: new BrowserTab(shy: true));
        global::Xunit.Assert.Null(Handoff.address(of: tab));
        Handoff.offer(tab, @in: window);
        global::Xunit.Assert.Null(window.userActivity);
    }

    [global::Xunit.Fact]
    public void testATabWithNoPageIsNeverOffered()
    {
        var tab = new BrowserTab();
        global::Xunit.Assert.Null(Handoff.address(of: tab));
    }

    [global::Xunit.Fact]
    public void testOffByDefault()
    {
        global::Xunit.Assert.False(browser.prefs.handoff);
    }

    [global::Xunit.Fact]
    public void testOnlyAWebPageIsTakenFromAnotherDevice()
    {
        var web = NSUserActivityTypeBrowsingWeb;
        var page = new NSUserActivity(activityType: web);
        page.webpageURL = new URL(@string: "https://example.com/a");
        ((Action)(() => { var __swiftActual5 = Handoff.incoming(page); var __swiftExpected5 = new URL(@string: "https://example.com/a"); global::Xunit.Assert.Equal(__swiftExpected5, __swiftActual5); }))();
        ((Action)(() => { var __swiftActual6 = Handoff.incoming(type: web, url: new URL(@string: "HTTP://example.com/")); var __swiftExpected6 = new URL(@string: "HTTP://example.com/"); global::Xunit.Assert.Equal(__swiftExpected6, __swiftActual6); }))();
        global::Xunit.Assert.Null(Handoff.incoming(type: "com.example.other", url: new URL(@string: "https://example.com/")));
        global::Xunit.Assert.Null(Handoff.incoming(type: web, url: null));
        foreach (var address in new[] { "file:///etc/hosts", "javascript:alert(1)", "data:text/html,hi", "mailto:a@example.com", "httpx://example.com/", "search://settings", "ftp://example.com/", "https:///nohost" })
        {
            global::Xunit.Assert.True((Handoff.incoming(type: web, url: new URL(@string: address))) is null, address);
        }
    }
}
