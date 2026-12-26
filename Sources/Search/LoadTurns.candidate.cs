// Generated from Sources/Search/LoadTurns.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal sealed class LoadTurns
{
    public static long at
    {
        get
        {
            var set = Store.settings.integer(forKey: "load.turns");
            return ((set > 0) ? set : Math.Min(8, Math.Max(2, (ProcessInfo.processInfo.activeProcessorCount / 2))));
        }
    }

    private sealed class Turn
    {
        public NSKeyValueObservation? watch;

        public bool started = false;

        public List<DispatchWorkItem> ends = new List<DispatchWorkItem> {  };

        public Turn(PageView view)
        {
            this.view = view;
        }
    }

    private record struct Waiting(Load load)
    {
        public Load load { get; init; } = load;
    }

    private Dictionary<ObjectIdentifier, Turn> turns = new Dictionary<ObjectIdentifier, Turn> {  };

    private List<Waiting> waiting = new List<Waiting> {  };

    public long loadingCount
    {
        get
        {
            return turns.count;
        }
    }

    public long waitingCount
    {
        get
        {
            return waiting.count;
        }
    }
}
