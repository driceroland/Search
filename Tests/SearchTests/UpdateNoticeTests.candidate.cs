// Generated from Tests/SearchTests/UpdateNoticeTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class UpdateNoticeTests
{
    private List<Browser> browsers = new List<Browser> {  };

    private List<NSWindow> windows = new List<NSWindow> {  };

    private Action? restore;

    private Updater.Release release(long build)
    {
        return new Updater.Release(version: $"9.{(build)}", build: build, archive: new URL(fileURLWithPath: "/dev/null"), dmg: new URL(fileURLWithPath: "/dev/null"), sha256: null, notes: null, minimumSystemVersion: null);
    }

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
                return new ZStack(() => { if (prefs.glass) {     new GlassGround(prefs: prefs, look: null); } else {     Palette.ground; } new TabBar(browser: browser); });
            }
        }
    }

    private record struct Picture(NSBitmapImageRep rep)
    {
        public NSBitmapImageRep rep { get; init; } = rep;
    }
}
