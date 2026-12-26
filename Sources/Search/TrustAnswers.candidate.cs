// Generated from Sources/Search/TrustAnswers.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal sealed class TrustAnswers
{
    public static readonly TimeInterval lingers = 5;

    private Dictionary<string, List<Action<bool>>> waiting = new Dictionary<string, List<Action<bool>>> {  };

    private Dictionary<string, DateTimeOffset> accepted = new Dictionary<string, DateTimeOffset> {  };

    private Dictionary<string, DateTimeOffset> refused = new Dictionary<string, DateTimeOffset> {  };

    private static string key(string excuse, Guid tab)
    {
        return ((tab.uuidString + "#") + excuse);
    }

    private static (Substring tab, Substring excuse) parts(string key)
    {
        var split = key.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false);
        return ((split.first ?? ""), ((split.count > 1) ? split[1] : ""));
    }
}
