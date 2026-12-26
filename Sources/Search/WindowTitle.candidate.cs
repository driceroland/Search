// Generated from Sources/Search/WindowTitle.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal record struct WindowTitle(NSWindow? window) : View
{
    public NSWindow? window { get; init; } = window;
    public Tab tab;

    private void apply()
    {
        if ((window is { } __swiftOptional1))
        {
            WindowTitle.set(tab, @in: __swiftOptional1);
        }
    }

    private void later()
    {
        if (!((window is { } __swiftOptional2)))
        {
            return;
        }
        WindowTitle.soon(tab, @in: __swiftOptional2);
    }

    private sealed class Waiting
    {
        public Waiting(Tab tab, NSWindow window)
        {
            this.tab = tab;
            this.window = window;
        }
    }

    private static Dictionary<ObjectIdentifier, Waiting> waiting = new Dictionary<ObjectIdentifier, Waiting> {  };

    public static readonly TimeInterval settle = 0.25;

    public static void set(Tab tab, NSWindow @in)
    {
        var title = name(page: (tab.name ?? tab.title), @private: tab.shy);
        if (!((@in.title != title)))
        {
            return;
        }
        @in.title = title;
        Lights.refreshIfMoved(@in);
        DispatchQueue.main.async(() => Lights.refreshIfMoved(@in));
    }
}
