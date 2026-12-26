// Generated from Sources/DevToolsFull/DeveloperNetworkRowsCache.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal sealed class DeveloperNetworkRowsCache
{
    public record struct Filters
    {
        public string query;

        public bool invert;

        public bool hideDataURLs;

        public bool hideExtensionURLs;

        public bool blockedOnly;

        public bool thirdPartyOnly;

        public HashSet<DeveloperRequestKind> kinds;

        public DeveloperNetworkListColumn? sort;

        public bool ascending;

        public DeveloperNetworkWaterfallSort waterfallSort;

        public Filters(DeveloperNetworkView.Options options)
        {
            query = options.query;
            invert = options.invert;
            hideDataURLs = options.hideDataURLs;
            hideExtensionURLs = options.hideExtensionURLs;
            blockedOnly = options.blockedOnly;
            thirdPartyOnly = options.thirdPartyOnly;
            kinds = options.kinds;
            sort = options.sort;
            ascending = options.ascending;
            waterfallSort = options.waterfallSort;
        }
    }

    private record struct Parsed(string url, string scheme, string site)
    {
        public string url { get; init; } = url;
        public string scheme { get; init; } = scheme;
        public string site { get; init; } = site;
    }

    private Dictionary<string, Parsed> parsed = new Dictionary<string, Parsed> {  };

    private (List<Request> requests, Filters filters, long extras, string page)? shownKey;

    private List<Request> shownValue = new List<Request> {  };

    private (long shown, ClosedRange<double>? window)? rowsKey;

    private List<Request> rowsValue = new List<Request> {  };

    private long rowsGeneration = 0;

    private long shownGeneration = 0;

    private (List<Request> requests, List<double> marks)? timingKey;

    private (long rows, string id)? selectionKey;

    private Request? selectionValue;

    public static string site(string url)
    {
        var host = (new URLComponents(@string: url)?.host ?? "");
        return host.split(separator: ".").suffix(2).joined(separator: ".");
    }
}
