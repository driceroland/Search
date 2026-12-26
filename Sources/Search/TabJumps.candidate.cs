// Generated from Sources/Search/TabJumps.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal struct TabJumps
{
    public TabJumps() { }

    public List<Guid> trail = new List<Guid> {  };

    public long index = (-1);

    public static readonly long limit = 100;

    public void visit(Guid id)
    {
        if (trail.indices.contains(index) && (trail[index] == id))
        {
            return;
        }
        trail = (new Array(trail.prefix((index + 1)).filter((__swiftArg1_0) => (__swiftArg1_0 != id))) + new[] { id });
        if ((trail.count > Self.limit))
        {
            trail.removeFirst((trail.count - Self.limit));
        }
        index = (trail.count - 1);
    }
}
