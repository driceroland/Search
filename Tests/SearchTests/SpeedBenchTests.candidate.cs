// Generated from Tests/SearchTests/SpeedBenchTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class SpeedBenchTests
{
    private List<Browser> browsers = new List<Browser> {  };

    private List<NSWindow> windows = new List<NSWindow> {  };

    private static Dictionary<string, Dictionary<string, double>> results = new Dictionary<string, Dictionary<string, double>> {  };

    private void @record(string name, Dictionary<string, double> values)
    {
        Self.results[name] = values;
        print($"SPEED {(name)} {(values)}");
    }

    private double median(List<double> values)
    {
        var sorted = values.sorted();
        if (!((!sorted.isEmpty)))
        {
            return 0;
        }
        return sorted[(sorted.count / 2)];
    }
}
