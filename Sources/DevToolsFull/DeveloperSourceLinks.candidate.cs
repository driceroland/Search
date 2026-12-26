// Generated from Sources/DevToolsFull/DeveloperSourceLinks.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal static class DeveloperIgnoredFrames
{
    public static string toggleTitle(long hidden, bool showing)
    {
        return ((showing ? "Show less" : (hidden == 1)) ? "Show 1 more frame" : $"Show {(hidden)} more frames");
    }
}

internal record struct DeveloperSourceLocationLink(DeveloperToolsSession session, string url, long? line, long? column = null) : View
{
    public DeveloperToolsSession session { get; init; } = session;
    public string url { get; init; } = url;
    public long? line { get; init; } = line;
}
