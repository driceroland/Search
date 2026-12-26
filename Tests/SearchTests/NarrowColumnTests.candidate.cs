// Generated from Tests/SearchTests/NarrowColumnTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class NarrowColumnTests
{
    private List<Browser> browsers = new List<Browser> {  };

    private List<NSWindow> windows = new List<NSWindow> {  };

    private Action? restorePreferences;

    private NSApplication.ActivationPolicy? activationPolicy;

    private sealed class Held : ObservableObject
    {
        public double? width;
    }

    private record struct Column(Browser browser) : View
    {
        public Browser browser { get; init; } = browser;
        public Preferences prefs;

        public Held held;
    }

    public static readonly double height = 400;

    [global::Xunit.Fact]
    public void testSpacingOutIsOffUnlessTurnedOn()
    {
        var saved = Store.settings.@object(forKey: "sidebar.evenHelm");
        try
        {
            Store.settings.removeObject(forKey: "sidebar.evenHelm");
            var prefs = new Preferences();
            global::Xunit.Assert.False((prefs.evenHelm), "the doors keep to the row's start unless asked");
            global::Xunit.Assert.True((Store.settings.@object(forKey: "sidebar.evenHelm")) is null, "nothing written for the default");
            prefs.evenHelm = true;
            global::Xunit.Assert.True((new Preferences().evenHelm), "kept across launches");
        }
        finally
        {
            Store.settings.set(saved, forKey: "sidebar.evenHelm");
        }
    }

    private double spreadMiddle(long door, double width, long doors = 3)
    {
        var share = (((((width - 20) - CGFloat)((doors - 1)) * 4)) / CGFloat)(doors);
        return (((10 + (share / 2)) + CGFloat)(door) * ((share + 4)));
    }

    private double startMiddle(long door)
    {
        return (((10 + 13) + CGFloat)(door) * 30);
    }

    private bool same(List<NSView> a, List<NSView> b)
    {
        return ((a.count == b.count) && (new Set(a.map(ObjectIdentifier.init)) == new Set(b.map(ObjectIdentifier.init))));
    }

    public record struct Shot(NSBitmapImageRep rep, double scale, NSColor ground)
    {
        public NSBitmapImageRep rep { get; init; } = rep;
        public double scale { get; init; } = scale;
        public NSColor ground { get; init; } = ground;
    }
}
