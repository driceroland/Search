// Generated from Tests/SearchTests/FindStageTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class FindStageTests
{
    private NSPoint closePoint(NSHostingView<FindBar> @in, bool narrow = false)
    {
        return new NSPoint(x: (((@in.bounds.maxX - 14) - ((narrow ? 6 : 8))) - 12), y: 32);
    }
}
