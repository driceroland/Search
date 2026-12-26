// Generated from Sources/Search/FoldFrames.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal static class FoldFrames
{
    private static NSWindow? staged;

    private static NSWindow? loose;

    private sealed class Ticker : NSObject
    {
        public List<(CFTimeInterval at, double column)> ticks = new List<(CFTimeInterval at, double column)> {  };

        public Func<Dictionary<string, Any>>? track;

        public List<Dictionary<string, Any>> tracked = new List<Dictionary<string, Any>> {  };

        public CFTimeInterval started = 0;
    }

    private sealed class Layers
    {
        public record struct State(CGPoint position, CGRect bounds, Swift.float opacity, bool hidden, ulong contents);

        public Dictionary<ObjectIdentifier, State> last = new Dictionary<ObjectIdentifier, State> {  };

        public Dictionary<string, long> redrawers = new Dictionary<string, long> {  };
    }
}
