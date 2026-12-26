// Generated from Sources/Search/FolderPeek.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal static class FolderPeek
{
    public static readonly TimeInterval delay = 0.5;

    public static readonly TimeInterval grace = 0.3;

    private static Panel? panel;

    private static Guid? folder;

    private static List<Tab.ID> pages = new List<Tab.ID> {  };

    private static NSRect heading = NSRect.zero;

    private static TimeInterval? awaySince;

    private static DispatchWorkItem? waiting;

    private static DispatchWorkItem? watching;

    private static Any? monitor;

    private static Any? resign;

    public static bool isShown
    {
        get
        {
            return (panel != null);
        }
    }

    public static List<Tab> listed(Guid id, Browser @in)
    {
        return (@in.pinFolders.contains((__swiftArg5_0) => (__swiftArg5_0.id == id)) ? @in.folderPeek(id) : @in.groupPeek(id));
    }

    public record struct Holder(Spot spot) : NSViewRepresentable
    {
        public Spot spot { get; init; } = spot;
        public NSView makeNSView(Context context)
        {
            var view = new Bare();
            spot.view = view;
            return view;
        }

        public void updateNSView(NSView view, Context context)
        {
            spot.view = view;
        }
    }
}

private record struct FolderPeekList(Browser browser, string name, List<Tab> pages) : View
{
    public Browser browser { get; init; } = browser;
    public string name { get; init; } = name;
    public List<Tab> pages { get; init; } = pages;
    public static readonly double width = 240;

    public static readonly double row = 26;

    public static readonly long most = 12;
}

private record struct FolderPeekRow(Browser browser) : View
{
    public Browser browser { get; init; } = browser;
    public Tab tab;

    private bool hovering = false;
}
