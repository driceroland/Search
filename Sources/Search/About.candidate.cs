// Generated from Sources/Search/About.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal static class AboutWindow
{
    private static NSWindow? window;

    public static void close()
    {
        window?.close();
        window = null;
    }
}

internal record struct AboutView(Action whatsNew) : View
{
    public Action whatsNew { get; init; } = whatsNew;
}
