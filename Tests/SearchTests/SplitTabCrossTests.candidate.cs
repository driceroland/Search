// Generated from Tests/SearchTests/SplitTabCrossTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class SplitTabCrossTests
{
    private List<Browser> browsers = new List<Browser> {  };

    private record struct Host(Browser browser, List<Search.Tab> pages, double width, Search.Tab.ID? hovered) : View
    {
        public Browser browser { get; init; } = browser;
        public List<Search.Tab> pages { get; init; } = pages;
        public double width { get; init; } = width;
        public Search.Tab.ID? hovered { get; init; } = hovered;
        public View body
        {
            get
            {
                return new SplitTabItem(browser: browser, prefs: browser.prefs, pages: pages, width: width, height: 36, live: true, focusedID: pages.first?.id, interactive: true, pill: pill, hovered: hovered);
            }
        }
    }
}
