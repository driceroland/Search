// Generated from Sources/DevToolsFull/DeveloperPerformanceInsightsDelivery.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal static class DeveloperDeliveryRules
{
    private static readonly DateFormatter expiresFormat = () => { var formatter = new DateFormatter(); formatter.locale = new Locale(identifier: "en_US_POSIX"); formatter.timeZone = new TimeZone(identifier: "GMT"); formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"; return formatter; }();

    public static bool isLocal(string host)
    {
        return (((((host == "localhost") || host.hasSuffix(".localhost")) || (host == "127.0.0.1")) || (host == "::1")) || (host == "[::1]"));
    }
}
