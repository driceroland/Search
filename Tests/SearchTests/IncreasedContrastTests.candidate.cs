// Generated from Tests/SearchTests/IncreasedContrastTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class IncreasedContrastTests
{
    private List<Browser> browsers = new List<Browser> {  };

    private List<NSWindow> windows = new List<NSWindow> {  };

    private Action? restore;

    private void set(bool increased)
    {
        IncreasedContrast.testOverride = increased;
        IncreasedContrast.shared.refresh();
    }

    private record struct Column(Browser browser, bool? increased) : View
    {
        public Browser browser { get; init; } = browser;
        public bool? increased { get; init; } = increased;
        public Preferences prefs;
    }

    private record struct Strip(Browser browser, bool? increased) : View
    {
        public Browser browser { get; init; } = browser;
        public bool? increased { get; init; } = increased;
        public Preferences prefs;
    }

    private record struct Contrast(bool? increased) : ViewModifier
    {
        public bool? increased { get; init; } = increased;
    }

    private record struct Picture(NSBitmapImageRep rep)
    {
        public NSBitmapImageRep rep { get; init; } = rep;
    }

    private double redness(NSColor c)
    {
        return (c.redComponent - max)(c.greenComponent, c.blueComponent);
    }

    private NSImage icon(NSColor colour)
    {
        return new NSImage(size: new NSSize(width: 32, height: 32), flipped: false, (rect) => { colour.setFill(); new NSBezierPath(ovalIn: rect.insetBy(dx: 4, dy: 4)).fill(); return true; });
    }
}
