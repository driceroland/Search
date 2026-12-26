// Generated from Sources/Search/FullScreenTitle.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal static class FullScreenTitle
{
    public static void name(NSWindow window, string? title, Uri? url)
    {
        window.isExcludedFromWindowsMenu = true;
        var wanted = label(title: title, url: url);
        if ((window.title != wanted))
        {
            window.title = wanted;
        }
    }
}
