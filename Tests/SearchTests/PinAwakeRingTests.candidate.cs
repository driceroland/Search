// Generated from Tests/SearchTests/PinAwakeRingTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class PinAwakeRingTests
{
    private List<Browser> browsers = new List<Browser> {  };

    private List<NSWindow> windows = new List<NSWindow> {  };

    private Action? restore;

    private record struct Column(Browser browser) : View
    {
        public Browser browser { get; init; } = browser;
        public Preferences prefs;
    }

    private record struct Picture(NSBitmapImageRep rep)
    {
        public NSBitmapImageRep rep { get; init; } = rep;
    }

    private double redness(NSColor colour)
    {
        return (colour.redComponent - max)(colour.greenComponent, colour.blueComponent);
    }

    private NSImage icon(NSColor colour)
    {
        return new NSImage(size: new NSSize(width: 32, height: 32), flipped: false, (rect) => { colour.setFill(); new NSBezierPath(ovalIn: rect.insetBy(dx: 4, dy: 4)).fill(); return true; });
    }
}
