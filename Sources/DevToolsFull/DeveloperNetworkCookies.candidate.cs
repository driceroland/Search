// Generated from Sources/DevToolsFull/DeveloperNetworkCookies.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal record struct DeveloperRequestCookie(long id, Kind kind, string name, string value, string domain, string path, string? expires, long? maxAge, long size, bool httpOnly, bool secure, string sameSite, string priority, bool partitioned)
{
    public enum Kind
    {
        request,
        response,
    }

    public string httpOnlyText
    {
        get
        {
            return (httpOnly ? "✓" : "");
        }
    }

    public string secureText
    {
        get
        {
            return (secure ? "✓" : "");
        }
    }

    public static string duration(double seconds)
    {
        return DeveloperRequestTimingText.milliseconds((seconds * 1_000));
    }

    private static readonly List<DateFormatter> httpDates = new[] { "EEE, dd MMM yyyy HH:mm:ss zzz", "EEE, dd-MMM-yyyy HH:mm:ss zzz", "EEEE, dd-MMM-yy HH:mm:ss zzz", "EEE, dd-MMM-yy HH:mm:ss zzz", "EEE MMM d HH:mm:ss yyyy", "dd MMM yyyy HH:mm:ss zzz" }.map((format) => { var formatter = new DateFormatter(); formatter.locale = new Locale(identifier: "en_US_POSIX"); formatter.timeZone = new TimeZone(identifier: "GMT"); formatter.dateFormat = format; return formatter; });
}

internal record struct DeveloperCookieTable(List<DeveloperRequestCookie> cookies) : View
{
    public List<DeveloperRequestCookie> cookies { get; init; } = cookies;
    private List<KeyPathComparator<DeveloperRequestCookie>> order = new List<KeyPathComparator<DeveloperRequestCookie>> {  };

    private static readonly double rowHeight = 24;

    private double contentHeight
    {
        get
        {
            return ((Self.rowHeight * CGFloat)((cookies.count + 1)) + 6);
        }
    }
}

internal static class DeveloperRequestTimingText
{
    public static string milliseconds(double milliseconds)
    {
        return DeveloperFormat.span(milliseconds);
    }

    public static (string queued, string started)? header(double? started, double queueing, double origin)
    {
        if (!((started is { } __swiftOptional13) && __swiftOptional13.isFinite && origin.isFinite))
        {
            return null;
        }
        var queued = Math.Max(0, (((__swiftOptional13 - origin)) * 1_000));
        return (("Queued at " + milliseconds)(queued), ("Started at " + milliseconds)((queued + max)(0, queueing)));
    }
}
