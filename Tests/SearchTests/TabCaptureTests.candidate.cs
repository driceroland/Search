// Generated from Tests/SearchTests/TabCaptureTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class TabCaptureTests
{
    private Browser browser;

    private List<NSWindow> windows = new List<NSWindow> {  };

    private NSApplication.ActivationPolicy activationPolicy;

    [global::Xunit.Fact]
    public async Task testClosingLastTabEndsCaptureAndLeavesBlankTab()
    {
        var tab = await capture();
        var web = tab.web;
        ((Action)(() => { var __swiftActual2 = browser.tabs.count; var __swiftExpected2 = 1; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
        browser.close(tab);
        await ended(web);
        ((Action)(() => { var __swiftActual3 = browser.tabs.count; var __swiftExpected3 = 1; global::Xunit.Assert.Equal(__swiftExpected3, __swiftActual3); }))();
        global::Xunit.Assert.True(browser.tabs[0].isBlank);
    }

    [global::Xunit.Fact]
    public async Task testClosingAllTabsEndsItsCapture()
    {
        var tab = await capture();
        var web = tab.web;
        browser.closeAll();
        await ended(web);
        global::Xunit.Assert.True(browser.tabs.isEmpty);
    }

    [global::Xunit.Fact]
    public void testMeetGrantIsForMeetsOwnOriginOnItsPage()
    {
        var wasOn = MeetPiP.on;
        MeetPiP.on = true;
        try
        {
            var meet = new URL(@string: "https://meet.google.com/abc-defg-hij");
            global::Xunit.Assert.True(MeetPiP.grants(page: meet, asker: "https://meet.google.com"));
            global::Xunit.Assert.False(MeetPiP.grants(page: meet, asker: "https://example.com"));
            global::Xunit.Assert.False(MeetPiP.grants(page: meet, asker: "https://meet.google.com.example.com"));
            global::Xunit.Assert.False(MeetPiP.grants(page: meet, asker: "http://meet.google.com"));
            global::Xunit.Assert.False(MeetPiP.grants(page: new URL(@string: "https://example.com/"), asker: "https://meet.google.com"));
            MeetPiP.on = false;
            global::Xunit.Assert.False(MeetPiP.grants(page: meet, asker: "https://meet.google.com"));
        }
        finally
        {
            MeetPiP.on = wasOn;
        }
    }

    private static readonly string states = "Promise.all(['camera', 'microphone'].map(n => navigator.permissions.query({name: n}).then(p => p.state)))";

    private static readonly string named = "navigator.mediaDevices.enumerateDevices().then(l => [l.some(d => d.kind !== 'audiooutput' && d.label !== '' && d.deviceId !== '')])";
}
