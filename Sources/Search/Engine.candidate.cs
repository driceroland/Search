// Generated from Sources/Search/Engine.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal enum Engine
{
    google,
    duckduckgo,
    bing,
    ecosia,
    startpage,
    kagi,
    brave,
    qwant,
    custom,
}

internal static class EngineRawValues
{
    public static string RawValue(Engine value) => value switch
    {
        Engine.google => "google",
        Engine.duckduckgo => "duckduckgo",
        Engine.bing => "bing",
        Engine.ecosia => "ecosia",
        Engine.startpage => "startpage",
        Engine.kagi => "kagi",
        Engine.brave => "brave",
        Engine.qwant => "qwant",
        Engine.custom => "custom",
        _ => throw new ArgumentOutOfRangeException(nameof(value)),
    };
}
