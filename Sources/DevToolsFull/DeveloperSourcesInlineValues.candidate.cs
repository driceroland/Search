// Generated from Sources/DevToolsFull/DeveloperSourcesInlineValues.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal static class SourceInlineValues
{
    public record struct Binding(long start, string value)
    {
        public long start { get; init; } = start;
        public string value { get; init; } = value;
    }

    public record struct Request(long displayID, long start, long throughLine, bool jsx, Dictionary<string, List<Binding>> bindings, long? paused = null)
    {
        public long displayID { get; init; } = displayID;
        public long start { get; init; } = start;
        public long throughLine { get; init; } = throughLine;
        public bool jsx { get; init; } = jsx;
        public Dictionary<string, List<Binding>> bindings { get; init; } = bindings;
    }
}
