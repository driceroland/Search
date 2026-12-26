// Generated from Sources/Search/EngineSuggest.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal static class EngineSuggest
{
    public static readonly TimeInterval patience = 0.8;

    public static readonly long most = 6;

    public static readonly long longest = 80;

    public static URLSession session(Guid @for)
    {
        return ProxyNetwork.kept("suggestions", @for: @for, () => made(@for: @for));
    }
}

internal sealed class EngineSuggester
{
    private Task<void, Never>? task;

    private long round = 0;

    public long asked = 0;

    public long cancelled = 0;

    public long tooSlow = 0;

    public void stop()
    {
        if (!((task is { } __swiftOptional4)))
        {
            return;
        }
        __swiftOptional4.cancel();
        cancelled += 1;
        this.task = null;
    }
}
