// Generated from Sources/DevToolsFull/DeveloperServiceWorkersView.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal record struct DeveloperServiceWorkersView(long refresh) : View
{
    public long refresh { get; init; } = refresh;
    public DeveloperToolsSession session;

    private bool loaded = false;

    private string? message;

    private Dictionary<string, string> syncTag = new Dictionary<string, string> {  };

    private string? busy;

    private long tick = 0;

    private Binding<string> entry(Binding<Dictionary<string, string>> state, string key)
    {
        return new Binding(get: () => (state.wrappedValue[key] ?? ""), set: (__swiftArg3_0) => { state.wrappedValue[key] = __swiftArg3_0; });
    }
}
