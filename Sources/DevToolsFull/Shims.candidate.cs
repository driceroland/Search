// Generated from Sources/DevToolsFull/Shims.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal static class Motion
{
    public static bool reduced
    {
        get
        {
            return NSWorkspace.shared.accessibilityDisplayShouldReduceMotion;
        }
    }
}

internal struct CursorGround : NSViewRepresentable
{
    public NSView makeNSView(Context context)
    {
        return new Ground();
    }

    public void updateNSView(NSView nsView, Context context)
    {
    }
}

internal static class DevHost
{
    public static void open(Uri url)
    {
        host?.openURL(url);
    }

    public static bool isPrivate(WKWebView? web)
    {
        if (!((web is { } __swiftOptional1)))
        {
            return true;
        }
        return (host?.isPrivate(__swiftOptional1) ?? (!__swiftOptional1.configuration.websiteDataStore.isPersistent));
    }
}

internal record struct Rule(double? inset = null) : View
{
}

internal record struct Door(string icon, string help, Action act) : View
{
    public string icon { get; init; } = icon;
    public Action act { get; init; } = act;
    private bool hovering = false;
}
