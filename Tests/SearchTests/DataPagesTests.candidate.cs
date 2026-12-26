// Generated from Tests/SearchTests/DataPagesTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class DataPagesTests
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

    private readonly string feed = "<?xml version=\"1.0\"?>\n<rss version=\"2.0\" xmlns:dc=\"http://purl.org/dc/elements/1.1/\"><channel>\n<title><![CDATA[ A blog ]]></title>\n<link>https://example.com/</link>\n<item><title>One &amp; two</title><dc:creator>Someone</dc:creator></item>\n</channel></rss>";
}
