// Generated from Sources/DevToolsFull/DeveloperToolsTheme.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal enum DeveloperToolsTheme
{
    system,
    light,
    dark,
}

internal static class DeveloperToolsThemeRawValues
{
    public static string RawValue(DeveloperToolsTheme value) => value switch
    {
        DeveloperToolsTheme.system => "system",
        DeveloperToolsTheme.light => "light",
        DeveloperToolsTheme.dark => "dark",
        _ => throw new ArgumentOutOfRangeException(nameof(value)),
    };
}

internal sealed class DeveloperToolsThemeStore : ObservableObject
{
    public static readonly string key = "search.devtools.theme";

    public DeveloperToolsTheme theme;
}
