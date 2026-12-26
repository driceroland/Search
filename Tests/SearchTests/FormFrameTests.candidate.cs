// Generated from Tests/SearchTests/FormFrameTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class FormFrameTests
{
    private List<NSObject> holding = new List<NSObject> {  };

    private sealed class Served : NSObject, WKURLSchemeHandler
    {
        public readonly Dictionary<string, string> pages;

        public Served(Dictionary<string, string> pages)
        {
            this.pages = pages;
        }

        public void webView(WKWebView webView, WKURLSchemeTask stop)
        {
        }
    }

    private sealed class Quiet : NSObject, WKScriptMessageHandler
    {
        public void userContentController(WKUserContentController controller, WKScriptMessage didReceive)
        {
        }
    }

    private sealed class Told : NSObject, WKScriptMessageHandler
    {
        private readonly long expect;

        private Dictionary<string, bool> heard = new Dictionary<string, bool> {  };

        private Dictionary<string, long> reached = new Dictionary<string, long> {  };

        private CheckedContinuation<(Dictionary<string, bool>, Dictionary<string, long>), Error>? continuation;

        public Told(long expect)
        {
            this.expect = expect;
        }
    }
}
