// Generated from Sources/DevToolsFull/DeveloperNetworkFilter.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal struct DeveloperNetworkFilter
{
    public record struct Clause(string? key, string text, NSRegularExpression? regex, bool negative);

    public readonly List<Clause> clauses;

    public readonly bool invert;

    public DeveloperNetworkFilter(string query, bool invert = false)
    {
        this.invert = invert;
        clauses = Self.parse(query);
    }

    public bool isEmpty
    {
        get
        {
            return clauses.isEmpty;
        }
    }

    private static Substring.Index? regexEnd(Substring text)
    {
        var index = text.index(after: text.startIndex);
        bool escaped = false;
        long length = 0;
        while ((index < text.endIndex))
        {
            var character = text[index];
            if (escaped)
            {
                escaped = false;
            }
            else
            {
                if ((character == "\\"))
                {
                    escaped = true;
                }
                else
                {
                    if ((character == "/"))
                    {
                        return ((length > 0) ? index : null);
                    }
                    else
                    {
                        if ((character.isWhitespace && (length == 0)))
                        {
                            return null;
                        }
                    }
                }
            }
            length += 1;
            index = text.index(after: index);
        }
        return null;
    }

    public static string domain(string url)
    {
        return (new URLComponents(@string: url)?.host ?? "");
    }

    public static bool displayable(DeveloperToolsSession.Request request)
    {
        return new[] { "image", "media" }.contains(request.type.lowercased());
    }
}

internal enum DeveloperNetworkColumn
{
    name,
    path,
    url,
    method,
    status,
    networkProtocol,
    scheme,
    domain,
    remoteAddress,
    type,
    initiator,
    cookies,
    setCookies,
    size,
    time,
    priority,
    connection,
    hasOverrides,
    renderBlocking,
    requestNumber,
    waterfall,
}

internal static class DeveloperNetworkColumnRawValues
{
    public static string RawValue(DeveloperNetworkColumn value) => value switch
    {
        DeveloperNetworkColumn.name => "Name",
        DeveloperNetworkColumn.path => "Path",
        DeveloperNetworkColumn.url => "URL",
        DeveloperNetworkColumn.method => "Method",
        DeveloperNetworkColumn.status => "Status",
        DeveloperNetworkColumn.networkProtocol => "Protocol",
        DeveloperNetworkColumn.scheme => "Scheme",
        DeveloperNetworkColumn.domain => "Domain",
        DeveloperNetworkColumn.remoteAddress => "Remote address",
        DeveloperNetworkColumn.type => "Type",
        DeveloperNetworkColumn.initiator => "Initiator",
        DeveloperNetworkColumn.cookies => "Cookies",
        DeveloperNetworkColumn.setCookies => "Set cookies",
        DeveloperNetworkColumn.size => "Size",
        DeveloperNetworkColumn.time => "Time",
        DeveloperNetworkColumn.priority => "Priority",
        DeveloperNetworkColumn.connection => "Connection ID",
        DeveloperNetworkColumn.hasOverrides => "Has overrides",
        DeveloperNetworkColumn.renderBlocking => "Render blocking",
        DeveloperNetworkColumn.requestNumber => "Request #",
        DeveloperNetworkColumn.waterfall => "Waterfall",
        _ => throw new ArgumentOutOfRangeException(nameof(value)),
    };
}

internal enum DeveloperNetworkWaterfallSort
{
    startTime,
    responseTime,
    endTime,
    duration,
    latency,
}

internal static class DeveloperNetworkWaterfallSortRawValues
{
    public static string RawValue(DeveloperNetworkWaterfallSort value) => value switch
    {
        DeveloperNetworkWaterfallSort.startTime => "Start Time",
        DeveloperNetworkWaterfallSort.responseTime => "Response Time",
        DeveloperNetworkWaterfallSort.endTime => "End Time",
        DeveloperNetworkWaterfallSort.duration => "Total Duration",
        DeveloperNetworkWaterfallSort.latency => "Latency",
        _ => throw new ArgumentOutOfRangeException(nameof(value)),
    };
}
