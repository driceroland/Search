// Generated from Sources/Search/PerfLog.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal static class PerfLog
{
    public static Dictionary<string, double> marks = new Dictionary<string, double> {  };

    public static List<List<double>> @long = new List<List<double>> {  };

    public static long passes = 0;

    public static double busy = 0.0;

    private static CFAbsoluteTime woke = 0;

    private static bool installed = false;

    public static double now()
    {
        return (((((new CFAbsoluteTimeGetCurrent() - started)) * 10000)).rounded() / 10);
    }

    public static void mark(string name)
    {
        if (!(on && (marks[name] == null)))
        {
            return;
        }
        marks[name] = now();
    }
}
