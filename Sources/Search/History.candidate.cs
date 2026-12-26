// Generated from Sources/Search/History.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal record struct Suggestion(string key, string title, Uri url, Kind kind, Guid? tab = null, bool pinned = false)
{
    public string key { get; init; } = key;
    public string title { get; init; } = title;
    public Uri url { get; init; } = url;
    public Kind kind { get; init; } = kind;
    public bool canBePickedWhileTyping(string typed, string? ending)
    {
        return (((ending == null) && kind.isPlace) && (Address.url(from: typed) == null));
    }
}

private record struct Visit(string url, string key, string title, long count, DateTimeOffset last);

private record struct PageText(string address, string searchable, string host, bool homepage, string findable, List<string> trail, double weight = 0.0)
{
    public string address { get; init; } = address;
    public string searchable { get; init; } = searchable;
    public string host { get; init; } = host;
    public bool homepage { get; init; } = homepage;
    public string findable { get; init; } = findable;
    public List<string> trail { get; init; } = trail;
}

private record struct LoadedHistory(Dictionary<string, Visit> visits, Dictionary<string, PageText> pageText, Dictionary<string, double> weights, bool cleaned = false, bool corrupt = false);

internal sealed class History : ObservableObject
{
    private Dictionary<string, Visit> visits = new Dictionary<string, Visit> {  };

    private record struct Shown(string key, bool titled)
    {
        public string key { get; init; } = key;
        public bool titled { get; init; } = titled;
    }

    private List<Shown>? recentShown;

    private bool recentQueued = false;

    private List<Trace>? recentCache;

    private bool owed = false;

    private bool pausing = false;

    public static readonly long mostVisits = 1_000_000_000;

    public static readonly long slack = 250;

    private Dictionary<string, PageText> pageText = new Dictionary<string, PageText> {  };

    private Dictionary<string, double> weights = new Dictionary<string, double> {  };

    private readonly string fileName;

    private bool retired = false;

    private HistoryLoad? loading;

    private List<Action<History>> duringLoad = new List<Action<History>> {  };

    private bool publishingLoad = false;

    private static bool isWeb(Uri url)
    {
        return new[] { "http", "https" }.contains((url.scheme?.lowercased() ?? ""));
    }

    private double weight(Visit of)
    {
        return (checked((double)(of.count)) * exp)((of.last.timeIntervalSince(epoch) / History.fading));
    }

    private void credit(PageText text, double by)
    {
        foreach (var prefix in text.trail)
        {
            var had = (weights[prefix] ?? 0);
            var now = (had + by);
            weights[prefix] = ((now > (had * 1e-9)) ? now : null);
        }
    }

    public void settle()
    {
        save();
    }

    private void whenLoaded(Action<History> run)
    {
        if ((loading != null))
        {
            duringLoad.append(run);
        }
        else
        {
            run(this);
        }
    }

    public enum Span
    {
        lastHour,
        today,
        todayAndYesterday,
        lastDay,
        lastWeek,
        lastMonth,
        all,
        custom,
    }

    public static class SpanRawValues
    {
        public static string RawValue(Span value) => value switch
        {
            Span.lastHour => "lastHour",
            Span.today => "today",
            Span.todayAndYesterday => "todayAndYesterday",
            Span.lastDay => "lastDay",
            Span.lastWeek => "lastWeek",
            Span.lastMonth => "lastMonth",
            Span.all => "all",
            Span.custom => "custom",
            _ => throw new ArgumentOutOfRangeException(nameof(value)),
        };
    }

    public void forget(DateTimeOffset? since)
    {
        if (!((since is { } __swiftOptional12)))
        {
            forget();
            return;
        }
        if ((loading != null))
        {
            duringLoad.append((__swiftArg13_0) => __swiftArg13_0.forget(since: __swiftOptional12));
        }
        removeVisits(visits.values.filter((__swiftArg14_0) => (__swiftArg14_0.last >= __swiftOptional12)));
    }

    public record struct Trace(string key, string address, string title, Uri url, DateTimeOffset last, long count)
    {
        public string key { get; init; } = key;
        public string address { get; init; } = address;
        public string title { get; init; } = title;
        public Uri url { get; init; } = url;
        public DateTimeOffset last { get; init; } = last;
        public long count { get; init; } = count;
        public string id
        {
            get
            {
                return key;
            }
        }
    }

    public void forget(string key)
    {
        forget(keys: new[] { key });
    }

    private string strip(string typed)
    {
        return History.stripped(typed);
    }

    private Uri @file
    {
        get
        {
            return Store.@file(fileName).standardizedFileURL;
        }
    }

    public void flush()
    {
        if ((loading is { } __swiftOptional18))
        {
            loaded(__swiftOptional18);
        }
        write(now: true);
    }

    public void settleLoad()
    {
        if ((loading is { } __swiftOptional19))
        {
            loaded(__swiftOptional19);
        }
    }

    private static readonly List<(string, string)> known = new List<(string, string)> { ("google.com", "Google"), ("mail.google.com", "Gmail"), ("drive.google.com", "Google Drive"), ("calendar.google.com", "Google Calendar"), ("maps.google.com", "Google Maps"), ("youtube.com", "YouTube"), ("github.com", "GitHub"), ("figma.com", "Figma"), ("vercel.com", "Vercel"), ("notion.so", "Notion"), ("linear.app", "Linear"), ("slack.com", "Slack"), ("discord.com", "Discord"), ("x.com", "X"), ("linkedin.com", "LinkedIn"), ("instagram.com", "Instagram"), ("reddit.com", "Reddit"), ("news.ycombinator.com", "Hacker News"), ("stackoverflow.com", "Stack Overflow"), ("claude.ai", "Claude"), ("chatgpt.com", "ChatGPT"), ("dribbble.com", "Dribbble"), ("behance.net", "Behance"), ("awwwards.com", "Awwwards"), ("mobbin.com", "Mobbin"), ("siteinspire.com", "SiteInspire"), ("are.na", "Are.na"), ("pinterest.com", "Pinterest"), ("framer.com", "Framer"), ("webflow.com", "Webflow"), ("developer.apple.com", "Apple Developer"), ("swift.org", "Swift"), ("npmjs.com", "npm"), ("supabase.com", "Supabase"), ("stripe.com", "Stripe"), ("shopify.com", "Shopify"), ("cloudflare.com", "Cloudflare"), ("netlify.com", "Netlify"), ("apple.com", "Apple"), ("spotify.com", "Spotify"), ("netflix.com", "Netflix"), ("wikipedia.org", "Wikipedia"), ("deepl.com", "DeepL"), ("loom.com", "Loom"), ("amazon.fr", "Amazon"), ("leboncoin.fr", "leboncoin"), ("lemonde.fr", "Le Monde") };
}
