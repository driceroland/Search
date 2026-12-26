// Generated from Sources/Search/TabOffers.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal static class TabOffersPanel
{
    private static Panel? panel;

    private static Host? host;

    public static bool isShown
    {
        get
        {
            return (panel != null);
        }
    }

    public static void hide()
    {
        if (!((panel is { } __swiftOptional1)))
        {
            return;
        }
        __swiftOptional1.parent?.removeChildWindow(__swiftOptional1);
        __swiftOptional1.orderOut(null);
        this.panel = null;
        host = null;
    }

    private sealed class Host : NSHostingView<AnyView>
    {
        public Action<NSSize>? onResize;
    }
}

private struct TabOffersList : View
{
    public Browser browser;
}
