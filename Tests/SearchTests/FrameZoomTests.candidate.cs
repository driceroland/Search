// Generated from Tests/SearchTests/FrameZoomTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class FrameZoomTests
{
    [global::Xunit.Fact]
    public async Task testAHiddenFrameShownAbove100PercentIsDrawnAtThePagesZoom()
    {
        foreach (var zoom in new[] { 1.1, 1.25, 1.5 })
        {
            var page = await new Page(zoom: zoom);
            await page.show();
            var boxes = await page.settled(Page.frames);
            global::Xunit.Assert.True((Page.right(boxes, all: Page.frames)), $"at {(zoom)}: {(boxes)}");
        }
    }

    [global::Xunit.Fact]
    public async Task testAHiddenFrameShownBelow100PercentIsDrawnAtThePagesZoom()
    {
        foreach (var zoom in new[] { 0.9, 0.8, 0.5 })
        {
            var page = await new Page(zoom: zoom);
            await page.show();
            var boxes = await page.settled(Page.frames);
            global::Xunit.Assert.True((Page.right(boxes, all: Page.frames)), $"at {(zoom)}: {(boxes)}");
        }
    }

    [global::Xunit.Fact]
    public async Task testAt100PercentEveryFrameIsRight()
    {
        var page = await new Page(zoom: 1);
        await page.show();
        var boxes = await page.settled(Page.frames);
        global::Xunit.Assert.True((Page.right(boxes, all: Page.frames)), $"{(boxes)}");
        var sheets = await page.sheets();
        global::Xunit.Assert.True((sheets.values.allSatisfy((__swiftArg1_0) => (__swiftArg1_0 == 0))), $"{(sheets)}");
    }

    private sealed class Page
    {
        public readonly WKWebView web;

        private readonly NSWindow window;

        public static readonly double box = 100.0;

        public static readonly TimeInterval wait = 1.5;

        public static bool right(Dictionary<string, double> boxes, List<string> all)
        {
            return ((boxes.count == all.count) && boxes.values.allSatisfy)((__swiftArg2_0) => (Math.Abs((__swiftArg2_0 - box)) < 0.5));
        }
    }
}
