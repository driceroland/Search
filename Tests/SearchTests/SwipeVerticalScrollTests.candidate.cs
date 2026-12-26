// Generated from Tests/SearchTests/SwipeVerticalScrollTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class SwipeVerticalScrollTests
{
    private bool? oldTesting;

    private PageView makePage()
    {
        var page = new PageView(frame: new CGRect(x: 0, y: 0, width: 600, height: 400), configuration: new WKWebViewConfiguration());
        return page;
    }
}
