// Generated from Sources/Search/AdWalls.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal static class AdWalls
{
    public record struct Site(List<string> hosts, List<string> answered, bool google)
    {
        public List<string> hosts { get; init; } = hosts;
        public List<string> answered { get; init; } = answered;
        public bool google { get; init; } = google;
    }
}
