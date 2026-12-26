// Generated from Tests/SearchTests/ScreenPermissionTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class ScreenPermissionTests
{
    private void ask(Browser browser, Tab tab, WKFrameInfo frame, Action<long> reply)
    {
        browser.askedToShareScreen(tab.web, origin: frame.securityOrigin, frame: frame, systemAudio: false, decisionHandler: reply);
    }
}

private sealed class FrameReceiver : NSObject, WKScriptMessageHandler
{
    public WKFrameInfo? frame;

    public void userContentController(WKUserContentController userContentController, WKScriptMessage didReceive)
    {
        frame = didReceive.frameInfo;
    }
}
