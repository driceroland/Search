// Generated from Sources/Search/PaceFrames.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal static class PaceFrames
{
    private sealed class Ticker : NSObject
    {
        public List<CFTimeInterval> ticks = new List<CFTimeInterval> {  };

        public List<double> offsets = new List<double> {  };

        public void tick(CADisplayLink link)
        {
            ticks.append(link.timestamp);
            offsets.append(probe());
        }
    }

    public static List<string> hitNames = new List<string> {  };

    public static long slotMeasured = 0;

    private static bool countsSlotMeasures = false;
}
