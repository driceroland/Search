// Generated from Tests/SearchTests/ReaderGuessTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class ReaderGuessTests
{
    private LocalPageServer server;

    private static readonly string html = "text/html; charset=utf-8";

    private static readonly string photo = "<svg xmlns='http://www.w3.org/2000/svg' width='800' height='450'><rect width='800' height='450' fill='#888'/></svg>";

    private List<Loaded> holding = new List<Loaded> {  };

    private sealed class Loaded : NSObject, WKNavigationDelegate
    {
        private CheckedContinuation<void, Error>? continuation;

        private bool done = false;

        public async Task wait()
        {
            if (done)
            {
                return;
            }
            await withCheckedThrowingContinuation((__swiftArg1_0) => { this.continuation = __swiftArg1_0; });
        }

        public void webView(WKWebView webView, WKNavigation didFinish)
        {
            done = true;
            continuation?.resume();
            continuation = null;
        }

        public void webView(WKWebView webView, WKNavigation didFail, Error withError)
        {
            done = true;
            continuation?.resume(throwing: withError);
            continuation = null;
        }

        public void webView(WKWebView webView, WKNavigation didFailProvisionalNavigation, Error withError)
        {
            done = true;
            continuation?.resume(throwing: withError);
            continuation = null;
        }
    }
}
