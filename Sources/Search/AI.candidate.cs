// Generated from Sources/Search/AI.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal static class AI
{
    public static readonly bool shipped = false;
}

internal enum AIProvider
{
    thisMac,
    anthropic,
    openAI,
    gemini,
    openRouter,
    ollama,
    lmStudio,
}

internal static class AIProviderRawValues
{
    public static string RawValue(AIProvider value) => value switch
    {
        AIProvider.thisMac => "thisMac",
        AIProvider.anthropic => "anthropic",
        AIProvider.openAI => "openAI",
        AIProvider.gemini => "gemini",
        AIProvider.openRouter => "openRouter",
        AIProvider.ollama => "ollama",
        AIProvider.lmStudio => "lmStudio",
        _ => throw new ArgumentOutOfRangeException(nameof(value)),
    };
}

internal static class AIKeys
{
    public enum Saved
    {
        kept,
        unavailable,
        failed,
    }

    private static readonly string service = "com.officecommun.search.ai";

    private static Dictionary<string, string> rehearsal = new Dictionary<string, string> {  };

    private static string account(AIProvider provider)
    {
        return $"{(provider.rawValue)}@{(provider.host)}";
    }

    public static void forgetAll()
    {
        AIProvider.allCases.forEach(forget);
    }
}
