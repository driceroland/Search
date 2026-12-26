// Generated from Tests/SearchTests/SiteDataReloadTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class SiteDataReloadTests
{
    private WKWebView view(WKWebsiteDataStore @in)
    {
        var config = new WKWebViewConfiguration();
        config.websiteDataStore = @in;
        return new WKWebView(frame: new NSRect(x: 0, y: 0, width: 600, height: 400), configuration: config);
    }

    private sealed class Navigation : NSObject, WKNavigationDelegate
    {
        public readonly Action done;

        public Navigation(Action done)
        {
            this.done = done;
        }

        public void webView(WKWebView webView, WKNavigation didFinish)
        {
            done();
        }
    }
}
