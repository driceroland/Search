// Generated from Sources/Search/PinPreview.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal static class Glance
{
    public static readonly HashSet<string> mailHosts = new[] { "mail.google.com", "outlook.live.com", "outlook.office.com", "outlook.office365.com", "mail.proton.me", "app.fastmail.com", "mail.yahoo.com", "mail.zoho.com", "app.hey.com" };
}

internal static class PinPreview
{
    public static readonly TimeInterval firstDelay = 0.6;

    public static readonly TimeInterval nextDelay = 0.08;

    private static NSPanel? panel;

    private static DispatchWorkItem? waiting;

    private static DispatchWorkItem? leaving;

    private static Any? monitor;

    private static Any? resign;

    public static Dictionary<string, Any> last = new Dictionary<string, Any> {  };

    public static bool isShown
    {
        get
        {
            return (panel != null);
        }
    }

    private static Guid? asked;

    public static void hide(NSWindow ifIn)
    {
        if (hangs(from: pendingFrom, @in: ifIn))
        {
            waiting?.cancel();
            waiting = null;
            asked = null;
        }
        if (hangs(from: shownFrom, @in: ifIn))
        {
            close();
        }
    }

    public static void hide()
    {
        waiting?.cancel();
        waiting = null;
        asked = null;
        close();
    }

    private static void close()
    {
        if ((monitor is { } __swiftOptional4))
        {
            NSEvent.removeMonitor(__swiftOptional4);
        }
        monitor = null;
        if ((resign is { } __swiftOptional5))
        {
            NotificationCenter.@default.removeObserver(__swiftOptional5);
        }
        resign = null;
        shownTab = null;
        shownFrom = null;
        if (!((panel is { } __swiftOptional6)))
        {
            return;
        }
        this.panel = null;
        __swiftOptional6.parent?.removeChildWindow(__swiftOptional6);
        __swiftOptional6.orderOut(null);
    }

    public static string? glance(Tab tab)
    {
        return (tab.asleep ? null : Glance.unread(title: tab.title, host: tab.pageAddress?.host()));
    }
}

internal record struct PinPreviewCard(Tab tab, string? unread, NSImage? picture) : View
{
    public Tab tab { get; init; } = tab;
    public string? unread { get; init; } = unread;
    public NSImage? picture { get; init; } = picture;
    public static readonly double width = 260;
}
