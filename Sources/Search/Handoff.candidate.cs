// Generated from Sources/Search/Handoff.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal record struct Handoff(NSWindow? window) : View
{
    public NSWindow? window { get; init; } = window;
    public Tab tab;

    public Preferences prefs;

    private void apply()
    {
        if ((window is { } __swiftOptional1))
        {
            Handoff.offer((prefs.handoff ? tab : null), @in: __swiftOptional1);
        }
    }

    public static Uri? incoming(NSUserActivity activity)
    {
        return incoming(type: activity.activityType, url: activity.webpageURL);
    }

    public static Uri? incoming(string type, Uri? url)
    {
        if (!((type == NSUserActivityTypeBrowsingWeb) && (url is { } __swiftOptional3) && web(__swiftOptional3) && (__swiftOptional3.host?.isEmpty == false)))
        {
            return null;
        }
        return __swiftOptional3;
    }

    private static bool web(Uri url)
    {
        var scheme = url.scheme?.lowercased();
        return ((scheme == "http") || (scheme == "https"));
    }
}
