// Generated from Sources/Search/DownloadsFloat.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal static class DownloadsFloat
{
    private static Panel? panel;

    private static Presence? presence;

    private static Panel? leaving;

    private static Edge edge = Edge.bottom;

    private static bool hanging = false;

    private static List<Any> watches = new List<Any> {  };

    private static List<AnyCancellable> listening = new List<AnyCancellable> {  };

    private static Any? monitor;

    private static void take(Panel panel)
    {
        panel.parent?.removeChildWindow(panel);
        panel.orderOut(null);
    }

    public static bool hangs(NSRect button, NSRect @in)
    {
        return (button.midY > @in.midY);
    }

    public static readonly double margin = 24;

    public static readonly double nearGap = 18;

    public static AnyView content(Browser browser, Edge edge, bool hanging = false, Presence presence)
    {
        return new AnyView(new Arrival(presence: presence, edge: edge, hanging: hanging, () => card(browser)));
    }

    public sealed class Presence : ObservableObject
    {
        public bool shown = false;
    }
}

internal record struct ButtonSpot(Action<NSView> found) : NSViewRepresentable
{
    public Action<NSView> found { get; init; } = found;
    public NSView makeNSView(Context context)
    {
        var view = new NSView();
        DispatchQueue.main.async(() => found(view));
        return view;
    }

    public void updateNSView(NSView view, Context context)
    {
    }
}
