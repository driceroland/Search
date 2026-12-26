// Generated from Tests/SearchTests/PinSpeakerTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class PinSpeakerTests
{
    private List<Browser> browsers = new List<Browser> {  };

    private List<NSWindow> windows = new List<NSWindow> {  };

    private Action? restore;

    private record struct Column(Browser browser) : View
    {
        public Browser browser { get; init; } = browser;
        public Preferences prefs;
    }

    private record struct Strip(Browser browser) : View
    {
        public Browser browser { get; init; } = browser;
        public Preferences prefs;

        public View body
        {
            get
            {
                return new ZStack(() => { Palette.ground; new TabBar(browser: browser); });
            }
        }
    }

    private record struct Picture(NSBitmapImageRep rep)
    {
        public NSBitmapImageRep rep { get; init; } = rep;
    }
}
