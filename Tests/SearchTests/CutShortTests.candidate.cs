// Generated from Tests/SearchTests/CutShortTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class CutShortTests
{
    [global::Xunit.Fact]
    public void testAnswers()
    {
        global::Xunit.Assert.True(CutShort.keepsPage(true));
        global::Xunit.Assert.True(CutShort.keepsPage(new NSNumber(value: true)));
        global::Xunit.Assert.False(CutShort.keepsPage(false));
        global::Xunit.Assert.False(CutShort.keepsPage(null));
        global::Xunit.Assert.False(CutShort.keepsPage("true"));
    }

    private sealed class Watch : NSObject, WKNavigationDelegate
    {
        public (bool provisional, long code)? failed;

        public XCTestExpectation done;

        public Watch(XCTestExpectation done)
        {
            this.done = done;
        }

        public void webView(WKWebView webView, WKNavigation didFinish)
        {
            done.fulfill();
        }
    }

    [global::Xunit.Fact]
    public void testPageWithTextCutShortIsKept()
    {
        var body = ("<html><body><h1>Here already</h1>" + String)(repeating: "<p>more</p>", count: 2000);
        global::Xunit.Assert.True(CutShort.keepsPage(cutShort(body)));
    }

    [global::Xunit.Fact]
    public void testBlankPageCutShortIsCovered()
    {
        var body = ("<html><head><style>" + String)(repeating: "p{}", count: 8000);
        global::Xunit.Assert.False(CutShort.keepsPage(cutShort(body)));
    }
}
