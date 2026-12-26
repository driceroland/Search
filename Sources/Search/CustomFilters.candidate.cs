// Generated from Sources/Search/CustomFilters.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal sealed class CustomFilters : ObservableObject
{
    private static readonly string manifestKey = "shield.customLists";

    private static readonly TimeInterval day = ((24 * 60) * 60);

    public bool enabled;

    public string myFilters;

    public List<string> lists;

    public long ruleCount = 0;

    public long skippedCount = 0;

    public string? trouble;

    public Dictionary<string, string> listTrouble = new Dictionary<string, string> {  };

    public Dictionary<string, DateTimeOffset> lastUpdated = new Dictionary<string, DateTimeOffset> {  };

    public bool refreshing = false;

    public bool compiling = false;

    private readonly UserDefaults settings;

    private readonly Uri cache;

    private readonly WKContentRuleListStore? store;

    private readonly Shield shield;

    private readonly Action onPrepare;

    private readonly Func<Uri, Data> fetch;

    private Dictionary<string, double> attempts;

    private Task<void, Never>? compilation;

    private Manifest? startupManifest;

    private Dictionary<string, WKContentRuleList> installed = new Dictionary<string, WKContentRuleList> {  };

    private long revision = 0;

    private Task<void, Never>? refresh;

    private Task<void, Never>? nextRefresh;

    public void save(string text)
    {
        if (!((text != myFilters)))
        {
            return;
        }
        myFilters = text;
        settings.set(text, forKey: "shield.myFilters");
        compile();
    }

    public void add(Uri url)
    {
        add(new[] { url });
    }

    public void updateNow()
    {
        update(force: true);
    }

    private Uri cacheFile(string @for)
    {
        return cache.appendingPathComponent(Self.hash(new Data(@for.utf8)));
    }

    private record struct Fingerprint(long format, string textHash, List<Subscription> subscriptions)
    {
        public string textHash { get; init; } = textHash;
        public List<Subscription> subscriptions { get; init; } = subscriptions;
        public record struct Subscription(string url, DateTimeOffset? modified, long? size, ulong? fileNumber)
        {
            public string url { get; init; } = url;
            public DateTimeOffset? modified { get; init; } = modified;
            public long? size { get; init; } = size;
            public ulong? fileNumber { get; init; } = fileNumber;
        }
    }

    private record struct Manifest(Fingerprint fingerprint, List<string> identifiers, long count, long skipped, FilterResponses responses)
    {
        public Fingerprint fingerprint { get; init; } = fingerprint;
        public List<string> identifiers { get; init; } = identifiers;
        public long count { get; init; } = count;
        public long skipped { get; init; } = skipped;
        public FilterResponses responses { get; init; } = responses;
    }

    private void finishStartupLookup()
    {
        if (!((startupManifest != null)))
        {
            return;
        }
        startupManifest = null;
        shield.setRestoringCustomFilters(false);
        if (enabled)
        {
            update(force: false);
        }
    }

    private void install(List<WKContentRuleList> lists, long count, long skipped, FilterResponses responses)
    {
        installed = new Dictionary(uniqueKeysWithValues: lists.map((__swiftArg6_0) => (__swiftArg6_0.identifier, __swiftArg6_0)));
        shield.setCustomList(lists, responses: responses);
        ruleCount = count;
        skippedCount = skipped;
        trouble = null;
    }

    private struct Prepared
    {
        public record struct Chunk(string json, string identifier)
        {
            public string json { get; init; } = json;
            public string identifier { get; init; } = identifier;
        }

        public readonly long count;

        public readonly long skipped;

        public readonly FilterResponses responses;

        public readonly List<Chunk> chunks;
    }
}
