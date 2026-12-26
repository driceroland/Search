// Generated from Sources/Search/YouTubeAds.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal static class YouTubeAds
{
    public static readonly string askParams = "oAEBogYBLg";

    public static readonly string standInPattern = "/^https?:\\/\\/(?:googleads\\.g\\.doubleclick\\.net\\/pagead\\/id|(?:[^\\/]+\\.)?youtube\\.com(?:\\/api\\/stats\\/ads|\\/pagead\\/|\\/ptracking|\\/api\\/stats\\/qoe\\?.*adformat=))/";

    public static string filter(string path)
    {
        return ("^https?://([^/]+\\.)?youtube\\.com" + path.replacingOccurrences)(of: ".", with: "\\.");
    }
}

internal static class YouTubeMenus
{
    public static readonly string css = ".ytp-settings-menu .ytp-panel, .ytp-settings-menu .ytp-panel-menu { overscroll-behavior: contain; }";
}

internal sealed class YouTubeAmbient : NSObject, WKScriptMessageHandler
{
    public static readonly string name = "searchYouTubeAmbient";
}
