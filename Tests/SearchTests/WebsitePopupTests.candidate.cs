// Generated from Tests/SearchTests/WebsitePopupTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

private sealed class CaptureRelay : NSObject, WKScriptMessageHandler
{
    public List<WKPermissionDecision> decisions = new List<WKPermissionDecision> {  };

    public CaptureRelay(Browser browser)
    {
        this.browser = browser;
    }
}

internal static class WebsitePopupTestsFile
{
    private static async Task waitForQuestion(Browser popup)
    {
        var deadline = DateTimeOffset.UtcNow.addingTimeInterval(15);
        while ((popup.asking == null) && (DateTimeOffset.UtcNow < deadline))
        {
            await Task.sleep(nanoseconds: 20_000_000);
        }
    }
}
