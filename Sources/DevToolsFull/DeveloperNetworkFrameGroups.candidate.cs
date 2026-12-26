// Generated from Sources/DevToolsFull/DeveloperNetworkFrameGroups.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal static class DeveloperNetworkFrameGroups
{
    public record struct Group(string id, string title, long count, bool expanded)
    {
        public string id { get; init; } = id;
        public string title { get; init; } = title;
        public long count { get; init; } = count;
        public bool expanded { get; init; } = expanded;
    }
}
