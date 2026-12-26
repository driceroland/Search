// Generated from Tests/SearchTests/ImageBackdropTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class ImageBackdropTests
{
    private Uri dir;

    private sealed class Done : NSObject, WKNavigationDelegate
    {
        public readonly Action done;

        public Done(Action done)
        {
            this.done = done;
        }

        public void webView(WKWebView webView, WKNavigation didFinish)
        {
            done();
        }
    }
}
