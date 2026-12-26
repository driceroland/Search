// Generated from Tests/SearchTests/PaneLayersGeometryTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class PaneLayersGeometryTests
{
    private void spin(double seconds)
    {
        RunLoop.main.run(until: DateTimeOffset.UtcNow.addingTimeInterval(seconds));
    }

    private record struct Root(WindowSlot slot) : View
    {
        public WindowSlot slot { get; init; } = slot;
        public View body
        {
            get
            {
                return new Host(slot: slot).ignoresSafeArea();
            }
        }

        public record struct Host(WindowSlot slot) : NSViewRepresentable
        {
            public WindowSlot slot { get; init; } = slot;
            public void updateNSView(NSView view, Context context)
            {
            }
        }
    }
}
