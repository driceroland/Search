// Generated from Sources/DevToolsFull/DeveloperNetworkList.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal static class DeveloperNetworkKeyboard
{
    public enum Move
    {
        up,
        down,
        pageUp,
        pageDown,
        home,
        end,
    }
}

internal static class DeveloperNetworkInitiators
{
    public static readonly long depth = 10;

    public static List<(string url, long depth, bool current)> chain(DeveloperToolsSession.Request @for, string? initiator = null, List<DeveloperToolsSession.Request> @in)
    {
        var ancestors = ancestors(of: @for, initiator: initiator, @in: @in);
        var chain = ancestors.enumerated().map((__swiftArg3_0, __swiftArg3_1) => (url: __swiftArg3_1, depth: __swiftArg3_0, current: false));
        chain.append((url: @for.url, depth: ancestors.count, current: true));
        var children = @in.filter((__swiftArg4_0) => ((__swiftArg4_0.initiatorURL == @for.url) && (__swiftArg4_0.id != @for.id))).prefix(100);
        chain += children.map((__swiftArg5_0) => (url: __swiftArg5_0.url, depth: (ancestors.count + 1), current: false));
        return chain;
    }
}
