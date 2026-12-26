// Generated from Sources/Search/FullScreenReveal.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal sealed class FullScreenReveal : NSObject
{
    private NSKeyValueObservation? watch;

    private AnyCancellable? watchLights;

    private NSTitlebarAccessoryViewController? accessory;

    private bool sliding = false;

    private List<NSObjectProtocol> moves = new List<NSObjectProtocol> {  };

    private static readonly string revealKey = "revealAmount";

    private record struct Entry(FullScreenReveal reveal)
    {
        public FullScreenReveal reveal { get; init; } = reveal;
    }

    private static Dictionary<ObjectIdentifier, Entry> kept = new Dictionary<ObjectIdentifier, Entry> {  };
}
