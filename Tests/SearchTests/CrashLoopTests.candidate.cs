// Generated from Tests/SearchTests/CrashLoopTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class CrashLoopTests
{
    private sealed class Witness : NSObject, WKNavigationDelegate
    {
        public List<string> heard = new List<string> {  };

        public void webView(WKWebView webView, long webContentProcessDidTerminateWithReason)
        {
            heard.append($"reason {(webContentProcessDidTerminateWithReason)}");
        }

        public void webViewWebContentProcessDidTerminate(WKWebView webView)
        {
            heard.append("public");
        }
    }
}
