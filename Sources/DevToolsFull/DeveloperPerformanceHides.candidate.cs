// Generated from Sources/DevToolsFull/DeveloperPerformanceHides.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal record struct DeveloperFlameHides
{
    public bool isEmpty
    {
        get
        {
            return ((functions.isEmpty && children.isEmpty) && repeating.isEmpty);
        }
    }

    public void hideFunction(string activity, List<DeveloperPerformanceEvent> @in)
    {
        functions.insert(activity);
        revealed = revealed.filter((__swiftArg1_0) => (@in.indices.contains(__swiftArg1_0) && (@in[__swiftArg1_0].activity != activity)));
    }
}
