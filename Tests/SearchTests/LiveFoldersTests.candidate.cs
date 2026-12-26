// Generated from Tests/SearchTests/LiveFoldersTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class LiveFoldersTests
{
    private Feed.Read read(string xml)
    {
        return (Feed.parse(new Data(xml.utf8), url: @base) ?? throw new global::Xunit.Sdk.XunitException("Expected a value."));
    }

    [global::Xunit.Fact]
    public void testAFeedWithNoNameIsCalledByItsSite()
    {
        var read = read("<rss version=\"2.0\"><channel><item><title>A</title><link>https://x.example/a</link></item></channel></rss>");
        ((Action)(() => { var __swiftActual6 = read.title; var __swiftExpected6 = "blog.example"; global::Xunit.Assert.Equal(__swiftExpected6, __swiftActual6); }))();
    }

    [global::Xunit.Fact]
    public void testWhatIsTypedIsAWebAddressOrNothing()
    {
        ((Action)(() => { var __swiftActual7 = Feed.address("example.com/feed")?.absoluteString; var __swiftExpected7 = "https://example.com/feed"; global::Xunit.Assert.Equal(__swiftExpected7, __swiftActual7); }))();
        ((Action)(() => { var __swiftActual8 = Feed.address("  http://example.com/rss  ")?.absoluteString; var __swiftExpected8 = "http://example.com/rss"; global::Xunit.Assert.Equal(__swiftExpected8, __swiftActual8); }))();
        global::Xunit.Assert.Null(Feed.address("file:///etc/passwd"));
        global::Xunit.Assert.Null(Feed.address("javascript:alert(1)"));
        global::Xunit.Assert.Null(Feed.address("two words"));
        global::Xunit.Assert.Null(Feed.address(""));
    }
}
