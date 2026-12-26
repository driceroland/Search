// Generated from Sources/DevToolsFull/DeveloperPerformanceTracks.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal struct DeveloperPerformanceNetworkRecording
{
    public DeveloperPerformanceNetworkRecording() { }

    private record struct Request(double start, double? end, string url, string type, double? response, long? status, string? mimeType, string? encoding, long? transferSize, long received, long redirects, double? firstStart, bool isRedirect, string? cacheControl, string? expires, string? pragma, string? networkProtocol, string? priority, string? initiatorType, string? initiatorURL, string? source, long? decodedSize, long decoded, string? contentType)
    {
        public double start { get; init; } = start;
        public string url { get; init; } = url;
    }

    private Dictionary<string, Request> requests = new Dictionary<string, Request> {  };

    private List<Request> redirects = new List<Request> {  };
}

internal static class DeveloperPerformancePageTimings
{
    public static readonly string syncPrefix = "search-sync ";
}
