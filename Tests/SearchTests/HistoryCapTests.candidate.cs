// Generated from Tests/SearchTests/HistoryCapTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class HistoryCapTests
{
    private record struct Held(HashSet<string> visits, HashSet<string> text, HashSet<string> prefixes, HashSet<string> hosts)
    {
        public HashSet<string> visits { get; init; } = visits;
        public HashSet<string> text { get; init; } = text;
        public HashSet<string> prefixes { get; init; } = prefixes;
        public HashSet<string> hosts { get; init; } = hosts;
    }

    private History fresh()
    {
        return new History(@file: $"history-cap-{(Guid.NewGuid().uuidString)}.json");
    }
}
