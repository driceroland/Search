// Generated from Sources/Search/BlockedPopups.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal record struct BlockedPopup(Uri? url)
{
    public Uri? url { get; init; } = url;
}

internal static class BlockedPopups
{
    public static readonly long kept = 5;

    public static string? site(Uri? of)
    {
        if (!((of is { } __swiftOptional1)))
        {
            return null;
        }
        return site(scheme: (__swiftOptional1.scheme ?? ""), host: (__swiftOptional1.host() ?? ""));
    }

    public static string? site(string scheme, string host)
    {
        var host = host.lowercased().trimmingCharacters(@in: new CharacterSet(charactersIn: "[]."));
        if (!(new[] { "http", "https" }.contains(scheme.lowercased()) && (!host.isEmpty)))
        {
            return null;
        }
        return Vault.registrable(host);
    }

    public static List<BlockedPopup>? noting(Uri? url, List<BlockedPopup> @in)
    {
        var url = url.flatMap((__swiftArg2_0) => (__swiftArg2_0.absoluteString.isEmpty ? null : __swiftArg2_0));
        if (!((!@in.contains)(where: (__swiftArg3_0) => (__swiftArg3_0.url == url))))
        {
            return null;
        }
        return new Array(((@in + new[] { new BlockedPopup(url: url) })).suffix(kept));
    }
}

partial class Browser
{
    public bool popupsAllowed(Tab tab, WKFrameInfo from, Uri? top)
    {
        return BlockedPopups.allows(prefs.popupSites.union(tab.popupSites), top: top, frameScheme: from.securityOrigin.protocol, frameHost: from.securityOrigin.host);
    }
}

internal record struct PopupSign(Browser browser, Color colour, bool shown = false) : View
{
    public Browser browser { get; init; } = browser;
    public Tab tab;

    private bool showing = false;

    private bool hovering = false;
}

internal record struct BlockedPopupsMenu(Action done) : View
{
    public Action done { get; init; } = done;
    public Browser browser;

    public Tab tab;

    private record struct Item(string symbol, string title, long lines, Action act) : View
    {
        public string symbol { get; init; } = symbol;
        public string title { get; init; } = title;
        public Action act { get; init; } = act;
        private bool hovering = false;
    }
}

internal struct PopupSiteList : View
{
    public Preferences prefs;
}
