// Generated from Tests/SearchTests/SceneSlotSizingTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class SceneSlotSizingTests
{
    private List<NSWindow> windows = new List<NSWindow> {  };

    private NSSize size(NSView of, NSView @in)
    {
        return of.convert(of.bounds, to: @in).size;
    }
}
