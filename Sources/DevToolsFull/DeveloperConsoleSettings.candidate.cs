// Generated from Sources/DevToolsFull/DeveloperConsoleSettings.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal record struct ConsoleSettings
{
    public bool networkMessages = true;

    public bool logXMLHttpRequests = false;

    public bool eagerEvaluation = true;

    public bool historyAutocomplete = true;

    public bool groupSimilar = true;

    public bool userActivation = true;

    public bool corsErrors = true;

    public bool showTimestamps = false;

    public bool customFormatters = false;

    public ConsoleSettings()
    {
    }

    private static readonly string key = "DeveloperConsoleSettings";

    public static bool isCORSError(DeveloperToolsSession.ConsoleLine line)
    {
        if (!((line.level == "error") && new[] { "network", "security", "javascript", null }.contains(line.details?.source)))
        {
            return false;
        }
        var text = line.text;
        return (((text.contains("Access-Control-Allow") || text.contains("due to access control checks")) || text.contains("CORS")) || text.contains("Cross-Origin"));
    }
}

internal struct ConsoleFilter
{
    private readonly List<Term> terms;

    public bool isEmpty
    {
        get
        {
            return terms.isEmpty;
        }
    }
}

internal enum ConsoleSidebarGroup
{
    messages,
    user,
    errors,
    warnings,
    info,
    verbose,
}

internal static class ConsoleSidebarGroupRawValues
{
    public static string RawValue(ConsoleSidebarGroup value) => value switch
    {
        ConsoleSidebarGroup.messages => "messages",
        ConsoleSidebarGroup.user => "user",
        ConsoleSidebarGroup.errors => "errors",
        ConsoleSidebarGroup.warnings => "warnings",
        ConsoleSidebarGroup.info => "info",
        ConsoleSidebarGroup.verbose => "verbose",
        _ => throw new ArgumentOutOfRangeException(nameof(value)),
    };
}

internal record struct ConsoleSidebarFilter(string? url = null)
{
    public static bool counted(DeveloperToolsSession.ConsoleLine line)
    {
        return (((((line.level != "command") && (line.level != "result")) && (line.details?.type != "endGroup")) && (line.details?.type != "clear")) && (line.details?.type != "navigation"));
    }

    public static string source(DeveloperToolsSession.ConsoleLine line)
    {
        return (line.url ?? (line.details?.stackTrace.first?.url ?? ""));
    }

    public bool accepts(DeveloperToolsSession.ConsoleLine line)
    {
        if (!((!isEmpty)))
        {
            return true;
        }
        if (!(Self.counted(line)))
        {
            return ((line.level == "command") || (line.level == "result"));
        }
        if (!(group.contains(line)))
        {
            return false;
        }
        return (url.map((__swiftArg3_0) => (Self.source(line) == __swiftArg3_0)) ?? true);
    }
}

internal record struct ConsoleLiveExpression(string expression, string? result = null, bool failed = false);
