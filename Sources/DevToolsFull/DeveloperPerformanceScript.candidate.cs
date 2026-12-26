// Generated from Sources/DevToolsFull/DeveloperPerformanceScript.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal record struct DeveloperPerformanceScript(string url, string text, string? mapText = null, string? mapURL = null)
{
    public string url { get; init; } = url;
    public string text { get; init; } = text;
    public static readonly long scriptLimit = 200;

    public long bytes
    {
        get
        {
            return (text.utf8.count + ((mapText?.utf8.count ?? 0)));
        }
    }
}
